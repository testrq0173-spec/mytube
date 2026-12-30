import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/settings.dart';
import '../data/update.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'update_dialog.dart';

void confirmClear(BuildContext context, String what, VoidCallback clear) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    title: Text('Clear $what history?'),
    content: Text('Your $what history will be cleared from this phone. This can\'t be undone.'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
      TextButton(
        onPressed: () {
          Navigator.pop(d);
          clear();
        },
        child: Text('Clear $what history'),
      ),
    ],
  ),
);

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = app.settings;
    final l = Look.of(context);
    Widget head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(
        t,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.soft),
      ),
    );
    Widget on(String t, String about, bool v, ValueChanged<bool> set) => SwitchListTile(
      title: Text(t, style: TextStyle(fontSize: 16, color: l.text)),
      subtitle: about.isEmpty ? null : Text(about, style: TextStyle(fontSize: 13, color: l.soft)),
      value: v,
      onChanged: set,
    );
    Widget pick<T>(String t, Map<T, String> of, T now, ValueChanged<T> set) => ListTile(
      title: Text(t, style: TextStyle(fontSize: 16, color: l.text)),
      subtitle: Text(of[now] ?? '$now', style: TextStyle(fontSize: 13, color: l.soft)),
      onTap: () => showSheet<void>(
        context,
        title: t,
        (_) => [for (final e in of.entries) SheetRow(null, e.value, () => set(e.key), checked: e.key == now)],
      ),
    );
    Widget act(String t, String about, VoidCallback onTap) => ListTile(
      title: Text(t, style: TextStyle(fontSize: 16, color: l.text)),
      subtitle: about.isEmpty ? null : Text(about, style: TextStyle(fontSize: 13, color: l.soft)),
      onTap: onTap,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 90),
          children: [
            head('General'),
            pick(
              'Appearance',
              const {
                ThemeMode.system: 'Use device theme',
                ThemeMode.light: 'Light theme',
                ThemeMode.dark: 'Dark theme',
              },
              s.theme,
              (v) => s.theme = v,
            ),
            pick('Location', Settings.regions, s.region, (v) {
              s.region = v;
              app.tube.region = v;
            }),
            on('Restricted Mode', 'Hides videos that may be for adults', s.restricted, (v) {
              s.restricted = v;
              app.tube.restricted = v;
            }),
            head('Playback'),
            pick(
              'Video quality',
              const {
                0: 'Auto', 144: '144p', 240: '240p', 360: '360p', 480: '480p', 720: '720p', 1080: '1080p',
                1440: '1440p', 2160: '2160p', //
              },
              s.wifiQuality,
              (v) => s.wifiQuality = v,
            ),
            on('Autoplay next video', 'Starts another video when one ends', s.autoplay, (v) => s.autoplay = v),
            on(
              'Background play',
              'Goes on with the screen off or in another app',
              s.background,
              (v) => s.background = v,
            ),
            on('Picture-in-picture', 'A small window when you leave the app', s.pip, (v) => s.pip = v),
            on('Always show captions', '', s.captions, (v) => s.captions = v),
            pick(
              'Double-tap to seek',
              const {5: '5 seconds', 10: '10 seconds', 15: '15 seconds', 20: '20 seconds', 30: '30 seconds'},
              s.skip,
              (v) => s.skip = v,
            ),
            pick('Mini player', const {false: 'Floating', true: 'Bar at the bottom'}, s.miniBar, (v) => s.miniBar = v),
            head('History & privacy'),
            on('Pause watch history', '', s.pauseHistory, (v) => s.pauseHistory = v),
            on('Pause search history', '', s.pauseSearches, (v) => s.pauseSearches = v),
            act('Clear watch history', '', () => confirmClear(context, 'watch', app.library.clearHistory)),
            act('Clear search history', '', () => confirmClear(context, 'search', app.library.clearSearches)),
            act('Show hidden videos and channels again', 'Undoes "Not interested" and "Don\'t recommend channel"', () {
              app.library.unhideAll();
              context.say('They can be recommended again');
            }),
            act('Copy a backup', 'Everything kept here, as text for the clipboard', () async {
              await Clipboard.setData(ClipboardData(text: jsonEncode(app.library.toJson())));
              if (context.mounted) context.say('Copied');
            }),
            head('Updates'),
            const UpdateTile(),
            on('Update automatically', 'Looks for new versions and downloads them on Wi-Fi', s.autoUpdate, (v) {
              s.autoUpdate = v;
              if (v) app.updater.auto();
            }),
            head('About'),
            act('MyTube $appVersion', 'For personal use. Not made or approved by YouTube or Google.', () {
              showLicensePage(context: context, applicationName: 'MyTube', applicationVersion: appVersion);
            }),
          ],
        ),
      ),
    );
  }
}
