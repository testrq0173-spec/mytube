// What Home and Shorts become for two different viewers:
// `flutter test --run-skipped test/taste_live_test.dart`.
@Skip('Needs the network')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/feed.dart';
import 'package:mytube/data/library.dart';
import 'package:mytube/data/models.dart';

void main() {
  for (final (name, long, short) in [
    ('chess', 'chess grandmaster game', 'chess shorts'),
    ('bhajan', 'krishna bhajan', 'krishna bhajan shorts'),
  ]) {
    test(name, () async {
      final t = Tube();
      final lib = Library(null);
      final found = await Future.wait([t.search(long, const SearchFilter(type: 1)), t.search(short)]);
      for (final v in found[0].items.whereType<Video>().where((v) => !v.short && v.length != null).take(5)) {
        lib.watched(v, v.length!);
        stdout.writeln('watched  ${v.channel}: ${v.title}');
      }
      final some = [
        for (final i in found[1].items)
          if (i is Shelf) ...i.items.whereType<Video>().where((v) => v.short) else if (i is Video && i.short) i,
      ].take(3);
      const s = Duration(seconds: 30);
      for (final v in some) {
        lib
          ..watched(v.copyWith(length: s), Duration.zero)
          ..reached(v.id, s, s);
        stdout.writeln('short    ${v.title}');
      }
      final clock = Stopwatch()..start();
      final home = HomeFeed(t, lib, SubscriptionFeed(t, lib))..restart('All');
      final page = await home.more();
      stdout.writeln('--- home $name in ${clock.elapsedMilliseconds} ms, ${home.topics}');
      for (final i in page) {
        stdout.writeln(
          i is Video
              ? '  ${i.channel}: ${i.title}'
              : '  SHORTS ${(i as Shelf).items.map((v) => (v as Video).title).take(6).join(' / ')}',
        );
      }
      clock.reset();
      final shorts = await ShortsFeed(t, lib).more();
      stdout.writeln('--- shorts $name in ${clock.elapsedMilliseconds} ms, ${shorts.length}');
      final seen = await Future.wait([for (final v in shorts.take(9)) t.watch(v.id)]);
      for (final w in seen) {
        stdout.writeln('  ${w.video.channel}: ${w.video.title}');
      }
      expect(page.length, greaterThan(10));
      expect(shorts.length, greaterThan(8));
    });
  }
}
