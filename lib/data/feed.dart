import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'library.dart';
import 'models.dart';
import 'parse.dart' show age;
import 'taste.dart';

/// The home page. YouTube gives nothing there without a sign-in, so it's put together
/// here, by [Taste]: videos related to those watched and liked, what was searched for, new
/// ones from subscriptions, and a little of what's popular so that there's something new.
class HomeFeed {
  HomeFeed(this._tube, this._library, this._subs, {Random? random}) : _random = random ?? Random() {
    topics = _topics(Taste(_library));
  }
  final Tube _tube;
  final Library _library;
  final SubscriptionFeed _subs;
  final Random _random;

  /// The chips: the viewer's own subjects, then the usual ones, those that suit first.
  late List<String> topics;

  /// Words that say a viewer likes a subject.
  static const _subjects = <String, List<String>>{
    'Music': ['song', 'songs', 'music', 'lyrics', 'lyrical', 'audio', 'remix', 'lofi', 'singer'],
    'Gaming': ['gaming', 'gameplay', 'game', 'minecraft', 'gta', 'bgmi', 'pubg', 'freefire', 'roblox', 'fortnite'],
    'Live': [],
    'News': ['news', 'breaking', 'election', 'modi', 'समाचार', 'न्यूज़'],
    'Movies': ['movie', 'trailer', 'teaser', 'film', 'scene', 'netflix'],
    'Comedy': ['comedy', 'funny', 'prank', 'standup', 'roast'],
    'Cricket': ['cricket', 'ipl', 'kohli', 'dhoni', 'rohit', 'highlights', 't20', 'odi'],
    'Podcasts': ['podcast', 'interview'],
    'Technology': ['tech', 'review', 'phone', 'iphone', 'laptop', 'unboxing', 'android'],
    'Cooking': ['recipe', 'cooking', 'food', 'kitchen'],
  };

  List<String> _topics(Taste t) {
    final usual = _subjects.keys.toList();
    final place = {for (final (i, s) in usual.indexed) s: t.about(_subjects[s]!) - i * 0.001};
    usual.sort((a, b) => place[b]!.compareTo(place[a]!));
    final own = <String>[];
    void add(String s) {
      final known = [...own, ...usual].any((x) => x.toLowerCase() == s.toLowerCase());
      if (!known && s.length <= 26) own.add(s);
    }

    t.channels.take(4).forEach(add);
    _library.searches.take(2).forEach(add);
    return ['All', ...own, ...usual, 'Recently uploaded', 'Watched'];
  }

  static const _week = SearchFilter(type: 1, date: 3);
  static const _asked = <String, (String, SearchFilter)>{
    'Music': ('new songs', _week),
    'Gaming': ('gaming', _week),
    'Live': ('live', SearchFilter(live: true)),
    'News': ('news today', SearchFilter(type: 1, date: 2)),
    'Movies': ('movie trailer', _week),
    'Comedy': ('comedy', _week),
    'Cricket': ('cricket highlights', _week),
    'Podcasts': ('podcast full episode', _week),
    'Technology': ('tech review', _week),
    'Cooking': ('recipe', _week),
    'Recently uploaded': ('trending', SearchFilter(type: 1, date: 2)),
  };

  /// What the popular part is made of; no type, so that Shorts come along.
  static const _popular = [
    ('trending videos', SearchFilter(date: 3)),
    ('new songs', _week),
    ('comedy', _week),
    ('movie trailer', _week),
    ('vlog', _week),
    ('cricket highlights', _week),
    ('tech review', _week),
    ('gaming', _week),
    ('podcast', _week),
    ('street food', _week),
    ('science documentary', SearchFilter(type: 1, date: 5)),
    ('travel', _week),
  ];

  /// Shown since this was last started over, and how often before that.
  final _shown = <String>{};
  final _often = <String, int>{};

  /// Found, but not shown yet.
  final _pool = <String, _Found>{};
  final _shorts = <Video>[];
  final _used = <String>{};
  List<(String, SearchFilter)> _queries = [];
  String _topic = 'All';
  String? _next;
  bool _started = false;
  int _page = 0;

  /// Starts over, from other videos, so that pulling down brings something new.
  void restart(String topic) {
    _topic = topic;
    _next = null;
    _started = false;
    _page = 0;
    for (final id in _shown) {
      _often[id] = (_often[id] ?? 0) + 1;
    }
    _shown.clear();
    _pool.clear();
    _shorts.clear();
    _used.clear();
    _queries = [_popular.first, ..._popular.skip(1).toList()..shuffle(_random)];
    if (topic == 'All') topics = _topics(Taste(_library));
  }

  /// The next page, empty when there's no more.
  Future<List<Item>> more() async {
    if (_topic == 'Watched') {
      if (_started) return const [];
      _started = true;
      return [
        for (final h in _library.history.take(200))
          if (!h.short) h.video,
      ];
    }
    if (_topic != 'All') {
      if (_started && _next == null) return const [];
      final (q, f) = _asked[_topic] ?? (_topic, const SearchFilter());
      final p = _next == null ? await _tube.search(q, f) : await _tube.more(_next!, search: true);
      _started = true;
      _next = p.next;
      _take(p.items, 0, 0);
      return _best(Taste(_library), 100);
    }
    Object? failed;
    for (var tries = 0; tries < 3; tries++) {
      // Worked out anew for each page: what was watched a minute ago counts already.
      final taste = Taste(_library);
      if (_pool.length < 40) failed = await _find(taste);
      final out = _best(taste, 20);
      if (out.isNotEmpty) {
        _started = true;
        _page++;
        return out;
      }
      if (failed != null) throw failed;
    }
    return const [];
  }

  /// Asks YouTube for more to choose from; gives back what went wrong if nothing came.
  Future<Object?> _find(Taste taste) async {
    final first = !_started;
    final from = Taste.draw(taste.videos, 3, _random, but: _used);
    // What was searched for, or for someone who watches only Shorts, whose.
    final own = [
      for (final q in [..._library.searches.take(8), if (taste.videos.length < 3) ...taste.channels.take(4)])
        if (!_used.contains('?$q')) q,
    ]..shuffle(_random);
    final asks = [
      if (!taste.empty || _library.searches.isNotEmpty)
        for (final q in own.take(from.length < 2 ? 2 : 1)) (q, const SearchFilter(date: 5), 0.25),
    ];
    // The less is known, the more of what everyone watches; later on a little now and then.
    final popular = taste.empty && asks.isEmpty
        ? 3
        : from.length + asks.length < 3
        ? 1
        : _page % 3 == 1
        ? 1
        : 0;
    for (var i = 0; i < popular && _queries.isNotEmpty; i++) {
      final (q, f) = _queries.removeAt(0);
      asks.add((q, f, taste.empty ? 0 : -0.3));
    }
    Object? failed;
    var worked = 0;
    Future<void> get(String key, double plus, Future<List<Item>> f) async {
      try {
        final got = await f;
        worked++;
        _used.add(key);
        _take(got, _sources++, plus);
      } catch (e) {
        failed = e;
        debugPrint('home $key: $e');
      }
    }

    final most = taste.videos.fold(0.01, (m, v) => max(m, v.$2));
    final weight = {for (final (v, w) in taste.videos) v.id: w / most};
    await Future.wait([
      if (first && _library.subscriptions.isNotEmpty)
        get(
          '+',
          0.3,
          // They go on loading for their own tab; home doesn't wait for a slow one.
          _subs.load().then((v) => v.take(12).toList()).timeout(const Duration(seconds: 4), onTimeout: () => []),
        ),
      for (final v in from) get(v.id, 0.3 + 0.3 * weight[v.id]!, _tube.watch(v.id).then((w) => w.related.items)),
      for (final (q, f, plus) in asks) get('?$q', plus, _tube.search(q, f).then((p) => p.items)),
    ]);
    return worked == 0 ? failed : null;
  }

  int _sources = 0;

  /// Keeps what could be shown of one answer; what comes up in several counts for more.
  void _take(List<Item> items, int source, double plus) {
    var place = 0;
    void one(Video v) {
      if (v.upcoming || _shown.contains(v.id) || _library.hidden(v) || _library.dislikes.contains(v.id)) return;
      if (v.short) {
        if (_library.seen(v.id) == null && _shorts.every((x) => x.id != v.id)) _shorts.add(v);
        return;
      }
      if (_library.partOf(v.id) >= 0.9) return;
      final old = _pool[v.id];
      final w = plus - 0.03 * place++;
      old == null ? _pool[v.id] = _Found(v, w, source) : old.plus = max(old.plus, w) + 0.35;
    }

    for (final i in items) {
      switch (i) {
        case Video v:
          one(v);
        case Shelf s:
          s.items.whereType<Video>().where((v) => v.short).forEach(one);
        default:
          break;
      }
    }
  }

  /// The best [n] of what was found, without one channel or one source taking over.
  List<Item> _best(Taste taste, int n) {
    final own = _topic != 'All'; // A search's own order is kept there.
    final left = [
      for (final f in _pool.values)
        (
          f,
          own
              ? 0.0
              : f.plus +
                    taste.score(f.video) -
                    0.5 * min(3, _often[f.video.id] ?? 0) -
                    (_library.partOf(f.video.id) > 0 ? 0.4 : 0) +
                    0.25 * _random.nextDouble(),
        ),
    ];
    final out = <Item>[];
    final channels = <String, int>{}, sources = <int, int>{};
    while (left.isNotEmpty && out.length < n) {
      var best = 0;
      if (!own) {
        double now(int i) {
          final (f, w) = left[i];
          return w - 0.45 * (channels[f.video.channelId ?? f.video.channel] ?? 0) - 0.12 * (sources[f.source] ?? 0);
        }

        for (var i = 1; i < left.length; i++) {
          if (now(i) > now(best)) best = i;
        }
      }
      final (f, _) = left.removeAt(best);
      channels.update(f.video.channelId ?? f.video.channel, (c) => c + 1, ifAbsent: () => 1);
      sources.update(f.source, (c) => c + 1, ifAbsent: () => 1);
      _pool.remove(f.video.id);
      _shown.add(f.video.id);
      out.add(f.video);
    }
    if (_shorts.length >= 4) {
      final row = _shorts.toList();
      if (!own) {
        double worth(Video v) => taste.score(v) - 0.5 * (_often[v.id] ?? 0);
        final worths = {for (final (i, v) in row.indexed) v.id: worth(v) - i * 0.02};
        row.sort((a, b) => worths[b.id]!.compareTo(worths[a.id]!));
      }
      final some = row.take(12).toList();
      _shown.addAll(some.map((v) => v.id));
      _shorts.removeWhere(some.contains);
      out.insert(min(2, out.length), Shelf('Shorts', some));
    }
    return out;
  }
}

class _Found {
  _Found(this.video, this.plus, this.source);
  final Video video;
  double plus;
  final int source;
}

/// Shorts one after the other: like those watched to the end and liked, with now and then
/// one from anywhere. What's watched on the way counts at once.
class ShortsFeed {
  ShortsFeed(this._tube, this._library, {this.first, Random? random}) : _random = random ?? Random();
  final Tube _tube;
  final Library _library;

  /// The one it was opened with, whose like come first.
  final Video? first;
  final Random _random;

  final _used = <String>{};
  final _given = <String>{};

  /// Where answers to earlier ones go on.
  final _on = <String>[], _results = <String>[];
  String? _any;
  bool _anyAsked = false;

  /// The next few, empty when there's no more.
  Future<List<Video>> more() async {
    Object? failed;
    for (var tries = 0; tries < 4; tries++) {
      final taste = Taste(_library);
      final parts = <Future<List<Video>>>[];
      Future<List<Video>> or(String key, Future<List<Video>> f) => f.then(
        (v) {
          _used.add(key);
          return v;
        },
        onError: (Object e) {
          failed = e;
          debugPrint('shorts $key: $e');
          return <Video>[];
        },
      );
      final start = first;
      final like = [
        if (start != null && !_used.contains(start.id)) start,
        ...Taste.draw(taste.shorts, 3, _random, but: _used),
      ].take(3).toList();
      final subjects = {
        for (final v in [
          ?start,
          ...Taste.draw([...taste.shorts, ...taste.videos], 8, _random),
        ])
          taste.subject(v),
      }.where((s) => s.isNotEmpty && !_used.contains('?$s'));
      for (final s in subjects.take(2)) {
        parts.add(
          or(
            '?$s',
            _tube.search('$s shorts').then((p) {
              if (p.next != null) _results.add(p.next!);
              return _in(p.items, taste).take(8).toList();
            }),
          ),
        );
      }
      // YouTube's own list strays from the subject after a few.
      for (final v in like) {
        parts.add(or(v.id, _like(v.id).then((all) => all.take(v == start ? 5 : 2).toList())));
      }
      // Without enough of them, the Shorts that YouTube shows beside the videos watched.
      if (like.length < 3) {
        for (final v in Taste.draw(taste.videos, 3 - like.length, _random, but: _used)) {
          parts.add(or(v.id, _tube.watch(v.id).then((w) => _in(w.related.items, taste))));
        }
      }
      if (parts.length < 2) {
        for (final q in _library.searches.take(6).where((q) => !_used.contains('?$q')).take(1)) {
          parts.add(or('?$q', _tube.search('$q shorts').then((p) => _in(p.items, taste))));
        }
      }
      if (parts.length < 3 && _results.isNotEmpty) {
        parts.add(or('>', _tube.more(_results.removeAt(0), search: true).then((p) => _in(p.items, taste))));
      }
      final known = parts.isNotEmpty;
      if (!known && _on.isNotEmpty) parts.add(or('>', _further(_on.removeAt(0))));
      parts.add(or('*', _anything()));
      final got = await Future.wait(parts);
      final any = got.removeLast();
      final out = <Video>[];
      void add(Video v) {
        if (_library.seen(v.id) != null || _library.dislikes.contains(v.id) || _library.hidden(v)) return;
        if (_given.add(v.id)) out.add(v);
      }

      final most = got.fold(0, (m, p) => max(m, p.length));
      for (var i = 0; i < most; i++) {
        for (final p in got) {
          if (i < p.length) add(p[i]);
        }
      }
      // One in six from anywhere, or all of them while nothing is known.
      if (out.isEmpty) {
        any.forEach(add);
      } else {
        final some = any.where((v) => !_given.contains(v.id) && _library.seen(v.id) == null).take(out.length ~/ 5);
        for (final (i, v) in some.toList().indexed) {
          _given.add(v.id);
          out.insert(min(out.length, 5 + i * 6), v);
        }
      }
      if (out.isNotEmpty) return out;
      if (failed != null) throw failed!;
      if (!known && _on.isEmpty && _results.isEmpty && _anyAsked && _any == null) break;
    }
    return const [];
  }

  Future<List<Video>> _like(String id) => _further(Tube.shortsLike(id));

  Future<List<Video>> _further(String token) async {
    final got = await _tube.shorts(token);
    if (got.next != null) _on.add(got.next!);
    return [for (final id in got.ids) Video(id: id, title: '', short: true)];
  }

  Future<List<Video>> _anything() async {
    final out = <Video>[];
    // The first answer holds just one, so it's asked on until there are a few.
    while (out.length < 4 && (!_anyAsked || _any != null)) {
      final got = await _tube.shorts(_any);
      _anyAsked = true;
      _any = got.next;
      out.addAll([for (final id in got.ids) Video(id: id, title: '', short: true)]);
    }
    return out;
  }

  static List<Video> _in(List<Item> items, Taste taste) => [
    for (final i in items)
      if (i is Video && i.short) i else if (i is Shelf) ...i.items.whereType<Video>().where((v) => v.short),
  ]..sort((a, b) => taste.score(b).compareTo(taste.score(a)));
}

/// The newest videos of the channels subscribed to, asked of each channel's own page.
class SubscriptionFeed extends ChangeNotifier {
  SubscriptionFeed(this._tube, this._library);
  final Tube _tube;
  final Library _library;
  final _of = <String, ({DateTime at, List<Video> videos})>{};
  Future<List<Video>>? _loading;

  List<Video> get videos => _sorted();

  /// What's new, newest first; [again] asks even for what was asked a moment ago.
  Future<List<Video>> load({bool again = false}) => _loading ??= _load(again).whenComplete(() => _loading = null);

  Future<List<Video>> _load(bool again) async {
    final wanted = [
      for (final c in _library.subscriptions)
        if (again || _of[c.id] == null || DateTime.now().difference(_of[c.id]!.at) > const Duration(minutes: 15)) c,
    ];
    Object? failed;
    var worked = 0;
    // Four at a time: a phone's connection has no use for more.
    Future<void> work() async {
      while (wanted.isNotEmpty) {
        final c = wanted.removeAt(0);
        try {
          final got = await Future.wait([
            _tube.channelTab(c.id, Tube.videosTab),
            _tube.channelTab(c.id, Tube.shortsTab),
          ]);
          _of[c.id] = (
            at: DateTime.now(),
            videos: [
              for (final (page, _) in got)
                for (final v in page.items.whereType<Video>().take(15))
                  v.copyWith(channel: c.name, channelId: c.id, avatar: c.avatar, verified: c.verified),
            ],
          );
          worked++;
          notifyListeners();
        } catch (e) {
          failed = e;
          debugPrint('subscription ${c.name}: $e');
        }
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) work()]);
    if (worked == 0 && failed != null && videos.isEmpty) throw failed!;
    return videos;
  }

  List<Video> _sorted() {
    final all = [
      for (final c in _library.subscriptions)
        for (final v in _of[c.id]?.videos ?? const <Video>[])
          if (!v.upcoming) v,
    ];
    final order = {for (final (i, v) in all.indexed) v: i};
    return all..sort((a, b) {
      final d = age(a.when).compareTo(age(b.when));
      return d != 0 ? d : order[a]!.compareTo(order[b]!);
    });
  }
}
