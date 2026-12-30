import 'package:flutter/material.dart';

import '../data/library.dart';
import '../data/models.dart';
import 'app.dart';
import 'common.dart';
import 'home_page.dart';
import 'look.dart';
import 'playlist_page.dart';
import 'settings_page.dart';

class YouScreen extends StatelessWidget {
  const YouScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final lib = app.library;
    final l = Look.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([lib, app.settings]),
          builder: (context, _) {
            final history = lib.history.take(20).toList();
            return CustomScrollView(
              slivers: [
                TopBar(title: 'You', settings: true, onSettings: () => app.nav.push(const SettingsScreen())),
                SliverList.list(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Row(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(color: l.chip, shape: BoxShape.circle),
                            child: Icon(Icons.person, size: 42, color: l.soft),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'On this phone',
                                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: l.text),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${lib.subscriptions.length} subscriptions · ${lib.likes.length} liked · no account',
                                  style: TextStyle(fontSize: 12, color: l.soft),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          Pill(
                            icon: app.settings.pauseHistory ? Icons.visibility : Icons.visibility_off_outlined,
                            onTap: () {
                              app.settings
                                ..pauseHistory = !app.settings.pauseHistory
                                ..pauseSearches = app.settings.pauseHistory;
                              context.say(
                                app.settings.pauseHistory
                                    ? 'Incognito: nothing you watch or search is kept'
                                    : 'Your history is kept again',
                              );
                            },
                            child: Text(app.settings.pauseHistory ? 'Turn off Incognito' : 'Turn on Incognito'),
                          ),
                          const SizedBox(width: 8),
                          Pill(
                            icon: Icons.subscriptions_outlined,
                            onTap: () => app.nav.go(2),
                            child: const Text('Subscriptions'),
                          ),
                        ],
                      ),
                    ),
                    _Head('History', () => app.nav.push(const HistoryScreen())),
                    if (history.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Text('Videos you watch show up here', style: TextStyle(color: l.soft)),
                      )
                    else
                      SizedBox(
                        height: 158,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: history.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, i) => _Small(history[i].video),
                        ),
                      ),
                    _Head('Playlists', () => app.nav.push(const PlaylistsScreen()), onAdd: () => _add(context, lib)),
                    SizedBox(
                      height: 162,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          for (final p in _lists(context)) Padding(padding: const EdgeInsets.only(right: 12), child: p),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Divider(color: l.line, height: 1),
                    ListTile(
                      leading: const Icon(Icons.watch_later_outlined),
                      title: const Text('Watch later'),
                      trailing: Text('${lib.later.length}'),
                      onTap: () => openLater(context),
                    ),
                    ListTile(
                      leading: const Icon(Icons.thumb_up_outlined),
                      title: const Text('Liked videos'),
                      trailing: Text('${lib.likes.length}'),
                      onTap: () => openLiked(context),
                    ),
                    ListTile(
                      leading: const Icon(Icons.settings_outlined),
                      title: const Text('Settings'),
                      onTap: () => app.nav.push(const SettingsScreen()),
                    ),
                    const SizedBox(height: 90),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> _add(BuildContext context, Library lib) async {
  final name = await askName(context, 'New playlist');
  if (name != null) lib.newList(name);
}

void openLater(BuildContext context) => context.app.nav.push(
  OwnListScreen(title: 'Watch later', videos: (l) => l.later, remove: (l, v) => l.setLater(v, false)),
);
void openLiked(BuildContext context) => context.app.nav.push(
  OwnListScreen(title: 'Liked videos', videos: (l) => l.likes, remove: (l, v) => l.like(v, false)),
);
void openOwn(BuildContext context, OwnList p) => context.app.nav.push(
  OwnListScreen(title: p.name, own: p, videos: (_) => p.videos, remove: (l, v) => l.put(p, v, false)),
);

/// Every playlist, kept here or YouTube's, as small cards.
List<Widget> _lists(BuildContext context) {
  final lib = context.app.library;
  return [
    _SmallList(
      'Watch later',
      'On this phone',
      lib.later.firstOrNull?.bigThumb,
      lib.later.length,
      () => openLater(context),
      icon: Icons.watch_later_outlined,
    ),
    _SmallList(
      'Liked videos',
      'On this phone',
      lib.likes.firstOrNull?.bigThumb,
      lib.likes.length,
      () => openLiked(context),
      icon: Icons.thumb_up_outlined,
    ),
    for (final p in lib.lists)
      _SmallList(p.name, 'On this phone', p.videos.firstOrNull?.bigThumb, p.videos.length, () => openOwn(context, p)),
    for (final p in lib.saved)
      _SmallList(p.title, p.by.isEmpty ? 'Playlist' : p.by, p.thumb, null, () => openPlaylist(context, p)),
  ];
}

class _Head extends StatelessWidget {
  const _Head(this.title, this.onTap, {this.onAdd});
  final String title;
  final VoidCallback onTap;
  final VoidCallback? onAdd;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
              ),
            ),
            if (onAdd != null)
              InkResponse(
                onTap: onAdd,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Icon(Icons.add, color: l.text),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: l.line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                'View all',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: l.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small(this.v);
  final Video v;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return GestureDetector(
      onTap: () => openVideo(context, v),
      onLongPress: () => videoMenu(context, v),
      child: SizedBox(
        width: 160,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Still(v, radius: 10, cache: 360, inset: 5),
            const SizedBox(height: 8),
            Text(
              v.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.25, color: l.text),
            ),
            Text(
              v.channel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: l.soft),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallList extends StatelessWidget {
  const _SmallList(this.name, this.by, this.thumb, this.count, this.onTap, {this.icon = Icons.playlist_play});
  final String name, by;
  final String? thumb;
  final int? count;
  final VoidCallback onTap;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 160,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListThumb(thumb, count: count == null ? '' : '$count', radius: 10, icon: icon),
            const SizedBox(height: 8),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: l.text),
            ),
            Text(
              by,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: l.soft),
            ),
          ],
        ),
      ),
    );
  }
}

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.app.library;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Playlists'),
        actions: [
          IconButton(tooltip: 'New playlist', onPressed: () => _add(context, lib), icon: const Icon(Icons.add)),
        ],
      ),
      body: ListenableBuilder(
        listenable: lib,
        builder: (context, _) => GridView.count(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          crossAxisCount: 2,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 1.08,
          children: _lists(context),
        ),
      ),
    );
  }
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _find = '';

  static String _day(DateTime d) {
    final now = DateTime.now();
    final n = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (n <= 0) return 'Today';
    if (n == 1) return 'Yesterday';
    if (n < 7) return days[d.weekday - 1];
    return '${months[d.month - 1]} ${d.day}${d.year == now.year ? '' : ', ${d.year}'}';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final lib = app.library;
    final l = Look.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert),
            onPressed: () => showSheet<void>(
              context,
              (_) => [
                SheetRow(
                  Icons.delete_outline,
                  'Clear all watch history',
                  () => confirmClear(context, 'watch', lib.clearHistory),
                ),
                SheetRow(
                  app.settings.pauseHistory ? Icons.play_circle_outline : Icons.pause_circle_outline,
                  app.settings.pauseHistory ? 'Turn on watch history' : 'Pause watch history',
                  () => app.settings.pauseHistory = !app.settings.pauseHistory,
                ),
              ],
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final q = _find.toLowerCase();
          final rows = <Object>[];
          String? day;
          for (final h in lib.history) {
            if (q.isNotEmpty && !'${h.video.title} ${h.video.channel}'.toLowerCase().contains(q)) continue;
            final d = _day(h.at);
            if (d != day) {
              day = d;
              rows.add(d);
              // The Shorts of a day in one row.
              final shorts = [
                for (final x in lib.history)
                  if (x.short && _day(x.at) == d && (q.isEmpty || x.video.title.toLowerCase().contains(q))) x.video,
              ];
              if (shorts.isNotEmpty) rows.add(Shelf('Shorts', shorts));
            }
            if (!h.short) rows.add(h);
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 90),
            itemCount: rows.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: TextField(
                    onChanged: (s) => setState(() => _find = s),
                    style: TextStyle(fontSize: 15, color: l.text),
                    decoration: InputDecoration(
                      icon: Icon(Icons.search, color: l.soft),
                      hintText: 'Search watch history',
                      hintStyle: TextStyle(color: l.soft),
                      border: InputBorder.none,
                    ),
                  ),
                );
              }
              return switch (rows[i - 1]) {
                final String day => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Text(
                    day,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
                  ),
                ),
                final Shelf s => ShortsShelf(s),
                final Watched w => Dismissible(
                  key: ValueKey(w.video.id),
                  onDismissed: (_) => lib.forget(w.video.id),
                  background: const ColoredBox(color: red),
                  child: VideoRow(
                    w.video,
                    onMenu: () => videoMenu(
                      context,
                      w.video,
                      extra: (_) => [
                        SheetRow(Icons.delete_outline, 'Remove from watch history', () => lib.forget(w.video.id)),
                      ],
                    ),
                  ),
                ),
                _ => const SizedBox.shrink(),
              };
            },
          );
        },
      ),
    );
  }
}
