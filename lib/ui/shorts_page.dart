import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../data/feed.dart';
import '../data/models.dart';
import '../player/player.dart' show makeController;
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'player_sheets.dart';
import 'search_page.dart';
import 'shell.dart';
import 'watch_page.dart' show Comments;

/// Shorts, one filling the screen at a time, the next one a swipe away.
class ShortsScreen extends StatefulWidget {
  const ShortsScreen({super.key, this.start = const []});

  /// The ones it was opened with; without any, it's the Shorts tab.
  final List<Video> start;
  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> with WidgetsBindingObserver {
  late final _app = context.app;
  late final _all = [...widget.start];
  final _pages = PageController();
  late var _feed = ShortsFeed(_app.tube, _app.library, first: widget.start.firstOrNull);
  bool _done = false, _loading = false, _front = true;
  Object? _error;
  int _now = 0;

  bool get _tab => widget.start.isEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_all.length < 3) unawaited(_more());
    _app.nav.again.addListener(_again);
    // The video in the small player gives way, as there's one sound.
    WidgetsBinding.instance.addPostFrameCallback((_) => _app.player.video == null ? null : _app.player.close());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _app.nav.again.removeListener(_again);
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _front = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive);

  void _again() {
    if (!_tab || _app.nav.tab != 1 || _loading) return;
    setState(() {
      _all.clear();
      _feed = ShortsFeed(_app.tube, _app.library);
      _done = false;
      _now = 0;
    });
    unawaited(_more());
  }

  Future<void> _more() async {
    if (_loading || _done) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final got = await _feed.more();
      _done = got.isEmpty;
      _all.addAll(got.where((v) => _all.every((x) => x.id != v.id)));
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final shown = TabShown.of(context) && (ModalRoute.of(context)?.isCurrent ?? true) && _front;
    return Theme(
      data: themeOf(Brightness.dark),
      child: AnnotatedRegion(
        value: overlay(Brightness.dark),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              if (_all.isEmpty)
                _error != null
                    ? Trouble('$_error', onRetry: _more)
                    : const Center(child: CircularProgressIndicator(color: Colors.white))
              else
                PageView.builder(
                  controller: _pages,
                  scrollDirection: Axis.vertical,
                  // The next one gets ready before it's swiped to.
                  allowImplicitScrolling: true,
                  itemCount: _all.length,
                  onPageChanged: (i) {
                    setState(() => _now = i);
                    if (i > _all.length - 4) unawaited(_more());
                  },
                  itemBuilder: (_, i) => _Short(
                    _all[i],
                    key: ValueKey(_all[i].id),
                    on: shown && i == _now,
                    onDislike: () =>
                        _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                  ),
                ),
              SafeArea(
                child: Row(
                  children: [
                    if (!_tab)
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Search',
                      onPressed: () => _app.nav.push(const SearchScreen()),
                      icon: const Icon(Icons.search, color: Colors.white, size: 27),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Short extends StatefulWidget {
  const _Short(this.v, {super.key, required this.on, required this.onDislike});
  final Video v;

  /// It's the one on the screen.
  final bool on;
  final VoidCallback onDislike;
  @override
  State<_Short> createState() => _ShortState();
}

class _ShortState extends State<_Short> {
  late final _app = context.app;
  late Video _v = widget.v;
  VideoPlayerController? _c;
  Playable? _playable;
  WatchInfo? _info;
  Object? _error;
  bool _paused = false, _hls = false, _fast = false, _retried = false;
  double _speed = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _app.tube.watch(_v.id).then((i) {
      if (!mounted) return;
      setState(() {
        _info = i;
        _v = _v.copyWith(
          title: i.video.title.isEmpty ? null : i.video.title,
          channel: i.video.channel.isEmpty ? null : i.video.channel,
          channelId: i.video.channelId,
          avatar: i.video.avatar,
          verified: i.video.verified,
          views: i.video.views.isEmpty ? null : i.video.views,
          when: i.video.when.isEmpty ? null : i.video.when,
        );
      });
    }, onError: (Object e) => debugPrint('short: $e'));
  }

  @override
  void didUpdateWidget(_Short old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) {
      if (widget.on) _paused = false;
      if (!widget.on) {
        _left();
        unawaited(_c?.seekTo(Duration.zero));
      }
      _run();
    }
  }

  @override
  void dispose() {
    if (widget.on) _left();
    _c?.removeListener(_changed);
    unawaited(_c?.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = _playable ??= await _app.tube.play(_v.id);
      if (!mounted) return;
      if (_v.title.isEmpty) {
        setState(() => _v = _v.copyWith(title: p.video.title, channel: p.video.channel, channelId: p.video.channelId));
      }
      _v = _v.copyWith(length: p.video.length);
      final c = makeController(p, hls: _hls);
      _c = c;
      await c.initialize();
      if (!mounted || _c != c) return;
      await c.setLooping(true);
      c.addListener(_changed);
      setState(() {});
      _run();
    } catch (e) {
      if (!mounted) return;
      _again(e);
    }
  }

  /// Once more with YouTube's own list, before saying that it doesn't play.
  void _again(Object e) {
    final c = _c;
    _c = null;
    c?.removeListener(_changed);
    unawaited(c?.dispose());
    if (!_retried && _playable?.hls != null) {
      _retried = _hls = true;
      unawaited(_load());
    } else {
      setState(() => _error = e);
    }
  }

  void _changed() {
    final v = _c?.value;
    if (v == null) return;
    if (v.hasError) return _again(v.errorDescription ?? 'error');
    if (widget.on && v.position > _far) _far = v.position;
  }

  /// The furthest it got, which says whether it was liked or swiped away.
  Duration _far = Duration.zero;
  bool _begun = false;

  void _left() {
    if (_begun && !_app.settings.pauseHistory) _app.library.reached(_v.id, _far, _v.length);
  }

  void _run() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (widget.on && !_paused) {
      unawaited(c.play());
      if (!_begun && !_app.settings.pauseHistory) {
        _begun = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _app.library.watched(_v, _far));
      }
    } else {
      unawaited(c.pause());
    }
  }

  void _hurry(bool on) {
    setState(() => _fast = on);
    unawaited(_c?.setPlaybackSpeed(on ? 2 : _speed));
  }

  void _comments() {
    final token = _info?.commentsToken;
    if (token == null) return context.say('Comments are turned off');
    final first = _app.tube.comments(token);
    final l = Look.of(context);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: l.page,
      builder: (_) => Theme(
        data: themeOf(Brightness.dark),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.68,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    Text(
                      'Comments',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
                    ),
                    const SizedBox(width: 8),
                    Text(_info?.commentCount ?? '', style: TextStyle(color: l.soft)),
                  ],
                ),
              ),
              Expanded(child: Comments(first, _app.player)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final aspect = ready ? c.value.aspectRatio : _playable?.aspect ?? 9 / 16;
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() => _paused = !_paused);
            _run();
          },
          onDoubleTap: () {
            HapticFeedback.lightImpact();
            _app.library.like(_v, true);
          },
          onLongPressStart: (_) => _hurry(true),
          onLongPressEnd: (_) => _hurry(false),
          child: _error != null
              ? Trouble(
                  '$_error',
                  onRetry: () {
                    _playable = null;
                    _retried = _hls = false;
                    _load();
                  },
                )
              : LayoutBuilder(
                  builder: (_, box) {
                    // Tall ones fill the screen, wide ones keep their shape.
                    final fill = aspect < 0.7;
                    return ClipRect(
                      child: FittedBox(
                        fit: fill ? BoxFit.cover : BoxFit.contain,
                        child: SizedBox(
                          width: 1000 * aspect,
                          height: 1000,
                          child: ready
                              ? VideoPlayer(c)
                              : Pic(_v.bigThumb, or: 'https://i.ytimg.com/vi/${_v.id}/hq720.jpg'),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(0, 0.3),
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xA6000000)],
              ),
            ),
          ),
        ),
        if (!ready && _error == null)
          const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
        if (_paused && ready)
          const IgnorePointer(
            child: Center(
              child: CircleAvatar(
                radius: 32,
                backgroundColor: Color(0x80000000),
                child: Icon(Icons.play_arrow, color: Colors.white, size: 40),
              ),
            ),
          ),
        if (_fast)
          const Align(
            alignment: Alignment(0, -0.8),
            child: Text(
              '2x',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        Positioned(right: 4, bottom: 18, child: _side()),
        Positioned(left: 14, right: 78, bottom: 18, child: _words()),
        if (ready)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              c,
              allowScrubbing: true,
              padding: const EdgeInsets.only(top: 12),
              colors: const VideoProgressColors(
                playedColor: red,
                bufferedColor: Color(0x33FFFFFF),
                backgroundColor: Color(0x33FFFFFF),
              ),
            ),
          ),
      ],
    );
  }

  Widget _side() => ListenableBuilder(
    listenable: _app.library,
    builder: (context, _) {
      final lib = _app.library;
      final liked = lib.liked(_v.id), not = lib.dislikes.contains(_v.id);
      Widget one(IconData i, String name, VoidCallback onTap) => InkResponse(
        onTap: onTap,
        radius: 34,
        child: SizedBox(
          width: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(
              children: [
                Icon(
                  i,
                  color: Colors.white,
                  size: 30,
                  shadows: const [Shadow(blurRadius: 6, color: Colors.black45)],
                ),
                const SizedBox(height: 4),
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    shadows: [Shadow(blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return Column(
        children: [
          one(
            liked ? Icons.thumb_up : Icons.thumb_up_outlined,
            (_info?.likes ?? '').isEmpty ? 'Like' : _info!.likes,
            () => lib.like(_v, !liked),
          ),
          one(not ? Icons.thumb_down : Icons.thumb_down_outlined, 'Dislike', () {
            lib.dislike(_v, !not);
            if (!not) widget.onDislike();
          }),
          one(
            Icons.comment_outlined,
            (_info?.commentCount ?? '').isEmpty ? 'Comments' : _info!.commentCount,
            _comments,
          ),
          one(Icons.share_outlined, 'Share', () => share(_v.link)),
          one(
            Icons.more_vert,
            'More',
            () => videoMenu(
              context,
              _v,
              extra: (_) => [
                SheetRow(Icons.slow_motion_video, 'Playback speed', value: speedName(_speed), () {
                  showSheet<void>(
                    context,
                    title: 'Playback speed',
                    (_) => [
                      for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                        SheetRow(null, speedName(s), checked: s == _speed, () {
                          _speed = s;
                          unawaited(_c?.setPlaybackSpeed(s));
                        }),
                    ],
                  );
                }),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _words() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Avatar(_v.avatar, size: 34, name: _v.channel, onTap: () => openChannel(context, _v.channelId)),
          const SizedBox(width: 10),
          Flexible(
            child: GestureDetector(
              onTap: () => openChannel(context, _v.channelId),
              child: Text(
                _v.channel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (_v.channelId != null)
            ListenableBuilder(
              listenable: _app.library,
              builder: (_, _) {
                final on = _app.library.subscribed(_v.channelId);
                return GestureDetector(
                  onTap: () => _app.library.subscribe(
                    Channel(
                      id: _v.channelId!,
                      name: _v.channel,
                      avatar: _v.avatar,
                      subscribers: _info?.subscribers ?? '',
                      verified: _v.verified,
                    ),
                    !on,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: on ? const Color(0x4DFFFFFF) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      on ? 'Subscribed' : 'Subscribe',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: on ? Colors.white : Colors.black,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        _v.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35),
      ),
    ],
  );
}
