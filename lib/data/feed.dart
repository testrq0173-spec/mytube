import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'library.dart';
import 'models.dart';
import 'parse.dart' show age;

/// The home page. YouTube gives nothing there without a sign-in, so it's put together
/// here: videos like those watched and liked, new ones from subscriptions, and what's
/// popular this week.
class HomeFeed {
  HomeFeed(this._tube, this._library, this._subs, {Random? random}) : _random = random ?? Random();
  final Tube _tube;
  final Library _library;
  final SubscriptionFeed _subs;
  final Random _random;

  static const topics = [
    'All', 'Music', 'Gaming', 'Live', 'News', 'Movies', 'Comedy', 'Cricket', 'Podcasts', 'Technology', 'Cooking', //
    'Recently uploaded', 'Watched',
  ];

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

  final _shown = <String>{};
  List<Video> _seeds = [];
  List<(String, SearchFilter)> _queries = [];
  String _topic = 'All';
  String? _next;
  bool _started = false;

  /// Starts over, with other seeds, so that pulling down brings something new.
  void restart(String topic) {
    _topic = topic;
    _next = null;
    _started = false;
    _shown.clear();
    // One of each channel, the latest first, mixed a little.
    final by = <String>{};
    final all = [
      for (final h in _library.history.take(60))
        if (!h.short) h.video,
      ..._library.likes.take(20).where((v) => !v.short),
    ];
    final picked = [
      for (final v in all)
        if (by.add(v.channelId ?? v.channel)) v,
    ];
    final near = picked.take(6).toList()..shuffle(_random);
    final far = picked.skip(6).toList()..shuffle(_random);
    _seeds = [...near, ...far];
    _queries = [_popular.first, ..._popular.skip(1).toList()..shuffle(_random)];
  }

  bool get _over => _topic == 'All' ? _seeds.isEmpty && _queries.isEmpty : _started && _next == null;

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
      if (_over) return const [];
      final (q, f) = _asked[_topic] ?? (_topic, _week);
      final p = _next == null ? await _tube.search(q, f) : await _tube.more(_next!, search: true);
      _started = true;
      _next = p.next;
      return _fresh(p.items);
    }
    final first = !_started;
    for (var tries = 0; tries < 3 && !_over; tries++) {
      final likes = [for (var i = 0; i < 3 && _seeds.isNotEmpty; i++) _seeds.removeAt(0)];
      final asks = [for (var i = 0; i < (likes.isEmpty ? 3 : 1) && _queries.isNotEmpty; i++) _queries.removeAt(0)];
      Object? failed;
      Future<List<Item>> or(Future<List<Item>> f) => f.catchError((Object e) {
        failed = e;
        return <Item>[];
      });
      final parts = await Future.wait([
        if (first && _library.subscriptions.isNotEmpty)
          // They go on loading for their own tab; home doesn't wait for a slow one.
          or(_subs.load().then((v) => v.take(12).toList()).timeout(const Duration(seconds: 4), onTimeout: () => [])),
        for (final v in likes) or(_tube.watch(v.id).then((w) => w.related.items)),
        for (final (q, f) in asks) or(_tube.search(q, f).then((p) => p.items)),
      ]);
      final out = _mix([for (final p in parts) _fresh(p)]);
      if (out.isEmpty && failed != null) {
        // Asked for again on the next try.
        _seeds.insertAll(0, likes);
        _queries.insertAll(0, asks);
        throw failed!;
      }
      if (out.isNotEmpty) {
        _started = true;
        return out;
      }
    }
    return const [];
  }

  List<Item> _fresh(List<Item> items) {
    final out = <Item>[];
    for (final i in items) {
      switch (i) {
        case Video v when v.short:
          break; // They have a shelf of their own.
        case Video v:
          if (!v.upcoming && !_library.hidden(v) && _library.partOf(v.id) < 0.9 && _shown.add(v.id)) out.add(v);
        case Shelf s when s.shorts:
          final some = [
            for (final v in s.items.cast<Video>())
              if (_library.partOf(v.id) == 0 && _shown.add(v.id)) v,
          ];
          if (some.length >= 4) out.add(Shelf('Shorts', some));
        default:
          break;
      }
    }
    return out;
  }

  /// One of each in turn, and at most one row of Shorts, after a few videos.
  static List<Item> _mix(List<List<Item>> parts) {
    final videos = <Item>[];
    Shelf? shorts;
    final most = parts.fold(0, (m, p) => max(m, p.length));
    for (var i = 0; i < most; i++) {
      for (final p in parts) {
        if (i >= p.length) continue;
        p[i] is Shelf ? shorts ??= p[i] as Shelf : videos.add(p[i]);
      }
    }
    if (shorts != null) videos.insert(min(2, videos.length), shorts);
    return videos;
  }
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
