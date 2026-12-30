import 'dart:async';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../player/player.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'player_sheets.dart';

/// Whether the buttons over the video are shown; the line under it goes by it too.
final controlsShown = ValueNotifier(false);

/// The buttons over the video, and what fingers do on it.
class Controls extends StatefulWidget {
  const Controls({
    super.key,
    required this.player,
    required this.full,
    required this.onZoomStart,
    required this.onZoom,
    required this.onZoomEnd,
  });
  final Player player;
  final bool full;
  final VoidCallback onZoomStart, onZoomEnd;
  final ValueChanged<double> onZoom;

  @override
  State<Controls> createState() => _ControlsState();
}

class _ControlsState extends State<Controls> {
  Player get _p => widget.player;
  Timer? _hide, _still;
  bool _fast = false, _unlock = false;

  /// A double tap's side, -1 or 1, and the seconds it adds up to.
  int _side = 0, _skipped = 0;
  DateTime _lastTap = DateTime(0);
  Timer? _single;
  double _width = 1;

  @override
  void initState() {
    super.initState();
    _p.addListener(_changed);
  }

  @override
  void dispose() {
    _p.removeListener(_changed);
    _hide?.cancel();
    _still?.cancel();
    _single?.cancel();
    if (_fast) unawaited(_p.hurry(false));
    WidgetsBinding.instance.addPostFrameCallback((_) => controlsShown.value = false);
    super.dispose();
  }

  void _changed() {
    if (controlsShown.value) _later();
  }

  void _show(bool on) {
    controlsShown.value = on;
    _hide?.cancel();
    if (on) _later();
  }

  void _later() {
    _hide?.cancel();
    if (!_p.playing || _p.ended) return;
    _hide = Timer(const Duration(seconds: 3), () => controlsShown.value = false);
  }

  void _tapped(TapUpDetails d) {
    if (_p.locked) {
      setState(() => _unlock = !_unlock);
      return;
    }
    final now = DateTime.now();
    final x = d.localPosition.dx / _width;
    final side = x < 0.38 ? -1 : (x > 0.62 ? 1 : 0);
    final quick = now.difference(_lastTap) < const Duration(milliseconds: 300);
    _lastTap = now;
    // Tapping on, after a double tap, goes further each time.
    if (side != 0 && (quick || (_side == side && _still != null))) {
      _single?.cancel();
      _skip(side);
      return;
    }
    _single?.cancel();
    _single = Timer(Duration(milliseconds: side == 0 ? 0 : 260), () => _show(!controlsShown.value));
  }

  void _skip(int side) {
    if (_p.playable?.live ?? false) return;
    final by = context.app.settings.skip;
    setState(() {
      if (_side != side) _skipped = 0;
      _side = side;
      _skipped += by;
    });
    controlsShown.value = false;
    unawaited(_p.seek(_p.position + Duration(seconds: side * by)));
    _still?.cancel();
    _still = Timer(const Duration(milliseconds: 750), () {
      _still = null;
      if (mounted) setState(() => _side = _skipped = 0);
    });
  }

  void _hurry(bool on) {
    if (_p.locked || !_p.playing || (_p.playable?.live ?? false)) return;
    if (on) HapticFeedback.selectionClick();
    setState(() => _fast = on);
    controlsShown.value = false;
    unawaited(_p.hurry(on));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _width = box.maxWidth;
      return RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          if (widget.full)
            _TwoFingers: GestureRecognizerFactoryWithHandlers<_TwoFingers>(_TwoFingers.new, (r) {
              r
                ..onStart = ((_) => widget.onZoomStart())
                ..onUpdate = ((d) {
                  if (d.pointerCount > 1) widget.onZoom(d.scale);
                })
                ..onEnd = (_) => widget.onZoomEnd();
            }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _tapped,
          onLongPressStart: (_) => _hurry(true),
          onLongPressEnd: (_) => _fast ? _hurry(false) : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_side != 0) _Skip(_side, _skipped),
              if (_fast)
                const Align(
                  alignment: Alignment(0, -0.82),
                  child: _Note(icon: Icons.fast_forward, text: '2x'),
                ),
              if (_p.locked)
                AnimatedOpacity(
                  opacity: _unlock ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: IgnorePointer(
                    ignoring: !_unlock,
                    child: Align(
                      alignment: const Alignment(0, 0.8),
                      child: Pill(
                        icon: Icons.lock_open,
                        onTap: () {
                          _unlock = false;
                          _p.setLocked(false);
                          _show(true);
                        },
                        child: const Text('Tap to unlock'),
                      ),
                    ),
                  ),
                )
              else if (_p.error != null)
                _Failed(_p)
              else ...[
                ValueListenableBuilder(
                  valueListenable: controlsShown,
                  builder: (_, on, child) => AnimatedOpacity(
                    opacity: on || _p.ended ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: IgnorePointer(ignoring: !(on || _p.ended), child: child),
                  ),
                  child: _Buttons(_p, widget.full, () => _show(true)),
                ),
                if (_p.loading || (_p.controller?.value.isBuffering ?? false))
                  const IgnorePointer(
                    child: Center(
                      child: SizedBox.square(
                        dimension: 46,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3.5),
                      ),
                    ),
                  ),
                ValueListenableBuilder(
                  valueListenable: _p.countdown,
                  builder: (_, n, _) => n == null || _p.next == null ? const SizedBox.shrink() : _UpNext(_p, n),
                ),
              ],
              if (_p.error != null && !widget.full)
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    tooltip: 'Minimize',
                    icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 30),
                    onPressed: () => context.app.nav.expand(false),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Takes part only with two fingers down, so that one finger can still pull the video.
class _TwoFingers extends ScaleGestureRecognizer {
  int _down = 0;
  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down++;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) _down = max(0, _down - 1);
    if (event is PointerMoveEvent && _down < 2) return;
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _down = 0;
    super.didStopTrackingLastPointer(pointer);
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
        ),
        const SizedBox(width: 6),
        Icon(icon, color: Colors.white, size: 18),
      ],
    ),
  );
}

/// The half circle that lights up on a double tap.
class _Skip extends StatelessWidget {
  const _Skip(this.side, this.seconds);
  final int side, seconds;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: 0.38,
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x40FFFFFF),
            borderRadius: BorderRadius.horizontal(
              left: side > 0 ? const Radius.elliptical(120, 200) : Radius.zero,
              right: side < 0 ? const Radius.elliptical(120, 200) : Radius.zero,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(side < 0 ? Icons.fast_rewind : Icons.fast_forward, color: Colors.white, size: 34),
              const SizedBox(height: 4),
              Text('$seconds seconds', style: const TextStyle(color: Colors.white, fontSize: 12)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed(this.p);
  final Player p;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 34),
            const SizedBox(height: 10),
            Text(
              p.error!,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35),
            ),
            const SizedBox(height: 12),
            Pill(
              color: Colors.white,
              onTap: p.retry,
              child: const Text('Tap to retry', style: TextStyle(color: Colors.black)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _UpNext extends StatelessWidget {
  const _UpNext(this.p, this.left);
  final Player p;
  final int left;
  @override
  Widget build(BuildContext context) {
    final n = p.next!;
    return ColoredBox(
      color: const Color(0xD9000000),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 340,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Up next in $left', style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 13)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(width: 128, child: Still(n, radius: 8, cache: 360)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            n.channel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Pill(
                        wide: true,
                        color: const Color(0x33FFFFFF),
                        onTap: p.cancelNext,
                        child: const Text('Cancel', style: TextStyle(color: Colors.white)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Pill(
                        wide: true,
                        color: Colors.white,
                        onTap: p.skipToNext,
                        child: const Text('Play now', style: TextStyle(color: Colors.black)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons(this.p, this.full, this.used);
  final Player p;
  final bool full;

  /// Something was tapped, so the buttons stay a little longer.
  final VoidCallback used;

  static const _shade = Color(0x66000000);

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    Widget icon(IconData i, String name, VoidCallback? onTap, {double size = 24}) => IconButton(
      tooltip: name,
      onPressed: onTap == null
          ? null
          : () {
              used();
              onTap();
            },
      icon: Icon(i, size: size, color: onTap == null ? const Color(0x66FFFFFF) : Colors.white),
    );
    Widget round(IconData i, String name, VoidCallback? onTap, {double size = 28, double of = 48}) => Material(
      color: _shade,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                used();
                onTap();
              },
        child: Tooltip(
          message: name,
          child: SizedBox.square(
            dimension: of,
            child: Icon(i, size: size, color: onTap == null ? const Color(0x66FFFFFF) : Colors.white),
          ),
        ),
      ),
    );
    final v = p.video;
    if (v == null) return const SizedBox.shrink();
    final live = p.playable?.live ?? false;
    final busy = p.loading || (p.controller?.value.isBuffering ?? false);
    return ColoredBox(
      color: const Color(0x73000000),
      child: Padding(
        padding: full ? const EdgeInsets.symmetric(horizontal: 20, vertical: 4) : EdgeInsets.zero,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Row(
                children: [
                  icon(
                    Icons.keyboard_arrow_down,
                    full ? 'Exit full screen' : 'Minimize',
                    () => full ? app.nav.setFull(false) : app.nav.expand(false),
                    size: 30,
                  ),
                  Expanded(
                    child: full
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                              ),
                              Text(v.channel, maxLines: 1, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                  ListenableBuilder(
                    listenable: app.settings,
                    builder: (_, _) => _AutoplaySwitch(app.settings.autoplay, () {
                      used();
                      app.settings.autoplay = !app.settings.autoplay;
                      context.say('Autoplay is ${app.settings.autoplay ? 'on' : 'off'}');
                    }),
                  ),
                  icon(
                    p.captionTrack != null ? Icons.closed_caption : Icons.closed_caption_outlined,
                    'Captions',
                    () => p.toggleCaptions().catchError((Object e) {
                      if (context.mounted) context.say('$e');
                    }),
                  ),
                  icon(Icons.settings_outlined, 'Settings', () => playerSheet(context, p)),
                ],
              ),
            ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  round(Icons.skip_previous, 'Previous', p.hasPrevious ? p.skipToPrevious : null, size: 26, of: 44),
                  SizedBox(width: full ? 56 : 36),
                  if (busy && !p.ended)
                    const SizedBox.square(dimension: 60)
                  else
                    round(
                      p.ended ? Icons.replay : (p.playing ? Icons.pause : Icons.play_arrow),
                      p.playing ? 'Pause' : 'Play',
                      p.toggle,
                      size: 38,
                      of: 60,
                    ),
                  SizedBox(width: full ? 56 : 36),
                  round(Icons.skip_next, 'Next', p.next != null ? p.skipToNext : null, size: 26, of: 44),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 4,
              bottom: full ? 0 : 6,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Align(alignment: Alignment.centerLeft, child: live ? _Live(p) : _Time(p)),
                      ),
                      icon(
                        full ? Icons.fullscreen_exit : Icons.fullscreen,
                        full ? 'Exit full screen' : 'Full screen',
                        () => app.nav.setFull(!full),
                        size: 28,
                      ),
                    ],
                  ),
                  if (full) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SizedBox(height: 28, child: SeekBar(p)),
                    ),
                    _FullActions(p, used),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FullActions extends StatelessWidget {
  const _FullActions(this.p, this.used);
  final Player p;
  final VoidCallback used;
  @override
  Widget build(BuildContext context) {
    final lib = context.app.library;
    final v = p.video!;
    Widget one(IconData i, String name, VoidCallback onTap) => TextButton.icon(
      onPressed: () {
        used();
        onTap();
      },
      icon: Icon(i, color: Colors.white, size: 21),
      label: Text(name, style: const TextStyle(color: Colors.white, fontSize: 12)),
    );
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final liked = lib.liked(v.id), not = lib.dislikes.contains(v.id);
        return Row(
          children: [
            one(liked ? Icons.thumb_up : Icons.thumb_up_outlined, p.info?.likes ?? 'Like', () => lib.like(v, !liked)),
            one(not ? Icons.thumb_down : Icons.thumb_down_outlined, 'Dislike', () => lib.dislike(v, !not)),
            one(Icons.bookmark_border, 'Save', () => saveTo(context, v)),
            one(Icons.share_outlined, 'Share', () => share(v.link)),
          ],
        );
      },
    );
  }
}

class _AutoplaySwitch extends StatelessWidget {
  const _AutoplaySwitch(this.on, this.onTap);
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Autoplay',
    toggled: on,
    child: InkResponse(
      onTap: onTap,
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: SizedBox(
          width: 34,
          height: 20,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 13,
                width: 32,
                decoration: BoxDecoration(color: const Color(0x80FFFFFF), borderRadius: BorderRadius.circular(7)),
              ),
              AnimatedAlign(
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                duration: const Duration(milliseconds: 150),
                child: Container(
                  width: 19,
                  height: 19,
                  decoration: BoxDecoration(color: on ? Colors.white : const Color(0xFFBDBDBD), shape: BoxShape.circle),
                  child: Icon(on ? Icons.play_arrow : Icons.pause, size: 14, color: Colors.black),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "0:12 / 3:45", and the chapter it's in.
class _Time extends StatelessWidget {
  const _Time(this.p);
  final Player p;
  @override
  Widget build(BuildContext context) {
    final c = p.controller;
    if (c == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: c,
      builder: (_, v, _) {
        final chapter = chapterAt(p.info?.chapters ?? const [], v.position);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(20)),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: clockOf(v.position)),
                TextSpan(
                  text: ' / ${clockOf(v.duration)}',
                  style: const TextStyle(color: Color(0xCCFFFFFF)),
                ),
                if (chapter != null) TextSpan(text: '  ·  ${chapter.title}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        );
      },
    );
  }
}

class _Live extends StatelessWidget {
  const _Live(this.p);
  final Player p;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => p.seek(p.length),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(20)),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 9, color: red),
          SizedBox(width: 6),
          Text(
            'LIVE',
            style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    ),
  );
}

Chapter? chapterAt(List<Chapter> all, Duration t) => all.where((c) => c.start <= t).lastOrNull;

/// The line of the video's length: how far it is, how much has loaded, the chapters. A
/// finger on it finds a place, with a small picture of what's there.
class SeekBar extends StatefulWidget {
  const SeekBar(this.player, {super.key, this.edge = false});
  final Player player;

  /// It lies on the video's lower edge, thin until the buttons are shown.
  final bool edge;
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _at;
  final _over = OverlayPortalController();
  final _link = LayerLink();

  Player get _p => widget.player;

  void _move(double x, double width) => setState(() => _at = (x / width).clamp(0, 1));

  Duration get _place => _p.length * (_at ?? 0);

  @override
  Widget build(BuildContext context) {
    final c = _p.controller;
    if (c == null || (_p.playable?.live ?? false)) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        void end() {
          final to = _place;
          _over.hide();
          setState(() => _at = null);
          unawaited(_p.seek(to));
        }

        return CompositedTransformTarget(
          link: _link,
          child: OverlayPortal(
            controller: _over,
            overlayChildBuilder: (_) => _preview(width),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _p.seek(_p.length * (d.localPosition.dx / width).clamp(0, 1).toDouble()),
              onHorizontalDragStart: (d) {
                _move(d.localPosition.dx, width);
                _over.show();
              },
              onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, width),
              onHorizontalDragEnd: (_) => end(),
              onHorizontalDragCancel: () {
                _over.hide();
                setState(() => _at = null);
              },
              child: ValueListenableBuilder(
                valueListenable: controlsShown,
                builder: (_, shown, _) => ValueListenableBuilder(
                  valueListenable: c,
                  builder: (_, v, _) {
                    final all = v.duration.inMilliseconds;
                    double part(Duration d) => all <= 0 ? 0 : (d.inMilliseconds / all).clamp(0, 1).toDouble();
                    return CustomPaint(
                      size: Size.infinite,
                      painter: _SeekPainter(
                        at: _at ?? part(v.position),
                        loaded: v.buffered.isEmpty ? 0 : part(v.buffered.last.end),
                        marks: [for (final c in _p.info?.chapters ?? const <Chapter>[]) part(c.start)],
                        big: shown || !widget.edge || _at != null,
                        held: _at != null,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _preview(double width) {
    final board = _p.playable?.storyboard;
    final chapter = chapterAt(_p.info?.chapters ?? const [], _place);
    const w = 160.0;
    final h = board == null ? 0.0 : w * board.height / board.width;
    final s = board == null ? 1.0 : w / board.width;
    final spot = board?.at(_place, _p.length);
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _link,
        offset: Offset(((_at ?? 0) * width - w / 2).clamp(8, max(8, width - w - 8)), -h - 50),
        child: IgnorePointer(
          child: SizedBox(
            width: w,
            child: Column(
              children: [
                if (spot != null)
                  Container(
                    width: w,
                    height: h,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      maxWidth: double.infinity,
                      maxHeight: double.infinity,
                      child: Transform.translate(
                        offset: Offset(-spot.column * w, -spot.row * h),
                        child: CachedNetworkImage(
                          imageUrl: spot.url,
                          width: board!.width * board.columns * s,
                          height: board.height * board.rows * s,
                          fit: BoxFit.fill,
                          fadeInDuration: Duration.zero,
                          placeholderFadeInDuration: Duration.zero,
                          useOldImageOnUrlChange: true,
                          errorWidget: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  [clockOf(_place), ?chapter?.title].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    decoration: TextDecoration.none,
                    shadows: [Shadow(blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeekPainter extends CustomPainter {
  _SeekPainter({required this.at, required this.loaded, required this.marks, required this.big, required this.held});
  final double at, loaded;
  final List<double> marks;
  final bool big, held;

  @override
  void paint(Canvas canvas, Size size) {
    final thick = held ? 5.0 : (big ? 3.0 : 2.0);
    final y = size.height / 2;
    void line(double from, double to, Color c) {
      if (to > from) {
        canvas.drawRect(
          Rect.fromLTRB(from * size.width, y - thick / 2, to * size.width, y + thick / 2),
          Paint()..color = c,
        );
      }
    }

    // Each chapter a piece of its own, with a gap between.
    final starts = marks.where((m) => m > 0.001 && m < 0.999).toList();
    final edges = [0.0, ...starts, 1.0];
    final gap = starts.isEmpty ? 0.0 : 2 / size.width;
    for (var i = 0; i + 1 < edges.length; i++) {
      final a = edges[i], b = edges[i + 1] - (i + 2 == edges.length ? 0 : gap);
      line(a, b, const Color(0x4DFFFFFF));
      line(a, min(b, loaded), const Color(0x66FFFFFF));
      line(a, min(b, at), red);
    }
    if (big) {
      canvas.drawCircle(Offset((at * size.width).clamp(6, size.width - 6), y), held ? 9 : 6.5, Paint()..color = red);
    }
  }

  @override
  bool shouldRepaint(_SeekPainter o) =>
      o.at != at || o.loaded != loaded || o.big != big || o.held != held || o.marks.length != marks.length;
}
