// What YouTube answers today: `flutter test --run-skipped test/live_test.dart`.
@Skip('Needs the network')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mytube/data/api.dart';
import 'package:mytube/data/update.dart';
import 'package:mytube/data/models.dart';

void say(Object? o) => stdout.writeln(o);
String s(Item i) => switch (i) {
  Video v =>
    'V ${v.id} ${v.short ? 'SHORT ' : ''}${v.live ? 'LIVE ' : ''}"${v.title}" by ${v.channel}/${v.channelId} ${v.verified ? '✓' : ''} ${v.views} | ${v.when} | ${v.length} av:${v.avatar != null} th:${v.thumb != null}',
  Channel c => 'C ${c.name} ${c.id} ${c.handle} ${c.subscribers} ${c.verified}',
  Playlist p => 'P ${p.title} | ${p.by} | ${p.count} ${p.id} ${p.first}',
  Post p => 'O ${p.author} ${p.when} "${p.text.split('\n').first}" ${p.likes} ${p.images.length}',
  Shelf h => 'S "${h.title}" shorts:${h.shorts} n:${h.items.length} -> ${s(h.items.first)}',
};

void main() {
  final t = Tube();
  void show(Page p, [int n = 5]) {
    for (final i in p.items.take(n)) {
      say('  ${s(i)}');
    }
    say('  ... ${p.items.length}, more: ${p.next != null}');
  }

  test('search', () async {
    final p = await t.search('mrbeast');
    show(p, 12);
    show(await t.more(p.next!, search: true), 3);
    show(await t.search('lofi playlist', const SearchFilter(type: 3)), 3);
    show(await t.search('news', const SearchFilter(live: true, type: 1)), 3);
    show(await t.search('songs', const SearchFilter(date: 3, sort: 3)), 3);
    say(await t.suggestions('ariji'));
  });
  test('watch', () async {
    for (final id in ['dQw4w9WgXcQ', '0e3GPea1Tyg']) {
      final w = await t.watch(id);
      say(
        '${s(w.video)}\n ${w.fullViews} ${w.date} likes ${w.likes} subs ${w.subscribers} comments ${w.commentCount} chapters ${w.chapters.length} desc ${w.description.length}',
      );
      show(w.related);
      final c = await t.comments(w.commentsToken!);
      say('comments ${c.count} ${c.sorts.map((s) => s.title)} next ${c.next != null}');
      for (final x in c.comments.take(3)) {
        say('  ${x.author}: ${x.text.split('\n').first} ♥${x.hearted} 📌${x.pinned} ${x.likes} ${x.replies} ${x.when}');
      }
      final r = await t.comments(c.comments.firstWhere((c) => c.repliesToken != null).repliesToken!);
      say('  replies ${r.comments.length} ${r.comments.first.author} ${r.next != null}');
      show(await t.moreRelated(w.related.next!), 1);
    }
  });
  test('channel', () async {
    final c = await t.channel('@MrBeast');
    say('${s(c.channel)} ${c.videoCount} banner ${c.banner != null} ${c.tabs}');
    show(c.home);
    for (final (name, params) in c.tabs) {
      final (p, chips) = await t.channelTab(c.channel.id, params);
      say('$name ${chips.map((c) => c.title)}');
      show(p, 2);
      if (name == 'Videos') {
        show(await t.more(p.next!), 1);
        show(await t.more(chips[1].token), 1);
      }
    }
    final l = await t.playlist('PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI');
    say('${l.title} | ${l.by} | ${l.facts} | ${l.about}');
    show(l.page, 2);
    show(await t.more(l.page.next!), 1);
  });
  test('shorts', () async {
    final a = await t.shorts();
    final b = await t.shorts(a.next);
    final c = await t.shorts(b.next);
    say('${a.ids} ${b.ids} ${c.ids}');
    final p = await t.play(b.ids.first);
    say('${s(p.video)} ${p.aspect}');
  });
  test('play', () async {
    for (final id in ['dQw4w9WgXcQ', 'XqZsoesa55w', '0e3GPea1Tyg']) {
      final p = await t.play(id);
      say(
        '${s(p.video)} dash ${p.dash?.length} hls ${p.hls != null} ${p.aspect} caps ${p.captions.map((c) => c.name)} until ${p.expires}',
      );
      if (p.captions.isNotEmpty) say((await t.captions(p.captions.first)).take(2).map((c) => '${c.start} ${c.text}'));
      final b = p.storyboard?.at(const Duration(seconds: 60), p.video.length!);
      if (b != null) say('board ${b.column},${b.row} ${(await http.get(Uri.parse(b.url))).statusCode}');
      File('build/$id.mpd')
        ..createSync(recursive: true)
        ..writeAsStringSync(p.dash ?? '');
    }
  });

  test('an older version finds the published one and downloads it whole', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // The binding's own answers everything with 400.
    final folder = Directory.systemTemp.createTempSync('mytube_live');
    addTearDown(() => folder.deleteSync(recursive: true));
    final u = Updater(() async => folder, version: '0.1.0');
    await u.check();
    expect((u.state, u.error), (UpdateState.found, ''));
    await u.download();
    expect((u.state, u.error), (UpdateState.ready, ''));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
