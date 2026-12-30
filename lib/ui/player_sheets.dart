import 'package:flutter/material.dart';

import '../data/models.dart';
import '../player/player.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';

String speedName(double s) => s == 1 ? 'Normal' : '${s.toString().replaceFirst(RegExp(r'\.0$'), '')}x';

/// The gear over the video.
Future<void> playerSheet(BuildContext context, Player p) async {
  final all = await p.tracks();
  if (!context.mounted) return;
  final now = all.where((q) => q.track.isSelected).firstOrNull;
  final app = context.app;
  await showSheet<void>(
    context,
    (_) => [
      SheetRow(
        Icons.tune,
        'Quality',
        () => _quality(context, p, all),
        value: p.lines == 0 ? 'Auto${now == null ? '' : ' (${now.label})'}' : now?.label ?? '${p.lines}p',
      ),
      SheetRow(Icons.slow_motion_video, 'Playback speed', () => _speed(context, p), value: speedName(p.speed)),
      SheetRow(
        Icons.closed_caption_outlined,
        'Captions',
        () => _captions(context, p),
        value: p.captionTrack?.name ?? ((p.playable?.captions.isEmpty ?? true) ? 'Unavailable' : 'Off'),
      ),
      if ((p.controller?.isAudioTrackSupportAvailable() ?? false))
        SheetRow(Icons.language, 'Audio track', () => _audio(context, p)),
      SheetRow(
        Icons.bedtime_outlined,
        'Sleep timer',
        () => _sleep(context, p),
        value: p.sleepAtEnd
            ? 'End of video'
            : p.sleepAt == null
            ? 'Off'
            : '${p.sleepAt!.difference(DateTime.now()).inMinutes + 1} min left',
      ),
      SheetRow(Icons.loop, 'Loop video', () {
        p.setLoop(!p.loop);
        context.say('Loop video is ${p.loop ? 'on' : 'off'}');
      }, value: p.loop ? 'On' : 'Off'),
      SheetRow(Icons.lock_outline, 'Lock screen', () {
        p.setLocked(true);
        app.nav.setFull(true);
      }),
      SheetRow(Icons.picture_in_picture_alt, 'Picture-in-picture', () async {
        if (!await app.window.enterPip() && context.mounted) {
          context.say('This phone doesn\'t allow picture-in-picture for MyTube');
        }
      }),
    ],
  );
}

Future<void> _quality(BuildContext context, Player p, List<Quality> all) => showSheet<void>(
  context,
  title: 'Quality for this video',
  (_) => [
    if (all.isEmpty) const Blank('The video hasn\'t loaded yet'),
    if (all.isNotEmpty) SheetRow(null, 'Auto (recommended)', () => p.setLines(0), checked: p.lines == 0),
    for (final q in all)
      SheetRow(
        null,
        q.lines >= 2160 ? '${q.label}  4K' : (q.lines >= 720 ? '${q.label}  HD' : q.label),
        () => p.setLines(q.lines),
        checked: p.lines == q.lines,
      ),
  ],
);

Future<void> _speed(BuildContext context, Player p) => showSheet<void>(
  context,
  title: 'Playback speed',
  (c) => [
    StatefulBuilder(
      builder: (c, set) {
        final l = Look.of(c);
        void to(double v) => set(() => p.setSpeed((v * 20).round() / 20));
        return Column(
          children: [
            Text(
              '${p.speed.toStringAsFixed(2)}x',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: l.text),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Slower',
                  onPressed: p.speed <= 0.25 ? null : () => to(p.speed - 0.05),
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Slider(value: p.speed.clamp(0.25, 3), min: 0.25, max: 3, activeColor: l.text, onChanged: to),
                ),
                IconButton(
                  tooltip: 'Faster',
                  onPressed: p.speed >= 3 ? null : () => to(p.speed + 0.05),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final s in const [1.0, 1.25, 1.5, 2.0, 3.0])
                    ChoiceChip(
                      label: Text(s == 1 ? '1.0' : '$s'),
                      selected: p.speed == s,
                      showCheckmark: false,
                      onSelected: (_) => to(s),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  ],
);

Future<void> _captions(BuildContext context, Player p) {
  Future<void> pick(CaptionTrack? t) async {
    try {
      await p.setCaptions(t);
    } catch (e) {
      if (context.mounted) context.say('$e');
    }
  }

  final all = p.playable?.captions ?? const <CaptionTrack>[];
  return showSheet<void>(
    context,
    title: 'Captions',
    (_) => [
      if (all.isEmpty)
        const Blank('This video has no captions')
      else
        SheetRow(null, 'Off', () => pick(null), checked: p.captionTrack == null),
      for (final t in all) SheetRow(null, t.name, () => pick(t), checked: p.captionTrack == t),
    ],
  );
}

Future<void> _audio(BuildContext context, Player p) async {
  final all = await p.controller?.getAudioTracks() ?? const [];
  if (!context.mounted) return;
  await showSheet<void>(
    context,
    title: 'Audio track',
    (_) => [
      // One of each language, in its best quality.
      for (final t in {for (final t in all) t.label ?? t.language ?? 'Original': t}.entries)
        SheetRow(
          null,
          t.key,
          () => p.controller?.selectAudioTrack(t.value.id),
          checked: all.any((a) => a.isSelected && (a.label ?? a.language ?? 'Original') == t.key),
        ),
    ],
  );
}

Future<void> _sleep(BuildContext context, Player p) => showSheet<void>(
  context,
  title: 'Sleep timer',
  (_) => [
    SheetRow(null, 'Off', () => p.setSleep(null), checked: p.sleepAt == null && !p.sleepAtEnd),
    for (final m in const [10, 15, 20, 30, 45, 60])
      SheetRow(null, '$m minutes', () {
        p.setSleep(Duration(minutes: m));
        context.say('The video will pause in $m minutes');
      }, checked: false),
    SheetRow(null, 'End of video', () => p.setSleep(null, atEnd: true), checked: p.sleepAtEnd),
  ],
);
