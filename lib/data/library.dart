import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'parse.dart' show Json;

class Watched {
  Watched(this.video, this.at, this.position, this.short);
  final Video video;
  DateTime at;
  Duration position;
  final bool short;

  /// How much of it was seen, 0 to 1.
  double get part {
    final all = video.length?.inMilliseconds ?? 0;
    return all <= 0 ? 0 : (position.inMilliseconds / all).clamp(0, 1).toDouble();
  }

  /// Where to go on: from the start when it was seen to the end, or hardly begun.
  Duration get resume => part > 0.95 || position < const Duration(seconds: 5) ? Duration.zero : position;

  Json toJson() => {'v': video.toJson(), 'at': at.millisecondsSinceEpoch, 'p': position.inMilliseconds};
  factory Watched.fromJson(Json j) {
    final v = Video.fromJson(j['v'] as Json);
    return Watched(
      v,
      DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      Duration(milliseconds: j['p'] as int? ?? 0),
      v.short,
    );
  }
}

/// A playlist made on this phone.
class OwnList {
  OwnList(this.id, this.name, this.videos);
  final String id;
  String name;
  final List<Video> videos;
  Json toJson() => {'id': id, 'name': name, 'videos': videos.map((v) => v.toJson()).toList()};
  factory OwnList.fromJson(Json j) =>
      OwnList('${j['id']}', '${j['name']}', [for (final v in j['videos'] as List) Video.fromJson(v as Json)]);
}

/// Everything the viewer has here: subscriptions, history, likes, playlists. It's kept in
/// one file on the phone and sent nowhere.
class Library extends ChangeNotifier {
  Library(this._file) {
    _load();
  }

  final File? _file;

  final subscriptions = <Channel>[];
  final history = <Watched>[];
  final likes = <Video>[];
  final dislikes = <String>{};
  final later = <Video>[];
  final lists = <OwnList>[];
  final saved = <Playlist>[];
  final searches = <String>[];
  final hiddenVideos = <String>{};
  final hiddenChannels = <String>{};
  final _seen = <String, Watched>{};

  void _load() {
    final f = _file;
    if (f == null) return;
    Json? j;
    // The older copy, should the phone have gone off while this one was written.
    for (final from in [f, File('${f.path}.old')]) {
      if (j != null || !from.existsSync()) continue;
      try {
        j = jsonDecode(from.readAsStringSync()) as Json;
      } catch (e) {
        debugPrint('library ${from.path}: $e');
      }
    }
    if (j == null) return;
    void read<T>(String key, List<T> into, T Function(Json) make) {
      for (final x in j![key] as List? ?? const []) {
        try {
          into.add(make(x as Json));
        } catch (e) {
          debugPrint('library $key: $e');
        }
      }
    }

    read('subscriptions', subscriptions, Channel.fromJson);
    read('history', history, Watched.fromJson);
    read('likes', likes, Video.fromJson);
    read('later', later, Video.fromJson);
    read('lists', lists, OwnList.fromJson);
    read('saved', saved, Playlist.fromJson);
    Iterable<String> names(String key) => (j![key] as List? ?? const []).whereType<String>();
    dislikes.addAll(names('dislikes'));
    searches.addAll(names('searches'));
    hiddenVideos.addAll(names('hiddenVideos'));
    hiddenChannels.addAll(names('hiddenChannels'));
    for (final w in history) {
      _seen[w.video.id] = w;
    }
  }

  Json toJson() => {
    'version': 1,
    'subscriptions': subscriptions.map((c) => c.toJson()).toList(),
    'history': history.map((h) => h.toJson()).toList(),
    'likes': likes.map((v) => v.toJson()).toList(),
    'dislikes': dislikes.toList(),
    'later': later.map((v) => v.toJson()).toList(),
    'lists': lists.map((l) => l.toJson()).toList(),
    'saved': saved.map((p) => p.toJson()).toList(),
    'searches': searches,
    'hiddenVideos': hiddenVideos.toList(),
    'hiddenChannels': hiddenChannels.toList(),
  };

  Timer? _soon;
  void _changed({bool tell = true}) {
    if (tell) notifyListeners();
    if (_file != null) _soon ??= Timer(const Duration(seconds: 1), save);
  }

  void save() {
    _soon?.cancel();
    _soon = null;
    final f = _file;
    if (f == null) return;
    try {
      final next = File('${f.path}.new')..writeAsStringSync(jsonEncode(toJson()), flush: true);
      if (f.existsSync()) f.renameSync('${f.path}.old');
      next.renameSync(f.path);
    } catch (e) {
      debugPrint('library: $e');
    }
  }

  // Subscriptions
  bool subscribed(String? id) => subscriptions.any((c) => c.id == id);
  void subscribe(Channel c, bool on) {
    if (c.id.isEmpty) return;
    subscriptions.removeWhere((s) => s.id == c.id);
    if (on) subscriptions.insert(0, c);
    _changed();
  }

  // History
  Watched? seen(String id) => _seen[id];
  double partOf(String id) => _seen[id]?.part ?? 0;

  /// The video is on now, at [position]. Listeners are told only when it's a new one, not
  /// every few seconds.
  void watched(Video v, Duration position) {
    final old = _seen[v.id];
    final first = history.isEmpty || history.first.video.id != v.id;
    if (old != null) history.remove(old);
    final now = Watched(v, DateTime.now(), position, v.short);
    _seen[v.id] = now;
    history.insert(0, now);
    if (history.length > 2000) _seen.remove(history.removeLast().video.id);
    _changed(tell: first);
  }

  /// How far [id], which is in the history already, was seen in the end.
  void reached(String id, Duration position, Duration? length) {
    final old = _seen[id];
    if (old == null) return;
    final i = history.indexOf(old);
    final v = length == null ? old.video : old.video.copyWith(length: length);
    history[i] = _seen[id] = Watched(v, old.at, position, old.short);
    _changed(tell: false);
  }

  void forget(String id) {
    history.removeWhere((h) => h.video.id == id);
    _seen.remove(id);
    _changed();
  }

  void clearHistory() {
    history.clear();
    _seen.clear();
    _changed();
  }

  // Likes
  bool liked(String id) => likes.any((v) => v.id == id);
  void like(Video v, bool on) {
    likes.removeWhere((x) => x.id == v.id);
    if (on) {
      likes.insert(0, v);
      dislikes.remove(v.id);
    }
    _changed();
  }

  void dislike(Video v, bool on) {
    on ? dislikes.add(v.id) : dislikes.remove(v.id);
    if (on) likes.removeWhere((x) => x.id == v.id);
    _changed();
  }

  // Playlists
  bool isLater(String id) => later.any((v) => v.id == id);
  void setLater(Video v, bool on) {
    later.removeWhere((x) => x.id == v.id);
    if (on) later.insert(0, v);
    _changed();
  }

  OwnList newList(String name) {
    final l = OwnList('${DateTime.now().microsecondsSinceEpoch}', name, []);
    lists.insert(0, l);
    _changed();
    return l;
  }

  void rename(OwnList l, String name) {
    l.name = name;
    _changed();
  }

  void delete(OwnList l) {
    lists.remove(l);
    _changed();
  }

  void put(OwnList l, Video v, bool on) {
    l.videos.removeWhere((x) => x.id == v.id);
    if (on) l.videos.add(v);
    _changed();
  }

  void move(OwnList l, int from, int to) {
    l.videos.insert(to, l.videos.removeAt(from));
    _changed();
  }

  bool isSaved(String id) => saved.any((p) => p.id == id);
  void keep(Playlist p, bool on) {
    saved.removeWhere((x) => x.id == p.id);
    if (on) saved.insert(0, p);
    _changed();
  }

  // Search
  void searched(String q) {
    searches
      ..remove(q)
      ..insert(0, q);
    if (searches.length > 100) searches.removeLast();
    _changed();
  }

  void unsearch(String q) {
    searches.remove(q);
    _changed();
  }

  void clearSearches() {
    searches.clear();
    _changed();
  }

  // Feeds
  bool hidden(Video v) => hiddenVideos.contains(v.id) || hiddenChannels.contains(v.channelId);
  void hideVideo(String id, [bool on = true]) {
    on ? hiddenVideos.add(id) : hiddenVideos.remove(id);
    _changed();
  }

  void hideChannel(String id, [bool on = true]) {
    on ? hiddenChannels.add(id) : hiddenChannels.remove(id);
    _changed();
  }

  void unhideAll() {
    hiddenVideos.clear();
    hiddenChannels.clear();
    _changed();
  }
}
