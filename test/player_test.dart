import 'dart:io';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/library.dart';
import 'package:mytube/data/models.dart';
import 'package:mytube/ui/app.dart';
import 'package:mytube/ui/player_layer.dart';
import 'package:mytube/ui/watch_page.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart' show DataSource;

import 'fakes.dart';

/// Answers at once, with videos named after what was asked.
class FakeTube extends Tube {
  int plays = 0;
  bool refuses = false;
  Video v(String id) =>
      Video(id: id, title: 'Video $id', channel: 'Channel', channelId: 'UC1', length: const Duration(minutes: 3));

  @override
  Future<Playable> play(String id) async {
    plays++;
    if (refuses) throw const TubeException('Private video');
    return Playable(
      video: v(id),
      userAgent: 'x',
      dash: '<MPD/>',
      hls: Uri.parse('https://x.test/$id.m3u8'),
      expires: DateTime.now().add(const Duration(hours: 5)),
      aspect: 16 / 9,
    );
  }

  @override
  Future<WatchInfo> watch(String id, {String? playlist}) async => WatchInfo(
    video: v(id),
    likes: '12K',
    subscribers: '1M subscribers',
    description: 'About it 0:30',
    related: Page([v('r1'), v('r2')]),
  );
  @override
  Future<Page> search(String query, [SearchFilter filter = const SearchFilter()]) async =>
      Page([for (var i = 0; i < 8; i++) v('$query$i')]);
  @override
  Future<(Page, List<ChipLink>)> channelTab(String id, String params) async => (const Page([]), const <ChipLink>[]);
}

void main() {
  setUpAll(loadFonts);

  Future<Made> open(WidgetTester t, {Library? library, FakeTube? tube, Map<String, Object> settings = const {}}) async {
    t.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final m = await make(tube: tube ?? FakeTube(), library: library, settings: settings);
    await t.pumpWidget(MyTubeApp(make: m.app));
    await t.pump(const Duration(seconds: 1));
    addTearDown(m.player.close);
    return m;
  }

  Future<void> settle(WidgetTester t, [int ms = 1200]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> end(WidgetTester t, Made m) async {
    await m.player.close();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  BuildContext at(Made m) => m.nav.keys[0].currentContext!;

  testWidgets('a video opens, becomes small, comes back and closes', (t) async {
    final m = await open(t);
    at(m).watch(const Video(id: 'a', title: 'A'));
    await settle(t);
    expect(m.player.playing, true);
    expect(m.video.opened.single, startsWith('data:application/dash+xml'));
    expect(find.byType(WatchPage), findsOneWidget);
    expect(find.text('12K'), findsOneWidget);

    // Back makes it small, and it plays on.
    await t.binding.handlePopRoute();
    await settle(t);
    expect(m.nav.expanded, false);
    expect(m.player.playing, true);
    expect(find.byType(WatchPage), findsNothing);

    await t.tapAt(t.getCenter(find.byTooltip('Pause')) - const Offset(80, 0));
    await settle(t);
    expect(m.nav.expanded, true);

    m.nav.expand(false);
    await settle(t);
    await t.tap(find.byTooltip('Close'));
    await settle(t);
    expect(m.player.video, null);
    expect(find.byType(ProgressLine), findsNothing);
    await end(t, m);
  });

  testWidgets('pulling the video down makes it small', (t) async {
    final m = await open(t);
    at(m).watch(const Video(id: 'a', title: 'A'));
    await settle(t);
    await t.dragFrom(const Offset(200, 60), const Offset(0, 500));
    await settle(t);
    expect(m.nav.expanded, false);
    // And flung off the bottom it's gone.
    final small = t.getCenter(find.byTooltip('Pause'));
    await t.dragFrom(small - const Offset(70, 0), const Offset(0, 300));
    await settle(t);
    expect(m.player.video, null);
    await end(t, m);
  });

  testWidgets('files that don\'t play are followed by HLS, from the same place', (t) async {
    final m = await open(t);
    m.video.broken = (DataSource d) => d.uri!.startsWith('data:');
    m.player.open(
      const Video(id: 'a', title: 'A'),
      from: const Duration(seconds: 40),
    );
    await settle(t, 2500);
    expect(m.video.opened, [startsWith('data:'), 'https://x.test/a.m3u8']);
    expect(m.player.error, null);
    expect(m.player.playing, true);
    expect(m.player.position >= const Duration(seconds: 40), true);
    await end(t, m);
  });

  testWidgets('what YouTube says no to is shown, and tried again on a tap', (t) async {
    final tube = FakeTube()..refuses = true;
    final m = await open(t, tube: tube);
    at(m).watch(const Video(id: 'a', title: 'A'));
    await settle(t);
    expect(find.text('Private video'), findsOneWidget);
    expect(tube.plays, 1);
    tube.refuses = false;
    await t.tap(find.text('Tap to retry'));
    await settle(t);
    expect(m.player.error, null);
    expect(m.player.playing, true);
    await end(t, m);
  });

  testWidgets('goes on where it was left, unless it was seen to the end', (t) async {
    final lib = Library(null);
    Video long(String id) => Video(id: id, title: id, length: const Duration(minutes: 10));
    lib
      ..watched(long('half'), const Duration(minutes: 5))
      ..watched(long('done'), const Duration(minutes: 9, seconds: 50));
    expect(lib.seen('half')!.resume, const Duration(minutes: 5));
    expect(lib.seen('done')!.resume, Duration.zero);
    final m = await open(t, library: lib);
    m.video.length = const Duration(minutes: 10);
    m.player.open(long('half'));
    await settle(t);
    expect(m.player.position >= const Duration(minutes: 5), true);
    await end(t, m);
  });

  testWidgets('the next one counts down, a playlist goes straight on', (t) async {
    final m = await open(t);
    m.player.open(const Video(id: 'a', title: 'A'));
    await settle(t);
    m.video.finish(m.video.last);
    await settle(t, 1500);
    expect(m.player.countdown.value, isNotNull);
    await settle(t, 5000);
    expect(m.player.video!.id, 'r1');

    m.settings.autoplay = false;
    m.video.finish(m.video.last);
    await settle(t, 7000);
    expect(m.player.video!.id, 'r1');
    expect(m.player.playing, false);

    const list = [Video(id: 'x', title: 'X'), Video(id: 'y', title: 'Y')];
    m.player.open(list.first, list: list, name: 'Mine');
    await settle(t);
    m.video.finish(m.video.last);
    await settle(t);
    expect(m.player.video!.id, 'y');
    await m.player.skipToPrevious();
    await settle(t);
    expect(m.player.video!.id, 'x');
    await end(t, m);
  });

  testWidgets('quality and speed', (t) async {
    final m = await open(t);
    m.player.open(const Video(id: 'a', title: 'A'));
    await settle(t);
    final q = await m.player.tracks();
    expect(q.map((q) => q.label), ['2160p', '1080p', '720p', '360p']);
    // Of the two 1080p, the one in the codec that plays.
    expect(q[1].track.id, '0_1');
    await m.player.setLines(720);
    await m.player.setLines(0);
    expect(m.video.chosen, ['0_2', null]);
    await m.player.setSpeed(1.5);
    await m.player.hurry(true);
    await m.player.hurry(false);
    expect(m.video.speeds.skip(m.video.speeds.length - 3), [1.5, 2, 1.5]);
    await end(t, m);
  });

  testWidgets('nothing is kept while history is paused', (t) async {
    final m = await open(t, settings: {'set_pauseHistory': true});
    m.player.open(const Video(id: 'a', title: 'A'));
    await settle(t, 7000);
    await m.player.pause();
    expect(m.library.history, isEmpty);
    m.settings.pauseHistory = false;
    await m.player.play();
    await settle(t, 6000);
    expect(m.library.history.single.video.title, 'Video a');
    await end(t, m);
  });

  test('the library is the same after a restart, and survives a broken file', () {
    final f = File('${Directory.systemTemp.createTempSync('lib').path}/library.json');
    const v = Video(id: 'v', title: 'नमस्ते', channel: 'C', channelId: 'UC1', length: Duration(seconds: 100));
    final a = Library(f)
      ..subscribe(const Channel(id: 'UC1', name: 'C'), true)
      ..watched(v, const Duration(seconds: 50))
      ..like(v, true)
      ..setLater(v, true)
      ..searched('q')
      ..hideChannel('UC2');
    a.put(a.newList('Mine'), v, true);
    a.save();
    final b = Library(f);
    expect(b.toJson(), a.toJson());
    expect(b.partOf('v'), 0.5);
    expect(b.lists.single.videos.single.title, 'नमस्ते');
    b.save(); // Now there's an older copy too.
    f.writeAsStringSync('{"subscr');
    expect(Library(f).subscribed('UC1'), true);
  });
}
