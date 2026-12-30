import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/api.dart';
import '../data/library.dart';
import '../data/manifest.dart';
import '../data/models.dart';
import '../data/settings.dart';
import '../data/taste.dart';
import 'window.dart';

/// Makes what shows a video from its addresses.
VideoPlayerController makeController(Playable p, {required bool hls}) => VideoPlayerController.networkUrl(
  hls || p.dash == null ? p.hls! : Uri.parse('data:application/dash+xml;base64,${base64Encode(utf8.encode(p.dash!))}'),
  formatHint: hls || p.dash == null ? VideoFormat.hls : VideoFormat.dash,
  httpHeaders: {'User-Agent': p.userAgent},
  // It's this app that says when it stops in the background.
  videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
);

/// One quality to choose, "1080p60".
class Quality {
  const Quality(this.lines, this.fps, this.track);
  final int lines, fps;
  final VideoTrack track;
  String get label => '${lines}p${fps > 32 ? fps : ''}';
}

/// The qualities among a player's tracks, best first, one of each size. Where a size comes
/// in two kinds, it's the one in the kind that's playing.
List<Quality> qualities(List<VideoTrack> tracks) {
  String kind(VideoTrack t) => (t.codec ?? '').split('.').first;
  final now = tracks.where((t) => t.isSelected).map(kind).firstOrNull;
  final best = <int, Quality>{};
  for (final t in tracks) {
    final (w, h) = (t.width ?? 0, t.height ?? 0);
    if (w == 0 || h == 0) continue;
    final q = Quality(linesOf(w, h), (t.frameRate ?? 0).round(), t);
    final old = best[q.lines];
    if (old == null || (kind(t) == now && kind(old.track) != now) || (kind(t) == kind(old.track) && q.fps > old.fps)) {
      best[q.lines] = q;
    }
  }
  return best.values.toList()..sort((a, b) => b.lines.compareTo(a.lines));
}

/// Plays one video at a time: on the watch page, in the mini player, in a small window over
/// other apps, and as sound alone with the screen off.
class Player extends BaseAudioHandler with ChangeNotifier, WidgetsBindingObserver {
  Player(this.tube, this.library, this.settings, this.window, {this._make = makeController}) {
    WidgetsBinding.instance.addObserver(this);
    window.onToggle = toggle;
    window.inPip.addListener(notifyListeners);
    settings.addListener(_window);
    // Headphones pulled out. The rest, such as calls, ExoPlayer sees to.
    unawaited(
      AudioSession.instance
          .then<void>((s) {
            s.becomingNoisyEventStream.listen((_) => pause());
          })
          .catchError((Object e) => debugPrint('audio session: $e')),
    );
  }

  final Tube tube;
  final Library library;
  final Settings settings;
  final PhoneWindow window;
  final VideoPlayerController Function(Playable, {required bool hls}) _make;

  Video? _video;
  Playable? _playable;
  WatchInfo? _info;
  VideoPlayerController? _controller;
  Object? _error, _infoError;
  bool _loading = false, _ended = false, _wanted = false;

  /// Goes up with each video, so that a late answer for an older one is dropped.
  int _turn = 0;

  /// Files that are cut off for this network; HLS isn't.
  bool _useHls = false;
  int _recoveries = 0;
  Duration _startAt = Duration.zero;

  /// What plays now, null when the player is closed.
  Video? get video => _video;
  Playable? get playable => _playable;
  WatchInfo? get info => _info;
  VideoPlayerController? get controller => _controller;
  String? get error => _error == null ? null : _said(_error!);
  String? get infoError => _infoError == null ? null : _said(_infoError!);
  bool get loading => _loading;
  bool get ended => _ended;

  /// What the viewer asked for; the picture may still be on its way.
  bool get playing => _wanted;
  Duration get position => _controller?.value.position ?? _startAt;
  Duration get length => _controller?.value.duration ?? _video?.length ?? Duration.zero;
  double get aspect {
    final v = _controller?.value;
    return v != null && v.isInitialized && v.size.height > 0 ? v.size.aspectRatio : _playable?.aspect ?? 16 / 9;
  }

  static String _said(Object e) => e is TubeException ? e.message : 'This video can\'t be played right now';

  // What plays before and after.

  /// The playlist it's from, empty for a video on its own.
  List<Video> list = const [];
  String queueName = '';
  int queueIndex = -1;
  final _before = <Video>[];
  final _played = <String>{};

  Video? get next {
    if (queueIndex >= 0 && queueIndex + 1 < list.length) return list[queueIndex + 1];
    final own = _video?.id;
    final some = (_info?.related.items ?? const <Item>[]).whereType<Video>().where(
      (v) => !v.short && !v.upcoming && !v.live && v.id != own && !library.hidden(v),
    );
    final fresh = some.where((v) => !_played.contains(v.id));
    return fresh.where((v) => library.partOf(v.id) < 0.9).firstOrNull ?? fresh.firstOrNull ?? some.firstOrNull;
  }

  bool get hasPrevious => queueIndex > 0 || _before.isNotEmpty;

  /// Seconds until the next one starts, null when it doesn't.
  final countdown = ValueNotifier<int?>(null);
  Timer? _counting;

  // How it plays.
  double speed = 1;
  bool loop = false;
  bool locked = false;

  /// Lines asked for, 0 for as the connection allows.
  int lines = 0;
  CaptionTrack? captionTrack;
  List<Cue> cues = const [];
  DateTime? sleepAt;
  bool sleepAtEnd = false;
  Timer? _sleep, _saving;

  /// Plays [v], as part of [list] when it's from a playlist.
  Future<void> open(Video v, {List<Video>? list, String name = '', String? mix, Duration? from}) async {
    if (_video?.id == v.id && list == null && _error == null) {
      if (from != null) unawaited(seek(from));
      return;
    }
    final old = _video;
    if (old != null && old.id != v.id) {
      _before.add(old);
      if (_before.length > 50) _before.removeAt(0);
    }
    this.list = list ?? const [];
    queueName = name;
    queueIndex = this.list.indexWhere((x) => x.id == v.id);
    await _start(v, from: from, mix: mix);
  }

  Future<void> _start(Video v, {Duration? from, String? mix}) async {
    final turn = ++_turn;
    _save();
    _stopCounting();
    _video = v;
    _played.add(v.id);
    _playable = null;
    _info = null;
    _error = _infoError = null;
    _ended = false;
    _wanted = true;
    _loading = true;
    _recoveries = 0;
    captionTrack = null;
    cues = const [];
    _startAt = from ?? library.seen(v.id)?.resume ?? Duration.zero;
    _drop();
    _tellPhone();
    notifyListeners();
    unawaited(loadInfo(mix: mix));
    await _load(turn);
  }

  /// The page under the video: its description, related videos and so on.
  Future<void> loadInfo({String? mix}) async {
    final turn = _turn;
    _infoError = null;
    try {
      final i = await tube.watch(_video!.id, playlist: mix);
      if (turn != _turn) return;
      _info = i.withRelated(Taste(library).rank(i.related.items));
      if (mix != null && i.queue.length > 1) {
        list = i.queue;
        queueIndex = list.indexWhere((x) => x.id == _video!.id);
      }
      _video = _merge(_video!, i.video);
      _tellPhone();
    } catch (e) {
      if (turn != _turn) return;
      _infoError = e;
      debugPrint('watch page: $e');
    }
    notifyListeners();
  }

  /// What's known of a video from a list, with what its own page says.
  static Video _merge(Video a, Video b) => a.copyWith(
    title: b.title.isEmpty ? null : b.title,
    channel: b.channel.isEmpty ? null : b.channel,
    channelId: b.channelId,
    avatar: b.avatar,
    verified: b.verified || a.verified,
    artist: b.artist || a.artist,
    views: b.views.isEmpty ? null : b.views,
    when: b.when.isEmpty ? null : b.when,
    length: b.length,
  );

  Future<void> _load(int turn) async {
    try {
      var p = _playable;
      if (p == null || DateTime.now().isAfter(p.expires)) {
        p = await tube.play(_video!.id);
        if (turn != _turn) return;
        _playable = p;
        _video = _merge(_video!.copyWith(live: p.live, length: p.video.length), p.video);
        if (settings.captions && captionTrack == null) unawaited(_firstCaptions(p));
      }
      final hls = p.dash == null || (_useHls && p.hls != null);
      final c = _make(p, hls: hls);
      _controller = c;
      notifyListeners();
      await c.initialize();
      if (turn != _turn || _controller != c) {
        unawaited(c.dispose());
        return;
      }
      if (_startAt > Duration.zero && !p.live) await c.seekTo(_startAt);
      if (speed != 1) await c.setPlaybackSpeed(speed);
      if (lines == 0) lines = settings.wifiQuality;
      if (lines > 0) await _pick(lines);
      if (turn != _turn || _controller != c) return;
      _loading = false;
      _error = null;
      c.addListener(_changed);
      if (_wanted) await c.play();
      _saving ??= Timer.periodic(const Duration(seconds: 5), (_) => _save());
      _tellPhone();
      notifyListeners();
    } catch (e) {
      if (turn != _turn) return;
      debugPrint('play: $e');
      if (e is TubeException) {
        _fail(e);
      } else {
        await _recover(e);
      }
    }
  }

  /// The player gave up. The address may be too old, or the files cut off: YouTube's HLS
  /// list is tried, then new addresses, and then the viewer is told.
  Future<void> _recover(Object e) async {
    final turn = _turn;
    final at = _controller?.value.position ?? Duration.zero;
    if (at > Duration.zero) _startAt = at;
    final n = _recoveries++;
    _drop();
    if (n >= 3) return _fail(e);
    _loading = true;
    notifyListeners();
    if (n == 0 && _playable?.hls != null && !_useHls && DateTime.now().isBefore(_playable!.expires)) {
      _useHls = true;
    } else {
      _playable = null;
      if (n > 1) _useHls = !_useHls;
    }
    await Future<void>.delayed(Duration(milliseconds: 300 * n));
    if (turn == _turn) await _load(turn);
  }

  void _fail(Object e) {
    _drop();
    _error = e;
    _loading = false;
    _tellPhone();
    notifyListeners();
  }

  /// Tried again after an error.
  Future<void> retry() async {
    if (_video == null) return;
    final turn = ++_turn;
    _error = null;
    _recoveries = 0;
    _loading = true;
    _wanted = true;
    _playable = null;
    notifyListeners();
    if (_info == null) unawaited(loadInfo());
    await _load(turn);
  }

  void _drop() {
    final c = _controller;
    _controller = null;
    if (c == null) return;
    c.removeListener(_changed);
    unawaited(c.dispose().catchError((Object e) => debugPrint('dispose: $e')));
  }

  bool _wasPlaying = false, _wasBuffering = false;
  void _changed() {
    final v = _controller?.value;
    if (v == null) return;
    if (v.hasError) {
      unawaited(_recover(v.errorDescription ?? 'error'));
      return;
    }
    if (v.position > const Duration(seconds: 1) && v.isPlaying) _recoveries = 0;
    if (v.isCompleted && !_ended && !_loading) {
      _ended = true;
      _save();
      unawaited(_finished());
    }
    if (v.isPlaying != _wasPlaying || v.isBuffering != _wasBuffering) {
      _wasPlaying = v.isPlaying;
      _wasBuffering = v.isBuffering;
      // Paused from elsewhere, such as a call that took the sound for good.
      if (!v.isPlaying && !v.isBuffering && _wanted && !_ended && !_calling) {
        Timer(const Duration(milliseconds: 600), () {
          final now = _controller?.value;
          if (now != null && !now.isPlaying && !now.isBuffering && _wanted && !_ended && !_loading) {
            _wanted = false;
            _tellPhone();
            notifyListeners();
          }
        });
      }
      _tellPhone();
      notifyListeners();
    }
  }

  bool _calling = false;

  Future<void> _finished() async {
    if (loop) {
      await seek(Duration.zero);
      return play();
    }
    if (sleepAtEnd) {
      sleepAtEnd = false;
      return _rest();
    }
    final inQueue = queueIndex >= 0 && queueIndex + 1 < list.length;
    if (next == null || !(inQueue || settings.autoplay)) return _rest();
    if (inQueue || _away) return skipToNext();
    countdown.value = 5;
    notifyListeners();
    _counting = Timer.periodic(const Duration(seconds: 1), (_) {
      final n = (countdown.value ?? 0) - 1;
      if (n <= 0) {
        unawaited(skipToNext());
      } else {
        countdown.value = n;
      }
    });
  }

  void _rest() {
    _wanted = false;
    _tellPhone();
    notifyListeners();
  }

  void _stopCounting() {
    _counting?.cancel();
    _counting = null;
    countdown.value = null;
  }

  void cancelNext() {
    _stopCounting();
    _rest();
  }

  // Asked for by the viewer, the notification or a headset.

  void toggle() => _wanted && !_ended ? pause() : play();

  @override
  Future<void> play() async {
    if (_video == null) return;
    if (_error != null) return retry();
    _stopCounting();
    _wanted = true;
    if (_ended) {
      _ended = false;
      await _controller?.seekTo(Duration.zero);
    }
    if (_playable != null && !_loading && DateTime.now().isAfter(_playable!.expires)) {
      // Paused for hours: the addresses are no good anymore.
      _startAt = position;
      _drop();
      _loading = true;
      notifyListeners();
      return _load(_turn);
    }
    _calling = true;
    if (!_loading) await _controller?.play();
    _calling = false;
    _tellPhone();
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _wanted = false;
    _save();
    await _controller?.pause();
    _tellPhone();
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      _startAt = position;
      return;
    }
    _stopCounting();
    final max = c.value.duration;
    final to = position < Duration.zero ? Duration.zero : (position > max ? max : position);
    if (_ended && to < max) {
      _ended = false;
      _wanted = true;
      await c.seekTo(to);
      await c.play();
    } else {
      await c.seekTo(to);
    }
    _tellPhone();
    notifyListeners();
  }

  @override
  Future<void> fastForward() => seek(position + Duration(seconds: settings.skip));
  @override
  Future<void> rewind() => seek(position - Duration(seconds: settings.skip));

  @override
  Future<void> skipToNext() async {
    final n = next;
    if (n == null) return;
    if (queueIndex >= 0 && queueIndex + 1 < list.length) return playAt(queueIndex + 1);
    await open(n);
  }

  Future<void> playAt(int i) async {
    queueIndex = i;
    await _start(list[i]);
  }

  @override
  Future<void> skipToPrevious() async {
    if (position > const Duration(seconds: 5) || !hasPrevious) return seek(Duration.zero);
    if (queueIndex > 0) return playAt(queueIndex - 1);
    final v = _before.removeLast();
    list = const [];
    queueIndex = -1;
    await _start(v);
  }

  @override
  Future<void> stop() async {
    await close();
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() => stop();

  Future<void> close() async {
    _turn++;
    _save();
    _stopCounting();
    _drop();
    _saving?.cancel();
    _saving = null;
    _video = null;
    _playable = null;
    _info = null;
    _error = null;
    _wanted = _loading = _ended = false;
    list = const [];
    queueIndex = -1;
    _before.clear();
    locked = false;
    _tellPhone();
    notifyListeners();
  }

  /// Plays [v] right after this one.
  void playNext(Video v) {
    if (queueIndex < 0) {
      list = [?_video, v];
      queueIndex = 0;
      queueName = 'Queue';
    } else {
      list = [...list]..insert(queueIndex + 1, v);
    }
    notifyListeners();
  }

  @override
  Future<void> setSpeed(double speed) async {
    this.speed = speed;
    await _controller?.setPlaybackSpeed(speed);
    _tellPhone();
    notifyListeners();
  }

  /// For as long as a finger is held down.
  Future<void> hurry(bool on) async => _controller?.setPlaybackSpeed(on ? 2 : speed);

  void setLoop(bool v) {
    loop = v;
    notifyListeners();
  }

  void setLocked(bool v) {
    locked = v;
    notifyListeners();
  }

  Future<List<Quality>> tracks() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const [];
    return qualities(await c.getVideoTracks());
  }

  Future<void> setLines(int v) async {
    lines = v;
    notifyListeners();
    await _pick(v);
  }

  Future<void> _pick(int wanted) async {
    final c = _controller;
    if (c == null) return;
    try {
      if (wanted == 0) return await c.selectVideoTrack(null);
      final all = await tracks();
      final q = all.where((q) => q.lines <= wanted).firstOrNull ?? all.lastOrNull;
      if (q != null) await c.selectVideoTrack(q.track);
    } catch (e) {
      debugPrint('quality: $e');
    }
  }

  Future<void> _firstCaptions(Playable p) async {
    final all = p.captions;
    if (all.isEmpty) return;
    await setCaptions(
      all.where((c) => c.language.startsWith('en') && !c.auto).firstOrNull ??
          all.where((c) => c.language.startsWith('en')).firstOrNull ??
          all.first,
      remember: false,
    ).catchError((Object e) => debugPrint('captions: $e'));
  }

  Future<void> setCaptions(CaptionTrack? t, {bool remember = true}) async {
    if (remember) settings.captions = t != null;
    captionTrack = t;
    cues = const [];
    notifyListeners();
    if (t == null) return;
    final turn = _turn;
    try {
      final c = await tube.captions(t);
      if (turn != _turn || captionTrack != t) return;
      cues = c;
    } catch (e) {
      if (turn == _turn) captionTrack = null;
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  /// On or off, in the language that's there.
  Future<void> toggleCaptions() async {
    if (captionTrack != null) return setCaptions(null);
    final p = _playable;
    if (p == null) return;
    if (p.captions.isEmpty) throw const TubeException('This video has no captions');
    settings.captions = true;
    await _firstCaptions(p);
  }

  void setSleep(Duration? d, {bool atEnd = false}) {
    _sleep?.cancel();
    sleepAtEnd = atEnd;
    sleepAt = d == null ? null : DateTime.now().add(d);
    if (d != null) {
      _sleep = Timer(d, () {
        sleepAt = null;
        unawaited(pause());
      });
    }
    notifyListeners();
  }

  // The app, the phone.

  bool _away = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        if (_away) return;
        _away = true;
        _save();
        library.save();
        // With the small window open the app is only "inactive".
        if (!settings.background && !window.inPip.value) unawaited(pause());
      case AppLifecycleState.resumed:
        _away = false;
      default:
        break;
    }
  }

  void _save() {
    final v = _video, c = _controller;
    if (v == null || c == null || !c.value.isInitialized || settings.pauseHistory) return;
    library.watched(v, v.live ? Duration.zero : c.value.position);
  }

  bool? _awake;
  void _window() {
    window.pip(auto: settings.pip && _wanted && _controller != null, playing: _wanted, aspect: aspect);
    if (_awake != _wanted) {
      _awake = _wanted;
      unawaited(WakelockPlus.toggle(enable: _wanted).catchError((Object e) => debugPrint('wakelock: $e')));
    }
  }

  /// The notification, the lock screen and headsets.
  void _tellPhone() {
    _window();
    final v = _video;
    if (v == null) {
      playbackState.add(PlaybackState());
      return;
    }
    final item = MediaItem(
      id: v.id,
      title: v.title,
      artist: v.channel,
      duration: v.live ? null : (length > Duration.zero ? length : null),
      artUri: Uri.parse(v.smallThumb),
    );
    if (mediaItem.value != item || mediaItem.value?.duration != item.duration || mediaItem.value?.title != item.title) {
      mediaItem.add(item);
    }
    final c = _controller?.value;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _wanted ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
        processingState: _error != null
            ? AudioProcessingState.idle
            : _loading || (c?.isBuffering ?? false)
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: _wanted,
        updatePosition: position,
        bufferedPosition: c != null && c.buffered.isNotEmpty ? c.buffered.last.end : Duration.zero,
        speed: speed,
      ),
    );
  }
}
