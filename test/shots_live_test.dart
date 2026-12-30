// Pictures of every screen with what YouTube has today, in test/shots/:
// `flutter test --run-skipped --update-goldens test/shots_live_test.dart`.
@Skip('Needs the network')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/library.dart';
import 'package:mytube/data/models.dart';
import 'package:mytube/ui/app.dart';
import 'package:mytube/ui/common.dart';
import 'package:mytube/ui/controls.dart';
import 'package:mytube/ui/search_page.dart';
import 'package:mytube/ui/settings_page.dart';
import 'package:mytube/ui/you_page.dart';

import 'fakes.dart';

void main() {
  setUpAll(loadFonts);

  for (final dark in [true, false]) {
    testWidgets(dark ? 'dark' : 'light', timeout: const Timeout(Duration(minutes: 8)), (tester) async {
      HttpOverrides.global = null;
      tester.view
        ..physicalSize = const Size(1080, 2340)
        ..devicePixelRatio = 2.625
        ..padding = const FakeViewPadding(top: 90, bottom: 42)
        ..viewPadding = const FakeViewPadding(top: 90, bottom: 42);
      addTearDown(tester.view.reset);
      final name = dark ? 'dark' : 'light';
      final lib = Library(null);
      final made = (await tester.runAsync(() async {
        final t = Tube(client: OutsideClient());
        final found = await t.search('mrbeast', const SearchFilter(type: 1));
        final vids = found.items.whereType<Video>().toList();
        lib
          ..subscribe((await t.channel('@MrBeast')).channel, true)
          ..subscribe((await t.channel('@tseries')).channel, true)
          ..subscribe((await t.channel('@MKBHD')).channel, true);
        for (final v in vids.take(5)) {
          lib.watched(v, v.length! * 0.4);
        }
        lib
          ..like(vids[2], true)
          ..setLater(vids[3], true)
          ..setLater(vids[4], true)
          ..put(lib.newList('Favourites'), vids[1], true)
          ..searched('arijit singh')
          ..searched('flutter tutorial');
        return make(tube: t, library: lib, settings: {'set_theme': name});
      }))!;
      final app = made;
      await tester.pumpWidget(RepaintBoundary(child: MyTubeApp(make: app.app)));
      Future<void> wait(int seconds) async {
        for (var i = 0; i < seconds * 5; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      Future<void> shot(String what) async {
        await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('shots/${name}_$what.png'));
      }

      BuildContext at() => app.nav.keys[app.nav.tab].currentContext!;

      await wait(8);
      await shot('01_home');
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -900));
      await wait(4);
      await shot('02_home_down');
      if (dark) {
        at().watch(const Video(id: '0e3GPea1Tyg', title: '\$456,000 Squid Game In Real Life!', channel: 'MrBeast'));
        await wait(9);
        app.video.picture = () => const Pic('https://i.ytimg.com/vi/0e3GPea1Tyg/maxresdefault.jpg');
        controlsShown.value = true;
        await app.player.seek(const Duration(seconds: 95));
        await wait(3);
        controlsShown.value = true;
        await wait(1);
        await shot('03_watch');
        await tester.tap(find.text('...more').first);
        await wait(2);
        await shot('04_description');
        app.nav.closePanel();
        await wait(1);
        await tester.tap(find.text('Comments').first);
        await wait(3);
        await shot('05_comments');
        app.nav.closePanel();
        await wait(1);
        controlsShown.value = true;
        await wait(1);
        await tester.tap(find.byTooltip('Settings').last);
        await wait(2);
        await shot('06_player_sheet');
        await tester.tapAt(const Offset(200, 60));
        await wait(1);
        app.nav.expand(false);
        await wait(2);
        await shot('07_mini');
        app.settings.miniBar = true;
        await wait(1);
        await shot('08_mini_bar');
        app.settings.miniBar = false;
        app.nav
          ..expand(true)
          ..setFull(true);
        tester.view
          ..physicalSize = const Size(2340, 1080)
          ..padding = FakeViewPadding.zero;
        await wait(1);
        controlsShown.value = true;
        await wait(1);
        await shot('09_full');
        app.nav
          ..setFull(false)
          ..expand(false);
        tester.view
          ..physicalSize = const Size(1080, 2340)
          ..padding = const FakeViewPadding(top: 90, bottom: 42);
        await app.player.close();
        await wait(1);
      }
      openChannel(at(), lib.subscriptions[1].id);
      await wait(6);
      await shot('10_channel');
      await tester.tap(find.text('Videos').last);
      await wait(5);
      await shot('11_channel_videos');
      app.nav.go(0);
      await wait(1);
      openPlaylist(at(), const Playlist(id: 'PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI', title: ''));
      await wait(5);
      await shot('12_playlist');
      app.nav.go(0);
      await wait(1);
      app.nav.push(const SearchScreen());
      await wait(1);
      await tester.enterText(find.byType(TextField), 'ariji');
      await wait(2);
      await shot('13_suggestions');
      await tester.enterText(find.byType(TextField), 'mrbeast');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await wait(6);
      await shot('14_results');
      await tester.tap(find.byTooltip('Search filters'));
      await wait(1);
      await shot('15_filters');
      await tester.tapAt(const Offset(200, 60));
      await wait(1);
      app.nav.go(2);
      await wait(8);
      await shot('16_subscriptions');
      app.nav.go(3);
      await wait(3);
      await shot('17_you');
      app.nav.push(const HistoryScreen());
      await wait(2);
      await shot('18_history');
      app.nav.push(const SettingsScreen());
      await wait(1);
      await shot('19_settings');
      if (dark) {
        app.video.size = const Size(1080, 1920);
        app.nav.go(1);
        await wait(9);
        await shot('20_shorts');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(app.player.close);
      await tester.pump(const Duration(seconds: 30));
    });
  }
}
