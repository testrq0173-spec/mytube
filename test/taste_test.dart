import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/feed.dart';
import 'package:mytube/data/library.dart';
import 'package:mytube/data/models.dart';
import 'package:mytube/data/taste.dart';

Video vid(String id, String title, String channel, {bool short = false}) => Video(
  id: id,
  title: title,
  channel: channel,
  channelId: 'UC$channel',
  length: const Duration(minutes: 10),
  short: short,
);

/// Related videos and Shorts are of the same subject as what they're asked for: "chess3" gives "chess…".
class SubjectTube extends Tube {
  final asked = <String>[];
  int _n = 0;
  static String of(String id) => RegExp('^[a-z]+').firstMatch(id)![0]!;
  List<Video> some(String s, int n, {bool short = false}) => [
    for (var i = 0; i < n; i++) vid('$s${short ? 's' : 'v'}${_n++}', '$s number', '$s${i % 6}', short: short),
  ];

  @override
  Future<WatchInfo> watch(String id, {String? playlist}) async {
    asked.add(id);
    final s = of(id).replaceAll(RegExp(r'[vs]$'), '');
    return WatchInfo(video: vid(id, s, s), related: Page([...some(s, 15), Shelf('Shorts', some(s, 5, short: true))]));
  }

  @override
  Future<Page> search(String query, [SearchFilter filter = const SearchFilter()]) async {
    asked.add('?$query');
    for (final s in ['chess', 'cook']) {
      if (query.contains(s)) return Page([Shelf('Shorts', some(s, 6, short: true))]);
    }
    return Page(some('popular', 20));
  }

  @override
  Future<({List<String> ids, String? next})> shorts([String? token]) async {
    asked.add('s:$token');
    for (final s in ['chess', 'cook']) {
      if (token == Tube.shortsLike('${s}short')) {
        return (ids: [for (final v in some(s, 8, short: true)) v.id], next: null);
      }
    }
    return (ids: [for (final v in some('any', 4, short: true)) v.id], next: 'on${_n++}');
  }
}

void main() {
  Library chess() {
    final l = Library(null);
    for (var i = 0; i < 6; i++) {
      l.watched(vid('chessv9$i', 'chess opening $i', 'chess$i'), const Duration(minutes: 9));
    }
    return l;
  }

  String subject(Video v) => RegExp('chess|cook|popular|any').firstMatch(v.id)?[0] ?? v.id;
  Map<String, int> count(Iterable<Video> all) {
    final m = <String, int>{};
    for (final v in all) {
      m.update(subject(v), (n) => n + 1, ifAbsent: () => 1);
    }
    return m;
  }

  test('what was seen counts by how much of it was, what was left at once against it', () {
    Watched w(Duration at, {bool short = false, Duration length = const Duration(minutes: 10)}) =>
        Watched(Video(id: 'x', title: '', length: length), DateTime.now(), at, short);
    expect(Taste.interest(w(const Duration(minutes: 10))), 1);
    expect(Taste.interest(w(const Duration(minutes: 5))), closeTo(0.65, 0.01));
    expect(Taste.interest(w(const Duration(minutes: 20), length: const Duration(hours: 3))), 1);
    expect(Taste.interest(w(const Duration(seconds: 8))) < 0, true);
    expect(Taste.interest(w(Duration.zero)), 0);
    const s = Duration(seconds: 40);
    expect(Taste.interest(w(s, short: true, length: s)), 0.6);
    expect(Taste.interest(w(const Duration(seconds: 3), short: true, length: s)) < 0, true);
  });

  test('the latest counts for more than what was watched months ago', () {
    final l = Library(null)
      ..watched(vid('cookv1', 'cook rice', 'cook'), const Duration(minutes: 10))
      ..watched(vid('chessv1', 'chess opening', 'chess'), const Duration(minutes: 10));
    l.history.last.at = DateTime.now().subtract(const Duration(days: 90));
    final t = Taste(l);
    expect(t.score(vid('a', 'chess endgame', 'x')) > t.score(vid('b', 'cook dal', 'x')), true);
    expect(t.score(vid('c', 'nothing known', 'x')), 0);
  });

  test('words leave out what every title has, and know Hindi', () {
    expect(Taste.words('Official Video | Chess की Opening हिन्दी में #shorts'), {'chess', 'opening', 'हिन्दी'});
  });

  test('home is made of what was watched, without one channel taking over', () async {
    final tube = SubjectTube();
    final l = chess();
    final f = HomeFeed(tube, l, SubscriptionFeed(tube, l), random: Random(1))..restart('All');
    final seen = <String>{};
    final all = <Video>[];
    for (var i = 0; i < 4; i++) {
      final page = await f.more();
      final v = page.whereType<Video>().toList();
      final by = <String, int>{};
      for (final x in v) {
        expect(seen.add(x.id), true);
        by.update(x.channel, (n) => n + 1, ifAbsent: () => 1);
      }
      if (i == 0) expect(by.values.reduce(max) <= 5, true, reason: '$by');
      expect(page.whereType<Shelf>().every((s) => s.shorts && s.items.length >= 4), true);
      all.addAll(v);
    }
    final n = count(all);
    expect(n['chess']! > all.length * 0.7, true, reason: '$n');
  });

  test('what is watched while scrolling shapes the next page', () async {
    final tube = SubjectTube();
    final l = chess();
    final f = HomeFeed(tube, l, SubscriptionFeed(tube, l), random: Random(2))..restart('All');
    await f.more();
    for (var i = 0; i < 6; i++) {
      final v = vid('cookv9$i', 'cook curry $i', 'cook$i');
      l
        ..watched(v, const Duration(minutes: 10))
        ..like(v, true);
    }
    final later = [for (var i = 0; i < 3; i++) ...(await f.more()).whereType<Video>()];
    expect(count(later)['cook'] ?? 0, greaterThan(10));
  });

  test('with nothing known it is what is popular, and disliked or finished ones stay away', () async {
    final tube = SubjectTube();
    final l = Library(null);
    final f = HomeFeed(tube, l, SubscriptionFeed(tube, l), random: Random(3))..restart('All');
    final page = (await f.more()).whereType<Video>().toList();
    expect(count(page).keys, ['popular']);
    expect(tube.asked.length, 3);
    expect(f.topics.first, 'All');
    expect(HomeFeed(tube, chess(), SubscriptionFeed(tube, l)).topics.length > f.topics.length - 1, true);
  });

  test('Shorts are like those watched and liked, not like those swiped away', () async {
    final tube = SubjectTube();
    final l = Library(null);
    const s = Duration(seconds: 30);
    l
      ..watched(vid('chessshort', 'chess', 'c', short: true).copyWith(length: s), Duration.zero)
      ..reached('chessshort', s, s)
      ..watched(vid('cookshort', 'cook', 'k', short: true).copyWith(length: s), Duration.zero)
      ..reached('cookshort', const Duration(seconds: 2), s);
    final f = ShortsFeed(tube, l, random: Random(1));
    final got = await f.more();
    // Two of YouTube's list, six of a search for the subject.
    expect(count(got), {'chess': 8, 'any': 1});
    expect(tube.asked, isNot(contains('s:${Tube.shortsLike('cookshort')}')));
    // It never runs dry, and never repeats itself.
    final ids = {for (final v in got) v.id};
    for (var i = 0; i < 5; i++) {
      final more = await f.more();
      expect(more, isNotEmpty);
      expect(more.every((v) => ids.add(v.id)), true);
    }
  });

  test('Shorts without any watched come from beside the videos watched, or from anywhere', () async {
    final tube = SubjectTube();
    final n = count(await ShortsFeed(tube, chess(), random: Random(1)).more());
    expect(n['chess'], 21);
    expect(count(await ShortsFeed(tube, Library(null)).more()).keys, ['any']);
  });

  test('Shorts opened from one go on with ones like it', () async {
    final got = await ShortsFeed(SubjectTube(), Library(null), first: vid('cookshort', '', '', short: true)).more();
    expect(count(got)['cook'], 5);
  });

  test('related videos that suit move up, and rows stay where they are', () {
    final t = Taste(chess());
    final row = Shelf('Shorts', [vid('s', 's', 's', short: true)]);
    final out = t.rank([
      for (var i = 0; i < 3; i++) vid('o$i', 'other', 'o$i'),
      row,
      vid('w', 'chess opening', 'chess1'),
      vid('chessv90', 'chess opening', 'chess0'),
    ]);
    expect(out[3], row);
    expect((out.first as Video).id, 'w');
    expect(Taste(Library(null)).rank([row]), [row]);
  });
}
