import 'dart:math';

import 'library.dart';
import 'models.dart';

/// What the viewer likes, worked out on the phone from what's in the [Library]: how much of
/// each video was seen and how long ago, likes, subscriptions and searches.
class Taste {
  Taste(Library library, {DateTime? now}) : _library = library {
    final today = now ?? DateTime.now();
    final liked = {for (final v in library.likes) v.id};
    final names = <String, (String, double)>{};

    void learn(Video v, double w) {
      final c = v.channelId;
      if (c != null) {
        _channels[c] = (_channels[c] ?? 0) + w;
        if (v.channel.isNotEmpty) names[c] = (v.channel, _channels[c]!);
      }
      for (final t in words(v.title)) {
        _words[t] = (_words[t] ?? 0) + (w < 0 ? w / 2 : w);
      }
    }

    for (final h in library.history) {
      if (library.hidden(h.video)) continue;
      final days = max(0, today.difference(h.at).inMinutes) / (24 * 60);
      var w = interest(h);
      if (liked.contains(h.video.id)) w = max(w, 0) + 1.5;
      if (library.dislikes.contains(h.video.id)) w = -2;
      // Half as much every three weeks.
      w *= pow(0.5, days / 21);
      learn(h.video, w);
      if (w > 0.02) (h.short ? shorts : videos).add((h.video, w));
    }
    final seen = {for (final h in library.history) h.video.id};
    void kept(Iterable<Video> all, double most) {
      for (final (i, v) in all.take(100).indexed) {
        if (library.hidden(v) || !seen.add(v.id)) continue;
        final w = most * pow(0.97, i);
        learn(v, w);
        (v.short ? shorts : videos).add((v, w));
      }
    }

    kept(library.likes, 1.5);
    kept(library.later, 0.4);
    kept(library.lists.expand((l) => l.videos), 0.4);
    for (final c in library.subscriptions) {
      _channels[c.id] = (_channels[c.id] ?? 0) + 1;
    }
    for (final (i, q) in library.searches.take(20).indexed) {
      for (final t in words(q)) {
        _words[t] = (_words[t] ?? 0) + 0.8 * pow(0.9, i);
      }
    }
    final best = names.values.where((n) => n.$2 >= 1).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    channels = [for (final n in best) n.$1];
  }

  final Library _library;
  final _channels = <String, double>{};
  final _words = <String, double>{};

  /// What was liked enough to look for more of, and how much.
  final videos = <(Video, double)>[], shorts = <(Video, double)>[];

  /// Names of the channels watched most, the favourite first.
  late final List<String> channels;

  bool get empty => videos.isEmpty && shorts.isEmpty;

  /// What one viewing says: below 0 it was left at once, 1 it was seen to the end.
  static double interest(Watched h) {
    if (h.video.live) return 0.5;
    if (h.position == Duration.zero) return 0; // Only just begun.
    if (h.short) return h.part >= 0.9 ? 0.6 : (h.part < 0.3 ? -0.3 : 0.2);
    if (h.part < 0.1 && h.position < const Duration(seconds: 30)) return -0.2;
    // A quarter of an hour of a long one says as much as the whole of a short one.
    return 0.3 + 0.7 * max(h.part, min(1, h.position.inSeconds / 900));
  }

  /// How well [v] suits: about 0 for the unknown, up to 1.8 or so.
  double score(Video v) {
    double full(double w, double half) => w < 0 ? max(-1, w) : w / (w + half);
    final fits = [for (final t in words(v.title)) full(_words[t] ?? 0, 1.5)]..sort((a, b) => b.compareTo(a));
    final said = fits.isEmpty ? 0.0 : fits.take(3).fold(0.0, (s, x) => s + x) / 3;
    return 0.8 * full(_channels[v.channelId] ?? 0, 1.5) + said;
  }

  /// [items] with what suits moved up a little; YouTube's own order counts for most.
  List<Item> rank(List<Item> items) {
    if (empty) return items;
    final all = [
      for (final (i, v) in items.whereType<Video>().where((v) => !_library.hidden(v)).indexed)
        (v, score(v) - i * 0.15 - (_library.partOf(v.id) > 0.9 ? 1 : 0)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final next = all.iterator;
    return [
      for (final i in items)
        if (i is! Video) i else if (next.moveNext()) next.current.$1,
    ];
  }

  /// A fixed subject's place among others, by words it goes with.
  double about(Iterable<String> some) => some.fold(0, (m, w) => max(m, _words[w] ?? 0));

  /// What [v] is about in two words, those that count most here; empty when none do.
  String subject(Video v) {
    final all = words(v.title).where((t) => (_words[t] ?? 0) > 0 && !RegExp(r'^\d+$').hasMatch(t)).toList();
    final best = (all.toList()..sort((a, b) => _words[b]!.compareTo(_words[a]!))).take(2).toSet();
    return all.where(best.contains).join(' ');
  }

  static final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
  static const _empty = {
    'the', 'and', 'for', 'with', 'you', 'your', 'this', 'that', 'from', 'are', 'was', 'what', 'how', 'why', 'who', //
    'when', 'his', 'her', 'she', 'our', 'out', 'can', 'not', 'but', 'all', 'one', 'has', 'have', 'will', 'into',
    'just', 'get', 'got', 'its', 'official', 'video', 'videos', 'full', 'new', 'latest', 'episode', 'part', 'feat',
    'shorts', 'short', 'viral', 'trending', 'youtube', 'ytshorts', 'fyp', 'foryou', 'subscribe', 'live', '2024',
    '2025', '2026', '2027', 'best', 'top', 'vs', 'hai', 'hain', 'aur', 'nahi', 'kya', 'mein', 'se', 'ka', 'ki', 'ke',
    'ko', 'ne', 'के', 'की', 'का', 'में', 'है', 'हैं', 'और', 'से', 'को', 'ने', 'पर', 'यह', 'क्या', 'एक', 'भी', 'नहीं',
  };

  /// The words of a title that say what it's about.
  static Set<String> words(String title) => {
    for (final m in _word.allMatches(title.toLowerCase()))
      if (m[0]!.length > 1 && !_empty.contains(m[0]) && (m[0]!.length > 2 || m[0]!.codeUnitAt(0) > 0x24F)) m[0]!,
  };

  /// Some of [from], the heavier the likelier, no two of a channel.
  static List<Video> draw(List<(Video, double)> from, int n, Random random, {Set<String> but = const {}}) {
    final keys = [
      for (final (v, w) in from)
        if (!but.contains(v.id)) (v, pow(random.nextDouble(), 1 / w)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final by = <String>{};
    return [
      for (final (v, _) in keys)
        if (by.add(v.channelId ?? v.channel)) v,
    ].take(n).toList();
  }
}
