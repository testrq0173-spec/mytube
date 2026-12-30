import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/models.dart';
import 'package:mytube/data/update.dart';
import 'package:mytube/ui/app.dart';
import 'package:mytube/ui/settings_page.dart';

import 'fakes.dart';

Map<String, Object?> _release(String v, List<int> apk, {bool phone = true, bool draft = false}) => {
  'tag_name': 'v$v',
  'draft': draft,
  'prerelease': false,
  'body': 'Notes of $v',
  'assets': [
    {'name': 'MyTube-setup-$v.exe', 'size': 1, 'browser_download_url': 'https://x/pc'},
    if (phone)
      {
        'name': 'MyTube-$v.apk',
        'size': apk.length,
        'digest': 'sha256:${sha256.convert(apk)}',
        'browser_download_url': 'https://x/$v.apk',
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final apk = List.generate(5000, (i) => i % 251);
  late Directory folder;
  late List<String> installed;
  late int downloads;
  late Map<String, bool> answers;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('mytube_update');
    installed = [];
    downloads = 0;
    answers = {'unmetered': true, 'quiet': true};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('mytube/update'),
      (call) async {
        if (call.method != 'install') return answers[call.method];
        installed.add(call.arguments as String);
        return null;
      },
    );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Updater updater(List<Object> feed, {List<int>? sent, int status = 200}) => Updater(
    () async => folder,
    version: '1.1.0',
    client: MockClient((r) async {
      if (r.url.host == 'api.github.com') return http.Response(jsonEncode(feed), status);
      downloads++;
      return http.Response.bytes(sent ?? apk, 200);
    }),
  );

  test('the version said is the one built', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $appVersion+'));
  });

  test('versions go by number', () {
    expect(Updater.newer('1.10.0', '1.9.9'), isTrue);
    expect(Updater.newer('v1.1.1', '1.1'), isTrue);
    expect(Updater.newer('1.1.0', '1.1.0'), isFalse);
    expect(Updater.newer('1.0.9', '1.1.0'), isFalse);
  });

  test('finds the newest version for the phone, downloads it once and installs it', () async {
    final u = updater([
      _release('1.4.0', apk, draft: true),
      _release('1.3.0', apk, phone: false),
      _release('1.2.0', apk),
      _release('1.1.0', apk),
    ]);
    await u.check();
    expect((u.state, u.release?.version, u.release?.notes), (UpdateState.found, '1.2.0', 'Notes of 1.2.0'));
    await u.install();
    expect((u.state, u.percent), (UpdateState.ready, 100));
    expect(File(installed.single).readAsBytesSync(), apk);
    // Turned down in Android's own question, then wanted after all.
    await u.install();
    expect((installed.length, downloads), (2, 1));
  });

  test('a download is never installed that GitHub gives no hash of', () async {
    final r = _release('1.2.0', apk);
    ((r['assets'] as List).last as Map).remove('digest');
    final u = updater([r]);
    await u.check();
    await u.install();
    expect(u.state, UpdateState.failed);
    expect(installed, isEmpty);
  });

  test('a damaged download is never installed', () async {
    final u = updater([_release('1.2.0', apk)], sent: List.filled(apk.length, 7));
    await u.check();
    await u.install();
    expect(u.state, UpdateState.failed);
    expect(installed, isEmpty);
    expect(Directory('${folder.path}/updates').listSync(), isEmpty);
  });

  test('nothing newer, and GitHub out of reach', () async {
    final u = updater([_release('1.1.0', apk)]);
    await u.check();
    expect((u.state, u.release), (UpdateState.latest, null));
    final v = updater([], status: 403);
    await v.check();
    expect(v.state, UpdateState.failed);
  });

  test('by itself: downloads on Wi-Fi only, looks once, and installs only where nobody is asked', () async {
    answers['unmetered'] = false;
    final mobile = updater([_release('1.2.0', apk)]);
    await mobile.auto();
    expect((mobile.state, downloads), (UpdateState.found, 0));

    answers = {'unmetered': true, 'quiet': false};
    final u = updater([_release('1.2.0', apk)]);
    await u.auto();
    await u.auto();
    expect((u.state, downloads), (UpdateState.ready, 1));
    await u.installQuietly();
    expect(installed, isEmpty);
    answers['quiet'] = true;
    await u.installQuietly();
    expect(installed.length, 1);
  });

  group('on screen', () {
    setUpAll(loadFonts);

    Future<(Made, Updater)> open(WidgetTester t, {Map<String, Object> settings = const {}}) async {
      t.view
        ..physicalSize = const Size(1080, 2340)
        ..devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      // No Wi-Fi, so that nothing touches the disk in the test's clock.
      answers['unmetered'] = false;
      final u = updater([_release('1.2.0', apk)]);
      final m = await make(tube: _Quiet(), updater: u, settings: settings);
      await t.pumpWidget(MyTubeApp(make: m.app));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      return (m, u);
    }

    testWidgets('a new version is offered once', (t) async {
      final (m, u) = await open(t);
      expect(find.text('MyTube 1.2.0 is here'), findsOneWidget);
      await expectLater(
        find.byType(MyTubeApp),
        matchesGoldenFile('shots/update_dialog.png'),
        skip: !autoUpdateGoldenFiles,
      );
      await t.tap(find.text('Later'));
      await t.pump(const Duration(seconds: 1));
      await u.check();
      m.nav.go(3);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('MyTube 1.2.0 is here'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    });

    testWidgets('turned off, it looks only when asked to in Settings', (t) async {
      final (m, u) = await open(t, settings: {'set_autoUpdate': false});
      expect(u.state, UpdateState.idle);
      m.nav.push(const SettingsScreen());
      await t.pump(const Duration(seconds: 1));
      await t.scrollUntilVisible(find.text('MyTube $appVersion'), 300, scrollable: find.byType(Scrollable).last);
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Check for updates'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Update to 1.2.0'), findsOneWidget);
      expect(find.text('MyTube 1.2.0 is here'), findsNothing);
      await expectLater(
        find.byType(MyTubeApp),
        matchesGoldenFile('shots/update_settings.png'),
        skip: !autoUpdateGoldenFiles,
      );
      await t.tap(find.text('Update to 1.2.0'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('MyTube 1.2.0 is here'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    });
  });
}

/// YouTube with nothing to show.
class _Quiet extends Tube {
  @override
  Future<Page> search(String query, [SearchFilter filter = const SearchFilter()]) async => const Page([]);
}
