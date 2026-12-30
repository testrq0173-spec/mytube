import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'manifest.dart';
import 'models.dart';
import 'parse.dart';

/// Something the viewer can be told in one line.
class TubeException implements Exception {
  const TubeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// How a search is narrowed: the values are YouTube's own numbers for them.
class SearchFilter {
  const SearchFilter({this.type = 0, this.date = 0, this.length = 0, this.sort = 0, this.live = false});
  static const types = {'All': 0, 'Videos': 1, 'Channels': 2, 'Playlists': 3, 'Movies': 4};
  static const dates = {'Any time': 0, 'Today': 2, 'This week': 3, 'This month': 4, 'This year': 5};
  static const lengths = {'Any': 0, 'Under 4 minutes': 1, '4-20 minutes': 3, 'Over 20 minutes': 2};
  static const sorts = {'Relevance': 0, 'Upload date': 2, 'View count': 3};
  final int type, date, length, sort;
  final bool live;

  bool get none => type == 0 && date == 0 && length == 0 && sort == 0 && !live;

  SearchFilter copyWith({int? type, int? date, int? length, int? sort, bool? live}) => SearchFilter(
    type: type ?? this.type,
    date: date ?? this.date,
    length: length ?? this.length,
    sort: sort ?? this.sort,
    live: live ?? this.live,
  );

  /// A small protobuf, as the search page puts it in its address.
  String? get params {
    if (none) return null;
    final inner = [
      if (date > 0) ...[8, date],
      if (type > 0) ...[16, type],
      if (length > 0) ...[24, length],
      if (live) ...[64, 1],
    ];
    final all = [
      if (sort > 0) ...[8, sort],
      if (inner.isNotEmpty) ...[18, inner.length, ...inner],
    ];
    return base64Url.encode(all);
  }
}

class _Client {
  const _Client(this.name, this.id, this.version, this.userAgent, this.model, this.os, this.osVersion);
  final String name, id, version, userAgent, model, os, osVersion;
}

/// Reads YouTube's own pages and finds a video's addresses, signed out.
///
/// These requests are undocumented. When every video stops playing at once, compare
/// [_players] with what yt-dlp or NewPipe use today. The way to the addresses is taken
/// from Duotone's `music_api.dart`, which follows ytm-rs (GPL-3.0).
class Tube {
  Tube({http.Client? client, this.region = 'IN', this.prefs}) : _http = client ?? http.Client();

  final http.Client _http;
  final SharedPreferences? prefs;
  String region;
  bool restricted = false;

  static const _origin = 'https://www.youtube.com';
  static const _web =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';
  static const _safari =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  static const _players = [
    _Client('VISIONOS', '101', '1.02', _safari, 'RealityDevice17,1', 'visionOS', '26.5.23O471'),
    // Plays some the first one refuses, such as those made for kids.
    _Client(
      'IOS_PRODUCER',
      '92',
      '0.147.945',
      'com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
      'iPhone16,2',
      'iPhone',
      '18.3.2.22D82',
    ),
  ];
  static const _wait = Duration(seconds: 15);

  Future<({String visitor, String version})>? _session;

  Future<({String visitor, String version})> _start() => _session ??= _readSession().onError<Object>((e, s) {
    _session = null; // The next request tries again.
    Error.throwWithStackTrace(e, s);
  });

  Future<({String visitor, String version})> _readSession() async {
    // Yesterday's will do: the page it's read from is large.
    try {
      final j = jsonDecode(prefs?.getString('session') ?? 'null');
      if (j != null) {
        final old = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
        if (!old.isNegative && old < const Duration(hours: 24)) {
          return (visitor: j['visitor'] as String, version: j['version'] as String);
        }
      }
    } catch (e) {
      debugPrint('session: $e');
    }
    final r = await _guard(
      () => _http.get(Uri.parse('$_origin/'), headers: {'User-Agent': _web, 'Cookie': 'SOCS=CAISAiAD'}).timeout(_wait),
    );
    String? find(String key) => RegExp('"$key":"(.*?)"').firstMatch(r.body)?[1];
    final visitor = find('VISITOR_DATA'), version = find('INNERTUBE_CLIENT_VERSION');
    if (visitor == null || version == null) throw const TubeException('YouTube answered with something unexpected');
    await prefs?.setString(
      'session',
      jsonEncode({'visitor': visitor, 'version': version, 'at': DateTime.now().millisecondsSinceEpoch}),
    );
    return (visitor: visitor, version: version);
  }

  /// Errors of the network, in words; asked a second time when the connection broke.
  Future<http.Response> _guard(Future<http.Response> Function() send) async {
    for (var n = 0; ; n++) {
      try {
        return await send();
      } on TimeoutException {
        throw const TubeException('YouTube is taking too long to answer');
      } on http.ClientException catch (e) {
        debugPrint('network: ${e.message}');
        if (n == 0) continue;
        throw const TubeException('Check your internet connection');
      }
    }
  }

  Future<Json> _call(String endpoint, Json body) async {
    final s = await _start();
    final r = await _guard(
      () => _http
          .post(
            Uri.parse('$_origin/youtubei/v1/$endpoint?prettyPrint=false'),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _web,
              'Origin': _origin,
              'X-YouTube-Client-Name': '1',
              'X-YouTube-Client-Version': s.version,
              'X-Goog-Visitor-Id': s.visitor,
              'Cookie': 'SOCS=CAISAiAD',
            },
            body: jsonEncode({
              ...body,
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': s.version,
                  'visitorData': s.visitor,
                  'hl': 'en',
                  'gl': region,
                },
                'user': {'lockedSafetyMode': restricted},
              },
            }),
          )
          .timeout(_wait),
    );
    if (r.statusCode != 200) throw TubeException('YouTube refused this (${r.statusCode})');
    return compute(_decode, r.bodyBytes);
  }

  static Json _decode(Uint8List b) => jsonDecode(utf8.decode(b)) as Json;

  Future<Page> search(String query, [SearchFilter filter = const SearchFilter()]) async =>
      page((await _call('search', {'query': query, 'params': ?filter.params}))['contents']);

  /// The next page of a search, a channel's tab or a playlist.
  Future<Page> more(String token, {bool search = false}) async {
    final j = await _call(search ? 'search' : 'browse', {'continuation': token});
    return page(j['onResponseReceivedCommands'] ?? j['onResponseReceivedActions'] ?? j);
  }

  Future<Page> moreRelated(String token) async =>
      page((await _call('next', {'continuation': token}))['onResponseReceivedEndpoints']);

  Future<List<String>> suggestions(String input) async {
    if (input.trim().isEmpty) return const [];
    final r = await _guard(
      () => _http
          .get(
            Uri.https('suggestqueries.google.com', '/complete/search', {
              'client': 'firefox',
              'ds': 'yt',
              'hl': 'en',
              'gl': region,
              'q': input,
            }),
            headers: {'User-Agent': _web},
          )
          .timeout(_wait),
    );
    if (r.statusCode != 200) return const [];
    return ((jsonDecode(utf8.decode(r.bodyBytes)) as List)[1] as List).cast<String>();
  }

  /// A channel's page; [id] can also be a handle such as "@name".
  Future<ChannelPage> channel(String id) async {
    if (id.startsWith('@')) {
      final j = await _call('navigation/resolve_url', {'url': '$_origin/$id'});
      final found = at(j, ['endpoint', 'browseEndpoint', 'browseId']);
      if (found is! String) throw const TubeException('No such channel');
      id = found;
    }
    return channelPage(await _call('browse', {'browseId': id}), id);
  }

  static const videosTab = 'EgZ2aWRlb3PyBgQKAjoA';
  static const shortsTab = 'EgZzaG9ydHPyBgUKA5oBAA%3D%3D';
  static const liveTab = 'EgdzdHJlYW1z8gYECgJ6AA%3D%3D';

  Future<(Page, List<ChipLink>)> channelTab(String id, String params) async {
    final j = await _call('browse', {'browseId': id, 'params': params});
    final tab = all(j['contents'], 'tabRenderer').where((t) => t['selected'] == true).firstOrNull;
    // Asked for a tab it hasn't got, a channel answers with its home page.
    if (at(tab, ['endpoint', 'browseEndpoint', 'params']) != params) return (const Page([]), const <ChipLink>[]);
    return (page(tab!['content']), chips(tab));
  }

  Future<PlaylistPage> playlist(String id) async => playlistPage(await _call('browse', {'browseId': 'VL$id'}));

  Future<WatchInfo> watch(String id, {String? playlist}) async =>
      watchInfo(await _call('next', {'videoId': id, 'playlistId': ?playlist, 'contentCheckOk': true}), id);

  Future<CommentPage> comments(String token) async => commentPage(await _call('next', {'continuation': token}));

  /// The token for Shorts like this one: a small protobuf with just its id.
  static String shortsLike(String id) => base64Url.encode([10, id.length, ...ascii.encode(id)]);

  /// Shorts to swipe through; the first ones for no [token].
  Future<({List<String> ids, String? next})> shorts([String? token]) async {
    if (token == null) {
      final j = await _call('reel/reel_item_watch', {
        'params': 'CA8%3D',
        'inputType': 'REEL_WATCH_INPUT_TYPE_SEEDLESS',
        'disablePlayerResponse': true,
      });
      final first = at(j, ['replacementEndpoint', 'reelWatchEndpoint', 'videoId']);
      return (ids: [if (first is String) first], next: j['sequenceContinuation'] as String?);
    }
    final j = await _call('reel/reel_watch_sequence', {'sequenceParams': token});
    return (
      ids: [
        for (final e in j['entries'] as List? ?? const [])
          if (at(e, ['command', 'reelWatchEndpoint', 'videoId']) case final String id) id,
      ],
      next: at(j, ['continuationEndpoint', 'continuationCommand', 'token']) as String?,
    );
  }

  /// How a video is played: every quality it has, its captions and its small pictures.
  Future<Playable> play(String id) async {
    TubeException? refused;
    for (final c in _players) {
      final Json j;
      try {
        j = await _player(id, c);
      } on TubeException catch (e) {
        refused ??= e;
        continue;
      }
      final data = j['streamingData'];
      final formats = at(data, ['adaptiveFormats']) as List? ?? const [];
      final about = j['videoDetails'] as Json? ?? const {};
      final live = about['isLive'] == true;
      final dash = live ? null : dashManifest(formats);
      final hls = at(data, ['hlsManifestUrl']) as String?;
      if (dash == null && hls == null) {
        refused ??= const TubeException('This video has no stream that can be played');
        continue;
      }
      final biggest = formats.whereType<Json>().where((f) => f['width'] is int && f['height'] is int).firstOrNull;
      final aspect = biggest == null ? null : (biggest['width'] as int) / (biggest['height'] as int);
      final views = int.tryParse('${about['viewCount']}');
      return Playable(
        video: Video(
          id: id,
          title: '${about['title'] ?? ''}',
          channel: '${about['author'] ?? ''}',
          channelId: about['channelId'] as String?,
          views: views == null ? '' : '${short(views)} views',
          length: live ? null : Duration(seconds: int.tryParse('${about['lengthSeconds']}') ?? 0),
          live: live,
        ),
        userAgent: c.userAgent,
        dash: dash,
        hls: hls == null ? null : Uri.parse(hls),
        captions: [
          for (final t in at(j, ['captions', 'playerCaptionsTracklistRenderer', 'captionTracks']) as List? ?? const [])
            CaptionTrack(
              text(at(t, ['name'])),
              '${at(t, ['languageCode'])}',
              Uri.parse('${at(t, ['baseUrl'])}'),
              auto: at(t, ['kind']) == 'asr',
            ),
        ],
        storyboard: storyboard(at(j, ['storyboards', 'playerStoryboardSpecRenderer', 'spec']) as String?),
        expires: DateTime.now().add(
          Duration(seconds: (int.tryParse('${at(data, ['expiresInSeconds'])}') ?? 3600) - 600),
        ),
        aspect: aspect,
      );
    }
    throw refused!;
  }

  Future<Json> _player(String id, _Client c) async {
    final s = await _start();
    final r = await _guard(
      () => _http
          .post(
            Uri.parse('$_origin/youtubei/v1/player?prettyPrint=false'),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': c.userAgent,
              'X-YouTube-Client-Name': c.id,
              'X-YouTube-Client-Version': c.version,
              'X-Goog-Visitor-Id': s.visitor,
              'Origin': _origin,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': c.name,
                  'clientVersion': c.version,
                  'deviceMake': 'Apple',
                  'deviceModel': c.model,
                  'userAgent': c.userAgent,
                  'osName': c.os,
                  'osVersion': c.osVersion,
                  'hl': 'en',
                  'gl': region,
                  'visitorData': s.visitor,
                },
              },
              'videoId': id,
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(_wait),
    );
    if (r.statusCode != 200) throw TubeException('YouTube refused this video (${r.statusCode})');
    final j = _decode(r.bodyBytes);
    final status = j['playabilityStatus'];
    if (at(status, ['status']) != 'OK') {
      final why = at(status, ['reason']) ?? text(at(status, ['messages', 0]));
      throw TubeException('$why'.isEmpty ? 'This video isn\'t available' : '$why');
    }
    return j;
  }

  Future<List<Cue>> captions(CaptionTrack t, {String? translate}) async {
    final r = await _guard(
      () => _http
          .get(
            t.url.replace(queryParameters: {...t.url.queryParameters, 'fmt': 'json3', 'tlang': ?translate}),
            headers: {'User-Agent': _safari},
          )
          .timeout(_wait),
    );
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw const TubeException('Captions aren\'t available now');
    return cues(utf8.decode(r.bodyBytes));
  }

  void close() => _http.close();
}
