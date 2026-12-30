import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import 'app.dart';
import 'channel_page.dart';
import 'look.dart';
import 'playlist_page.dart';
import 'shorts_page.dart';

/// A picture from the network, on the page's gray until it's there.
class Pic extends StatelessWidget {
  const Pic(this.url, {super.key, this.or, this.fit = BoxFit.cover, this.cache = 720});
  final String? url;

  /// Shown when [url] has none.
  final String? or;
  final BoxFit fit;
  final int cache;

  @override
  Widget build(BuildContext context) {
    final gray = ColoredBox(color: Look.of(context).chip);
    if (url == null) return or == null ? gray : Pic(or, fit: fit, cache: cache);
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      memCacheWidth: cache,
      fadeInDuration: const Duration(milliseconds: 120),
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => gray,
      errorWidget: (_, _, _) => or == null || or == url ? gray : Pic(or, fit: fit, cache: cache),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.url, {super.key, this.size = 36, this.name = '', this.onTap});
  final String? url;
  final double size;
  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final letter = name.replaceFirst('@', '').characters.firstOrNull?.toUpperCase() ?? '';
    final image = ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: url != null
            ? Pic(url, cache: 180)
            : ColoredBox(
                color: Colors.primaries[name.hashCode.abs() % Colors.primaries.length].shade700,
                child: Center(
                  child: Text(
                    letter,
                    style: TextStyle(color: Colors.white, fontSize: size * 0.45),
                  ),
                ),
              ),
      ),
    );
    return onTap == null ? image : GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: image);
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.color = const Color(0xB3000000), this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 12, color: Colors.white), const SizedBox(width: 3)],
        Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500, height: 1.25),
        ),
      ],
    ),
  );
}

/// A video's picture, with its length and how far it was watched.
class Still extends StatelessWidget {
  const Still(this.v, {super.key, this.radius = 0, this.cache = 720, this.inset = 8});
  final Video v;
  final double radius, inset;
  final int cache;

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Pic(cache > 400 ? v.bigThumb : v.smallThumb, or: v.smallThumb, cache: cache),
            if (v.live || v.upcoming || v.short || v.length != null)
              Positioned(
                right: inset,
                bottom: inset,
                child: v.live
                    ? const _Badge('LIVE', color: Color(0xE6CC0000), icon: Icons.sensors)
                    : _Badge(v.short ? 'SHORTS' : (v.upcoming ? 'UPCOMING' : clockOf(v.length!))),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ListenableBuilder(
                listenable: library,
                builder: (_, _) {
                  final part = library.partOf(v.id);
                  if (part < 0.01) return const SizedBox.shrink();
                  return SizedBox(
                    height: 3.5,
                    child: ColoredBox(
                      color: const Color(0x99717171),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: part > 0.95 ? 1 : part,
                        child: const ColoredBox(color: red),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A name with its check mark or note.
class Named extends StatelessWidget {
  const Named(this.name, {super.key, this.verified = false, this.artist = false, required this.style});
  final String name;
  final bool verified, artist;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      ),
      if (verified)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Icon(
            artist ? Icons.music_note : Icons.check_circle,
            size: (style.fontSize ?? 12) + 1,
            color: Look.of(context).soft,
          ),
        ),
    ],
  );
}

/// The full-width video of the home page and lists.
class VideoCard extends StatelessWidget {
  const VideoCard(this.v, {super.key, this.onTap});
  final Video v;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: onTap ?? () => openVideo(context, v),
      onLongPress: () => videoMenu(context, v),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Still(v),
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (v.channel.isNotEmpty) ...[
                    Avatar(v.avatar, name: v.channel, onTap: () => openChannel(context, v.channelId)),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, height: 1.33, fontWeight: FontWeight.w500, color: l.text),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          v.line(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, height: 1.4, color: l.soft),
                        ),
                      ],
                    ),
                  ),
                  _Dots(() => videoMenu(context, v)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots(this.onTap);
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkResponse(
    onTap: onTap,
    radius: 22,
    child: Semantics(
      label: 'More',
      button: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
        child: Icon(Icons.more_vert, size: 19, color: Look.of(context).text),
      ),
    ),
  );
}

/// A video with its picture on the left: history, playlists, queues.
class VideoRow extends StatelessWidget {
  const VideoRow(this.v, {super.key, this.onTap, this.onMenu, this.playing = false, this.trailing, this.hold = true});
  final Video v;
  final VoidCallback? onTap, onMenu;
  final bool playing;

  /// Holding it down opens its menu.
  final bool hold;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: onTap ?? () => openVideo(context, v),
      onLongPress: hold ? onMenu ?? () => videoMenu(context, v) : null,
      child: ColoredBox(
        color: playing ? l.chip : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 160, child: Still(v, radius: 8, cache: 360, inset: 5)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.35, color: l.text),
                    ),
                    const SizedBox(height: 4),
                    if (v.channel.isNotEmpty)
                      Named(
                        v.channel,
                        verified: v.verified,
                        artist: v.artist,
                        style: TextStyle(fontSize: 12, height: 1.4, color: l.soft),
                      ),
                    if (v.line(withChannel: false).isNotEmpty)
                      Text(
                        v.line(withChannel: false),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, height: 1.4, color: l.soft),
                      ),
                  ],
                ),
              ),
              trailing ?? _Dots(onMenu ?? () => videoMenu(context, v)),
            ],
          ),
        ),
      ),
    );
  }
}

/// One Short among others: a tall picture with its title over it.
class ShortCard extends StatelessWidget {
  const ShortCard(this.v, this.all, {super.key, this.radius = 12});
  final Video v;
  final List<Video> all;
  final double radius;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => openShorts(context, all, v),
    onLongPress: () => videoMenu(context, v),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Pic(v.bigThumb, or: 'https://i.ytimg.com/vi/${v.id}/hq720.jpg', cache: 400),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(0, 0.2),
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xB3000000)],
              ),
            ),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (v.title.isNotEmpty)
                  Text(
                    v.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                if (v.views.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(v.views, style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
              ],
            ),
          ),
          Positioned(
            top: 2,
            right: 0,
            child: IconButton(
              tooltip: 'More',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_vert, size: 18, color: Colors.white),
              onPressed: () => videoMenu(context, v),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The Shorts among other videos: four on the home page, a row elsewhere.
class ShortsShelf extends StatelessWidget {
  const ShortsShelf(this.shelf, {super.key, this.grid = false});
  final Shelf shelf;
  final bool grid;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final all = shelf.items.cast<Video>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, thickness: grid ? 4 : 0.6, color: l.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: Row(
              children: [
                const ShortsIcon(filled: true, color: red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    shelf.title.isEmpty ? 'Shorts' : shelf.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
                  ),
                ),
              ],
            ),
          ),
          if (grid)
            GridView.count(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 0.6,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [for (final v in all.take(4)) ShortCard(v, all)],
            )
          else
            SizedBox(
              height: 256,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: all.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => SizedBox(width: 148, child: ShortCard(all[i], all)),
              ),
            ),
          if (grid)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Divider(height: 1, thickness: 4, color: l.line),
            ),
        ],
      ),
    );
  }
}

class SubscribeButton extends StatelessWidget {
  const SubscribeButton(this.c, {super.key, this.wide = false, this.onDark = false});
  final Channel c;
  final bool wide, onDark;
  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    final l = onDark ? Look.dark : Look.of(context);
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final on = library.subscribed(c.id);
        return Pill(
          wide: wide,
          color: on ? l.chip : l.text,
          onTap: () {
            if (!on) {
              library.subscribe(c, true);
              context.say('Subscription added');
              return;
            }
            showDialog<void>(
              context: context,
              builder: (d) => AlertDialog(
                content: Text('Unsubscribe from ${c.name}?', style: TextStyle(color: Look.of(d).text, fontSize: 16)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(d);
                      library.subscribe(c, false);
                    },
                    child: const Text('Unsubscribe'),
                  ),
                ],
              ),
            );
          },
          child: Text(on ? 'Subscribed' : 'Subscribe', style: TextStyle(color: on ? l.text : l.page)),
        );
      },
    );
  }
}

/// The rounded buttons of the watch page.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.child, this.onTap, this.color, this.wide = false, this.icon});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final bool wide;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Material(
      color: color ?? l.chip,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 36,
          padding: EdgeInsets.only(left: icon == null ? 16 : 12, right: 16),
          child: Row(
            mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 20, color: l.text), const SizedBox(width: 6)],
              DefaultTextStyle.merge(
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChannelRow extends StatelessWidget {
  const ChannelRow(this.c, {super.key});
  final Channel c;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: () => openChannel(context, c.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        child: Row(
          children: [
            SizedBox(
              width: 128,
              child: Center(child: Avatar(c.avatar, size: 88, name: c.name)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Named(
                    c.name,
                    verified: c.verified,
                    style: TextStyle(fontSize: 16, color: l.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [c.handle, c.subscribers].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 12, height: 1.4, color: l.soft),
                  ),
                  const SizedBox(height: 10),
                  SubscribeButton(c),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A picture with the edges of others behind it.
class ListThumb extends StatelessWidget {
  const ListThumb(this.url, {super.key, required this.count, this.radius = 12, this.icon = Icons.playlist_play});
  final String? url;
  final String count;
  final double radius;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Column(
      children: [
        FractionallySizedBox(
          widthFactor: 0.9,
          child: Container(
            height: 4,
            decoration: BoxDecoration(
              color: l.soft.withValues(alpha: 0.55),
              borderRadius: BorderRadius.vertical(top: Radius.circular(radius * 0.7)),
            ),
          ),
        ),
        const SizedBox(height: 1.5),
        ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Pic(url),
                if (count.isNotEmpty) Positioned(right: 6, bottom: 6, child: _Badge(count, icon: icon)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PlaylistCard extends StatelessWidget {
  const PlaylistCard(this.p, {super.key});
  final Playlist p;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: () => openPlaylist(context, p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 160, child: ListThumb(p.thumb, count: p.count, radius: 8)),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.35, color: l.text),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [p.by, p.mix ? 'Mix' : 'Playlist'].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12, height: 1.4, color: l.soft),
                    ),
                  ],
                ),
              ),
            ),
            _Dots(() => playlistMenu(context, p)),
          ],
        ),
      ),
    );
  }
}

class PostCard extends StatelessWidget {
  const PostCard(this.p, {super.key});
  final Post p;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(p.avatar, name: p.author),
              const SizedBox(width: 12),
              Text(
                p.author,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: l.text),
              ),
              const SizedBox(width: 6),
              Text(p.when, style: TextStyle(fontSize: 12, color: l.soft)),
            ],
          ),
          if (p.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(p.text, style: TextStyle(fontSize: 14, height: 1.45, color: l.text)),
            ),
          if (p.images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                height: 300,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: p.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedNetworkImage(imageUrl: p.images[i], height: 300, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
          if (p.video != null) Padding(padding: const EdgeInsets.only(top: 12), child: VideoRow(p.video!)),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Icon(Icons.thumb_up_outlined, size: 16, color: l.soft),
                const SizedBox(width: 6),
                Text(p.likes, style: TextStyle(fontSize: 12, color: l.soft)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: l.line),
        ],
      ),
    );
  }
}

/// Whatever a list holds, as it looks there.
class ItemView extends StatelessWidget {
  const ItemView(this.item, {super.key, this.home = false, this.rows = false});
  final Item item;

  /// On the home page Shorts are in a square of four.
  final bool home;

  /// Videos as rows, not cards.
  final bool rows;

  @override
  Widget build(BuildContext context) => switch (item) {
    final Video v => rows ? VideoRow(v) : VideoCard(v),
    final Channel c => ChannelRow(c),
    final Playlist p => PlaylistCard(p),
    final Post p => PostCard(p),
    final Shelf s when s.shorts => ShortsShelf(s, grid: home),
    final Shelf s => _Row(s),
  };
}

/// A titled row of videos to swipe through sideways.
class _Row extends StatelessWidget {
  const _Row(this.s);
  final Shelf s;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (s.title.isNotEmpty)
          InkWell(
            onTap: s.playlist == null ? null : () => openPlaylist(context, Playlist(id: s.playlist!, title: s.title)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.title,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
                    ),
                  ),
                  if (s.playlist != null) Icon(Icons.chevron_right, color: l.text),
                ],
              ),
            ),
          ),
        for (final i in s.items.take(s.playlist == null ? 5 : 4)) ItemView(i, rows: true),
        const SizedBox(height: 12),
        Divider(height: 1, color: l.line),
      ],
    );
  }
}

/// A list that's asked for page by page.
class Pager extends ChangeNotifier {
  Pager(this._ask);

  /// Null for the first page; gives the token of the next one back.
  final Future<Page> Function(String? token) _ask;
  final items = <Item>[];
  String? _next;
  bool loading = false, done = false;
  Object? error;
  int _turn = 0;
  bool _gone = false;

  bool get empty => items.isEmpty;

  Future<void> start() async {
    _turn++;
    loading = false;
    done = false;
    _next = null;
    error = null;
    await _load(first: true);
  }

  Future<void> more() async {
    if (loading || done || error != null) return;
    await _load();
  }

  Future<void> retry() {
    error = null;
    return items.isEmpty ? start() : _load();
  }

  Future<void> _load({bool first = false}) async {
    final turn = _turn;
    loading = true;
    _tell();
    try {
      final p = await _ask(first ? null : _next);
      if (turn != _turn) return;
      if (first) items.clear();
      items.addAll(p.items);
      _next = p.next;
      done = p.next == null;
    } catch (e) {
      if (turn != _turn) return;
      error = e;
      debugPrint('list: $e');
    }
    loading = false;
    _tell();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// The rows of a [Pager], with what's shown while they load, when they fail and at the end.
class PagerSliver extends StatelessWidget {
  const PagerSliver(this.pager, {super.key, this.home = false, this.rows = false, this.empty = 'Nothing here'});
  final Pager pager;
  final bool home, rows;
  final String empty;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pager,
    builder: (context, _) {
      final items = pager.items;
      if (items.isEmpty) {
        if (pager.error != null) {
          return SliverFillRemaining(hasScrollBody: false, child: Trouble('${pager.error}', onRetry: pager.retry));
        }
        if (pager.loading || !pager.done) {
          return SliverList.builder(itemCount: 4, itemBuilder: (_, _) => rows ? const GhostRow() : const GhostCard());
        }
        return SliverFillRemaining(hasScrollBody: false, child: Center(child: Blank(empty)));
      }
      final allShorts = items.every((i) => i is Video && i.short);
      final last = SliverToBoxAdapter(
        child: pager.done
            ? const SizedBox(height: 90)
            : pager.error != null
            ? SizedBox(height: 200, child: Trouble('${pager.error}', onRetry: pager.retry))
            : const Padding(
                padding: EdgeInsets.only(top: 20, bottom: 110),
                child: Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3))),
              ),
      );
      void near(int i) {
        if (i >= items.length - 4) scheduleMicrotask(pager.more);
      }

      return SliverMainAxisGroup(
        slivers: [
          if (allShorts)
            SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                childAspectRatio: 0.6,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: items.length,
              itemBuilder: (_, i) {
                near(i);
                return ShortCard(items[i] as Video, items.cast<Video>(), radius: 0);
              },
            )
          else
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                near(i);
                return ItemView(items[i], home: home, rows: rows);
              },
            ),
          last,
        ],
      );
    },
  );
}

class Blank extends StatelessWidget {
  const Blank(this.title, {super.key, this.about = '', this.icon});
  final String title, about;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 72, color: l.soft), const SizedBox(height: 20)],
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, color: l.text),
          ),
          if (about.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              about,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: l.soft),
            ),
          ],
        ],
      ),
    );
  }
}

class Trouble extends StatelessWidget {
  const Trouble(this.message, {super.key, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Blank(message, icon: Icons.cloud_off_outlined),
        Transform.translate(
          offset: const Offset(0, -20),
          child: Pill(onTap: onRetry, child: const Text('Try again')),
        ),
      ],
    ),
  );
}

/// The gray shapes where videos are about to be.
class GhostCard extends StatelessWidget {
  const GhostCard({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Look.of(context).chip;
    Widget bar(double w) => Container(
      width: w,
      height: 12,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(color: c),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(radius: 18, backgroundColor: c),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(260), bar(180)]),
            ],
          ),
        ),
      ],
    );
  }
}

class GhostRow extends StatelessWidget {
  const GhostRow({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Look.of(context).chip;
    Widget bar(double w) => Container(width: w, height: 11, margin: const EdgeInsets.only(bottom: 8), color: c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 160,
            height: 90,
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(150), bar(110), bar(80)]),
        ],
      ),
    );
  }
}

/// The row of chips under the top bar.
class Chips extends StatelessWidget {
  const Chips(this.names, this.selected, this.onTap, {super.key, this.lead});
  final List<String> names;
  final int selected;
  final ValueChanged<int> onTap;
  final Widget? lead;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          if (lead != null) Padding(padding: const EdgeInsets.only(right: 8), child: lead),
          for (final (i, n) in names.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: i == selected ? l.text : l.chip,
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        n,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: i == selected ? l.page : l.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Sheets.

/// The rounded sheet that comes up from below, a little in from the edges.
Future<T?> showSheet<T>(BuildContext context, List<Widget> Function(BuildContext) rows, {String? title}) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) {
        final l = Look.of(c);
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.all(8),
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.72, maxWidth: 480),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: l.sheet, borderRadius: BorderRadius.circular(16)),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: l.soft.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: Text(
                        title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: l.text),
                      ),
                    ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows(c)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

/// One line of a sheet; the sheet closes before [onTap] runs.
class SheetRow extends StatelessWidget {
  const SheetRow(this.icon, this.text, this.onTap, {super.key, this.value, this.checked});
  final IconData? icon;
  final String text;
  final VoidCallback onTap;
  final String? value;

  /// For a list to choose from: whether it's this one.
  final bool? checked;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: checked != null
                  ? (checked! ? Icon(Icons.check, size: 22, color: l.text) : null)
                  : (icon == null ? null : Icon(icon, size: 24, color: l.text)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 14, color: l.text)),
            ),
            if (value != null) ...[
              const SizedBox(width: 12),
              Text(value!, style: TextStyle(fontSize: 14, color: l.soft)),
              Icon(Icons.chevron_right, size: 20, color: l.soft),
            ],
          ],
        ),
      ),
    );
  }
}

void share(String link) => SharePlus.instance.share(ShareParams(text: link));

Future<void> videoMenu(BuildContext context, Video v, {List<Widget> Function(BuildContext)? extra}) {
  final app = context.app;
  final lib = app.library;
  return showSheet<void>(
    context,
    (c) => [
      ...?extra?.call(c),
      if (!v.short)
        SheetRow(Icons.queue_play_next, 'Play next in queue', () {
          if (app.player.video == null) return context.watch(v);
          app.player.playNext(v);
          context.say('Added to queue');
        }),
      if (lib.isLater(v.id))
        SheetRow(Icons.watch_later, 'Remove from Watch later', () => lib.setLater(v, false))
      else
        SheetRow(Icons.watch_later_outlined, 'Save to Watch later', () {
          lib.setLater(v, true);
          context.say('Saved to Watch later');
        }),
      SheetRow(Icons.bookmark_border, 'Save to playlist', () => saveTo(context, v)),
      SheetRow(Icons.share_outlined, 'Share', () => share(v.link)),
      SheetRow(Icons.not_interested, 'Not interested', () {
        lib.hideVideo(v.id);
        context.say('Video removed', action: 'UNDO', onAction: () => lib.hideVideo(v.id, false));
      }),
      if (v.channelId != null)
        SheetRow(Icons.block, 'Don\'t recommend channel', () {
          lib.hideChannel(v.channelId!);
          context.say(
            'We won\'t recommend videos from this channel',
            action: 'UNDO',
            onAction: () => lib.hideChannel(v.channelId!, false),
          );
        }),
    ],
  );
}

Future<void> playlistMenu(BuildContext context, Playlist p) {
  final lib = context.app.library;
  return showSheet<void>(
    context,
    (_) => [
      if (!p.mix)
        SheetRow(
          lib.isSaved(p.id) ? Icons.bookmark : Icons.bookmark_border,
          lib.isSaved(p.id) ? 'Remove from library' : 'Save to library',
          () => lib.keep(p, !lib.isSaved(p.id)),
        ),
      SheetRow(Icons.share_outlined, 'Share', () => share('https://youtube.com/playlist?list=${p.id}')),
    ],
  );
}

/// Which playlists a video is in.
Future<void> saveTo(BuildContext context, Video v) {
  final lib = context.app.library;
  return showSheet<void>(
    context,
    title: 'Save to…',
    (c) => [
      ListenableBuilder(
        listenable: lib,
        builder: (c, _) {
          final l = Look.of(c);
          Widget box(String name, bool on, ValueChanged<bool> set) => InkWell(
            onTap: () => set(!on),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(on ? Icons.check_box : Icons.check_box_outline_blank, color: on ? l.link : l.soft),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(name, style: TextStyle(fontSize: 14, color: l.text)),
                  ),
                  Icon(Icons.lock_outline, size: 18, color: l.soft),
                ],
              ),
            ),
          );
          return Column(
            children: [
              box('Watch later', lib.isLater(v.id), (on) => lib.setLater(v, on)),
              for (final p in lib.lists) box(p.name, p.videos.any((x) => x.id == v.id), (on) => lib.put(p, v, on)),
            ],
          );
        },
      ),
      const Divider(height: 1),
      SheetRow(Icons.add, 'New playlist', () async {
        final name = await askName(context, 'New playlist');
        if (name != null) lib.put(lib.newList(name), v, true);
      }),
    ],
  );
}

Future<String?> askName(BuildContext context, String title, [String now = '']) async {
  final field = TextEditingController(text: now);
  final name = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        maxLength: 150,
        style: TextStyle(color: Look.of(d).text),
        decoration: const InputDecoration(hintText: 'Title', counterText: ''),
        onSubmitted: (s) => Navigator.pop(d, s),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(d, field.text), child: Text(now.isEmpty ? 'Create' : 'Save')),
      ],
    ),
  );
  return name == null || name.trim().isEmpty ? null : name.trim();
}

// Opening things.

void openVideo(BuildContext context, Video v) => v.short ? openShorts(context, [v], v) : context.watch(v);

void openChannel(BuildContext context, String? id) {
  if (id == null || id.isEmpty) return;
  context.app.nav.push(ChannelScreen(id));
}

void openShorts(BuildContext context, List<Video> all, Video v) {
  final nav = context.app.nav;
  nav.push(ShortsScreen(start: all.skip(all.indexWhere((x) => x.id == v.id).clamp(0, all.length)).toList()));
}

void openPlaylist(BuildContext context, Playlist p) {
  if (p.mix && p.first != null) {
    context.watch(
      Video(id: p.first!, title: p.title),
      mix: p.id,
      name: p.title,
      list: const [],
    );
  } else {
    context.app.nav.push(PlaylistScreen(p));
  }
}
