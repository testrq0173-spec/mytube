import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// This app's version, the same as in pubspec.yaml (a test holds them together).
const appVersion = '0.2.0';

const _releases = 'https://api.github.com/repos/testrq0173-spec/mytube-releases/releases?per_page=10';
const _channel = MethodChannel('mytube/update');

/// A version newer than this one, as published on GitHub.
class Release {
  const Release({required this.version, required this.notes, required this.url, required this.size, this.sha256});
  final String version;
  final String notes;
  final Uri url;
  final int size;
  final String? sha256;
}

/// [found]: there's a newer version. [ready]: it's downloaded too.
enum UpdateState { idle, checking, latest, found, downloading, ready, failed }

/// Looks for a newer version, downloads it and hands it to Android to install.
class Updater extends ChangeNotifier {
  Updater(this._folder, {http.Client? client, this.version = appVersion}) : _http = client ?? http.Client() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'failed') _fail('${call.arguments}');
    });
  }

  final Future<Directory> Function() _folder;
  final http.Client _http;
  final String version;

  UpdateState state = UpdateState.idle;
  Release? release;
  int percent = 0;
  String error = '';
  DateTime? _checked;

  static bool newer(String a, String b) {
    List<int> parts(String v) => v.replaceFirst('v', '').split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final (x, y) = (parts(a), parts(b));
    for (var i = 0; i < 4; i++) {
      final d = (x.elementAtOrNull(i) ?? 0) - (y.elementAtOrNull(i) ?? 0);
      if (d != 0) return d > 0;
    }
    return false;
  }

  /// The newest of GitHub's list with an APK, if it's newer than [version].
  static Release? pick(List<dynamic> feed, String version) {
    Release? best;
    for (final r in feed.whereType<Map<String, dynamic>>()) {
      if (r['draft'] == true || r['prerelease'] == true) continue;
      final tag = '${r['tag_name']}'.replaceFirst('v', '');
      if (!newer(tag, best?.version ?? version)) continue;
      for (final a in (r['assets'] as List? ?? []).whereType<Map<String, dynamic>>()) {
        if (a['name'] != 'MyTube-$tag.apk') continue;
        final sum = '${a['digest']}';
        best = Release(
          version: tag,
          notes: '${r['body'] ?? ''}'.trim(),
          url: Uri.parse('${a['browser_download_url']}'),
          size: a['size'] as int? ?? 0,
          sha256: sum.startsWith('sha256:') ? sum.substring(7).toLowerCase() : null,
        );
      }
    }
    return best;
  }

  /// Looks, at most every six hours, and downloads what it finds unless that costs mobile data.
  Future<void> auto() async {
    final last = _checked;
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 6)) return;
    await check();
    if (state == UpdateState.found && await _ask('unmetered')) await download();
  }

  Future<void> check() async {
    if (const {UpdateState.checking, UpdateState.downloading, UpdateState.ready}.contains(state)) return;
    _checked = DateTime.now();
    _to(UpdateState.checking);
    try {
      final r = await _http
          .get(
            Uri.parse(_releases),
            headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'MyTube/$version'},
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw HttpException('GitHub ${r.statusCode}');
      release = pick(jsonDecode(utf8.decode(r.bodyBytes)) as List, version);
      _to(release == null ? UpdateState.latest : UpdateState.found);
    } catch (e) {
      _fail(e);
    }
  }

  Future<File> _file(Release r) async => File('${(await _folder()).path}/updates/MyTube-${r.version}.apk');

  /// Gets [release], unless it's here from before.
  Future<void> download() async {
    final r = release;
    if (r == null || state == UpdateState.downloading) return;
    percent = 0;
    _to(UpdateState.downloading);
    try {
      final file = await _file(r);
      if (!await _right(file, r)) {
        file.parent.createSync(recursive: true);
        for (final old in file.parent.listSync()) {
          old.deleteSync(recursive: true);
        }
        await _fetch(r, file);
        if (!await _right(file, r)) {
          file.deleteSync();
          throw const FormatException('the download is damaged');
        }
      }
      _to(UpdateState.ready);
    } catch (e) {
      _fail(e);
    }
  }

  /// Opens Android's installer with [release], downloading it first if need be.
  Future<void> install() async {
    if (state == UpdateState.downloading) return;
    // Looked at again even when it's ready: what's installed is what was published.
    await download();
    final r = release;
    if (r == null || state != UpdateState.ready) return;
    try {
      await _channel.invokeMethod<void>('install', (await _file(r)).path);
    } catch (e) {
      _fail(e);
    }
  }

  /// Installs what's ready if Android does that without a question; for when nobody is looking.
  Future<void> installQuietly() async {
    if (state == UpdateState.ready && await _ask('quiet')) await install();
  }

  Future<bool> _ask(String what) async {
    try {
      return await _channel.invokeMethod<bool>(what) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _fetch(Release r, File file) async {
    final resp = await _http.send(http.Request('GET', r.url)).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) throw HttpException('GitHub ${resp.statusCode}');
    final part = File('${file.path}.part');
    final out = part.openWrite();
    var got = 0;
    try {
      await for (final chunk in resp.stream.timeout(const Duration(seconds: 30))) {
        out.add(chunk);
        got += chunk.length;
        final now = r.size == 0 ? 0 : (got * 100 ~/ r.size).clamp(0, 100);
        if (now != percent) {
          percent = now;
          notifyListeners();
        }
      }
    } finally {
      await out.close();
    }
    part.renameSync(file.path);
  }

  static Future<bool> _right(File file, Release r) async {
    if (!file.existsSync() || file.lengthSync() != r.size) return false;
    // What can't be checked isn't installed.
    return r.sha256 != null && (await sha256.bind(file.openRead()).first).toString() == r.sha256;
  }

  void _to(UpdateState s) {
    state = s;
    notifyListeners();
  }

  void _fail(Object e) {
    debugPrint('update: $e');
    error = switch (e) {
      PlatformException() => e.message ?? e.code,
      SocketException() || http.ClientException() => 'No connection',
      TimeoutException() => 'GitHub is taking too long to answer',
      HttpException() => e.message,
      FormatException() => e.message,
      _ => '$e',
    };
    _to(UpdateState.failed);
  }
}
