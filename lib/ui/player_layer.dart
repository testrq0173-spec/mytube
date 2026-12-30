import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../data/parse.dart' show cueAt;
import '../player/player.dart';
import 'app.dart';
import 'common.dart';
import 'controls.dart';
import 'look.dart';
import 'shell.dart';
import 'watch_page.dart';

/// The video, wherever it is: small in a corner, over the page about it, or filling the
/// screen; and the way between those.
class PlayerLayer extends StatefulWidget {
  const PlayerLayer({super.key, required this.open});

  /// Told how far the watch page is open.
  final ValueNotifier<double> open;
  @override
  State<PlayerLayer> createState() => _PlayerLayerState();
}

class _PlayerLayerState extends State<PlayerLayer> with SingleTickerProviderStateMixin {
  late final _app = context.app;
  Player get _player => _app.player;
  Nav get _nav => _app.nav;
  late final _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  /// Where the small player is, from the corner it belongs to.
  Offset _moved = Offset.zero;
  bool _left = false, _top = false, _held = false;

  /// How much a tall video has been made smaller by scrolling under it.
  double _shrunk = 0;
  String? _id;
  double _zoom = 1, _zoomFrom = 1;
  double _pulled = 0;

  @override
  void initState() {
    super.initState();
    _t.addListener(() => widget.open.value = _t.value);
    _nav.addListener(_go);
    _player.addListener(_changed);
    _app.settings.addListener(_changed);
    _app.window.onUpright = () {
      if (!mounted) return;
      if (_nav.full && _player.aspect >= 1) _nav.setFull(false);
      _turnFree();
    };
    if (_nav.expanded) _t.value = 1;
    _sides(const [DeviceOrientation.portraitUp]);
  }

  @override
  void dispose() {
    _nav.removeListener(_go);
    _player.removeListener(_changed);
    _app.settings.removeListener(_changed);
    _t.dispose();
    super.dispose();
  }

  void _changed() {
    if (_player.video?.id != _id) {
      _id = _player.video?.id;
      _shrunk = 0;
      _zoom = 1;
      if (_id == null) {
        _nav
          ..setFull(false)
          ..expand(false);
        _moved = Offset.zero;
        _left = _top = false;
      }
    }
    setState(() {});
  }

  bool _wasFull = false, _wasOpen = false;
  void _go() {
    if (_nav.expanded != _wasOpen) {
      _wasOpen = _nav.expanded;
      _animate(_nav.expanded ? 1 : 0);
      _wasOpen ? _turnFree() : _sides(const [DeviceOrientation.portraitUp]);
    }
    if (_nav.full != _wasFull) {
      _wasFull = _nav.full;
      _zoom = 1;
      if (_wasFull) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        if (_player.aspect >= 1 && !_wide) {
          _sides(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
        }
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        _sides(const [DeviceOrientation.portraitUp]);
      }
    }
    setState(() {});
  }

  void _animate(double to) => unawaited(_t.animateTo(to, curve: Curves.easeOutCubic));

  static void _sides(List<DeviceOrientation> to) => unawaited(SystemChrome.setPreferredOrientations(to));

  /// The phone may be turned, if its own setting lets it.
  void _turnFree() {
    if (_nav.expanded && !_nav.full && _player.aspect >= 1) _sides(const []);
  }

  bool get _wide => mounted && MediaQuery.orientationOf(context) == Orientation.landscape;
  bool _turned = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turned on its side, the watch page is the video alone.
    final now = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (now == _turned) return;
    _turned = now;
    if (_nav.expanded && now && !_nav.full && _player.video != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _nav.setFull(true));
    }
  }

  // Pulling the video down to make it small, or up to fill the screen.
  void _pull(DragUpdateDetails d, double height) {
    if (_player.locked) return;
    if (_nav.full) {
      _pulled += d.delta.dy;
      return;
    }
    if (_t.value == 1 && (d.delta.dy < 0 || _pulled < 0)) {
      _pulled += d.delta.dy;
      if (_pulled > 0) _pulled = 0;
      return;
    }
    _t.value -= d.delta.dy / (height * 0.7);
  }

  void _letGo(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final pulled = _pulled;
    _pulled = 0;
    if (_player.locked) return;
    if (_nav.full) {
      if (pulled > 60 || v > 500) _nav.setFull(false);
      return;
    }
    if (_t.value == 1) {
      if (pulled < -40 || v < -500) _nav.setFull(true);
      return;
    }
    final open = v.abs() > 400 ? v < 0 : _t.value > 0.6;
    open == _nav.expanded ? _animate(open ? 1 : 0) : _nav.expand(open);
  }

  bool _scrolled(ScrollNotification n, double most) {
    if (most <= 0 || n.metrics.axis != Axis.vertical || n is! ScrollUpdateNotification) return false;
    final by = n.scrollDelta ?? 0;
    if (by < 0 && n.metrics.pixels > 4) return false;
    final to = (_shrunk + by).clamp(0.0, most);
    if (to != _shrunk) setState(() => _shrunk = to);
    return false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_app.window.inPip, _t]),
    builder: (context, _) => LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints box) {
    final video = _player.video;
    if (video == null) return const SizedBox.shrink();
    final size = box.biggest;
    if (_app.window.inPip.value) {
      return ColoredBox(
        color: Colors.black,
        child: SizedBox.expand(child: _picture(context, 1)),
      );
    }
    final l = Look.of(context);
    final safe = MediaQuery.paddingOf(context);
    final full = _nav.full;
    final t = _t.value;
    final bar = _app.settings.miniBar;
    final moved = _moved;

    // As large as on the page.
    final wideHeight = size.width * 9 / 16;
    final tall = max(wideHeight, min(size.width / _player.aspect, size.height * 0.62));
    final height = _player.aspect >= 1.7 ? wideHeight : tall - _shrunk.clamp(0, tall - wideHeight);
    final page = full ? Offset.zero & size : Rect.fromLTWH(0, safe.top, size.width, height);

    // As small as it gets.
    final floor = size.height - Shell.bar - safe.bottom;
    final Rect small;
    if (bar) {
      small = Rect.fromLTWH(0, floor - 58, 58 * 16 / 9, 56);
    } else {
      final shape = _player.aspect.clamp(0.5625, 2.0);
      final w = shape >= 1 ? min(size.width * 0.56, 250.0) : min(size.width * 0.32, 140.0);
      final h = w / shape;
      small = Rect.fromLTWH(
        (_left ? 12 : size.width - w - 12) + _moved.dx,
        (_top ? safe.top + 56 : floor - h - 12) + _moved.dy,
        w,
        h,
      );
    }
    final rect = Rect.lerp(small, page, t)!;
    final round = bar || full ? 0.0 : 12 * (1 - t);

    return Stack(
      children: [
        // Behind the clock and the battery the page is black, as the video is.
        if (t > 0 && !full)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: t < 1,
              child: Opacity(
                opacity: ((t - 0.2) / 0.8).clamp(0, 1),
                child: Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: safe.top + 1,
                      child: const ColoredBox(color: Colors.black),
                    ),
                    Positioned(
                      top: rect.bottom,
                      left: 0,
                      right: 0,
                      height: max(0, size.height - page.bottom),
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (n) => _scrolled(n, _player.aspect >= 1.7 ? 0 : tall - wideHeight),
                        child: Material(
                          color: l.page,
                          child: WatchPage(key: ValueKey(video.id)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (t == 1 || full)
          Positioned.fill(
            child: AnnotatedRegion(
              value: overlay(Theme.of(context).brightness).copyWith(statusBarIconBrightness: Brightness.light),
              child: const IgnorePointer(child: SizedBox.expand()),
            ),
          ),
        if (bar && t < 1)
          Positioned(
            left: 0,
            right: 0,
            top: floor - 58,
            height: 58,
            child: IgnorePointer(
              ignoring: t > 0,
              child: Opacity(opacity: (1 - t * 3).clamp(0, 1), child: _MiniBar(_player, () => _nav.expand(true))),
            ),
          ),
        AnimatedPositioned.fromRect(
          rect: rect,
          duration: _held || t > 0 ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: t == 0 ? () => _nav.expand(true) : null,
            onVerticalDragUpdate: t == 0 && !bar ? null : (d) => _pull(d, size.height),
            onVerticalDragEnd: t == 0 && !bar ? null : _letGo,
            onPanStart: t == 0 && !bar ? (_) => setState(() => _held = true) : null,
            onPanUpdate: t == 0 && !bar ? (d) => setState(() => _moved += d.delta) : null,
            onPanEnd: t == 0 && !bar ? (d) => _drop(d, rect.center - moved, size, floor) : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(round),
                boxShadow: t == 0 && !bar
                    ? const [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(0, 4))]
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(round),
                child: ColoredBox(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _picture(context, t),
                      if (t == 1)
                        Controls(
                          player: _player,
                          full: full,
                          onZoomStart: () => _zoomFrom = _zoom,
                          onZoom: (s) => setState(() => _zoom = (_zoomFrom * s).clamp(1.0, 4.0)),
                          onZoomEnd: () => setState(() => _zoom = _zoom < 1.12 ? 1 : max(_zoom, _fill(size))),
                        )
                      else if (t == 0 && !bar)
                        _MiniControls(_player),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (t == 1 && !full)
          Positioned(left: 0, right: 0, top: rect.bottom - 16, height: 28, child: SeekBar(_player, edge: true)),
      ],
    );
  }

  /// How much larger the video must be to leave no black at the sides.
  double _fill(Size screen) {
    final a = _player.aspect, s = screen.width / screen.height;
    return max(a / s, s / a);
  }

  /// [home] is the middle of the small player where it belongs, before it was moved.
  void _drop(DragEndDetails d, Offset home, Size size, double floor) {
    final v = d.velocity.pixelsPerSecond;
    final to = home + _moved + v * 0.12;
    setState(() {
      _held = false;
      if (to.dy > floor + 10 || to.dx < -20 || to.dx > size.width + 20) {
        unawaited(_player.close());
        return;
      }
      _left = to.dx < size.width / 2;
      _top = to.dy < size.height * 0.4;
      _moved = Offset.zero;
    });
  }

  Widget _picture(BuildContext context, double t) {
    final c = _player.controller;
    final ready = c != null && c.value.isInitialized;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!ready && _player.error == null)
          Opacity(opacity: 0.6, child: Pic(_player.video!.bigThumb, or: _player.video!.smallThumb)),
        if (ready)
          Center(
            child: Transform.scale(
              scale: _nav.full ? _zoom : 1,
              child: AspectRatio(aspectRatio: _player.aspect, child: VideoPlayer(c)),
            ),
          ),
        if (ready && t == 1 && _player.cues.isNotEmpty) _Captions(_player),
        if (_player.sleepAt != null || _player.sleepAtEnd) const SizedBox.shrink(),
      ],
    );
  }
}

class _Captions extends StatelessWidget {
  const _Captions(this.player);
  final Player player;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: player.controller!,
    builder: (_, v, _) {
      final said = cueAt(player.cues, v.position);
      if (said.isEmpty) return const SizedBox.shrink();
      return LayoutBuilder(
        builder: (_, box) => Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, box.maxHeight * 0.09),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: const Color(0xBF080808),
              child: Text(
                said,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: (box.maxWidth * 0.032).clamp(9, 22), height: 1.3),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// How far a video is, as a thin red line.
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.player, {super.key, this.height = 2.5});
  final Player player;
  final double height;
  @override
  Widget build(BuildContext context) {
    final c = player.controller;
    if (c == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: c,
      builder: (_, v, _) => SizedBox(
        width: double.infinity,
        height: height,
        child: ColoredBox(
          color: const Color(0x66FFFFFF),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: v.duration <= Duration.zero
                ? 0
                : (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(0, 1).toDouble(),
            child: const ColoredBox(color: red),
          ),
        ),
      ),
    );
  }
}

class _MiniControls extends StatelessWidget {
  const _MiniControls(this.player);
  final Player player;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x73000000), Color(0x00000000), Color(0x59000000)],
              ),
            ),
          ),
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        child: IconButton(
          tooltip: 'Close',
          onPressed: player.close,
          icon: const Icon(Icons.close, color: Colors.white, size: 22),
        ),
      ),
      Center(
        child: IconButton(
          tooltip: player.playing ? 'Pause' : 'Play',
          onPressed: player.toggle,
          icon: Icon(
            player.error != null || player.ended ? Icons.replay : (player.playing ? Icons.pause : Icons.play_arrow),
            color: Colors.white,
            size: 36,
            shadows: const [Shadow(blurRadius: 8)],
          ),
        ),
      ),
      Positioned(left: 0, right: 0, bottom: 0, child: ProgressLine(player)),
    ],
  );
}

class _MiniBar extends StatelessWidget {
  const _MiniBar(this.player, this.onTap);
  final Player player;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final v = player.video!;
    return Material(
      color: l.card,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  const SizedBox(width: 58 * 16 / 9 + 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: l.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          v.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: l.soft),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: player.playing ? 'Pause' : 'Play',
                    onPressed: player.toggle,
                    icon: Icon(player.playing ? Icons.pause : Icons.play_arrow, color: l.text, size: 28),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: player.close,
                    icon: Icon(Icons.close, color: l.text, size: 24),
                  ),
                ],
              ),
            ),
            ProgressLine(player, height: 2),
          ],
        ),
      ),
    );
  }
}
