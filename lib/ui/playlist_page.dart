import 'package:flutter/material.dart' hide Page;

import '../data/library.dart';
import '../data/models.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';

/// The top of a playlist's page: its picture, what it is, and the buttons that play it.
class ListHead extends StatelessWidget {
  const ListHead({
    super.key,
    required this.title,
    required this.thumb,
    this.by = '',
    this.facts = '',
    this.about = '',
    this.onBy,
    required this.onPlay,
    required this.onShuffle,
    this.actions = const [],
  });
  final String title, by, facts, about;
  final String? thumb;
  final VoidCallback? onBy, onPlay, onShuffle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (thumb != null)
            Center(
              child: FractionallySizedBox(
                widthFactor: 0.82,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(aspectRatio: 16 / 9, child: Pic(thumb)),
                ),
              ),
            ),
          const SizedBox(height: 18),
          Text(
            title,
            style: TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w700, color: l.text),
          ),
          const SizedBox(height: 8),
          if (by.isNotEmpty)
            GestureDetector(
              onTap: onBy,
              child: Text(
                'by $by',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
              ),
            ),
          const SizedBox(height: 4),
          Text(facts, style: TextStyle(fontSize: 12, color: l.soft)),
          if (about.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                about,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.4, color: l.soft),
              ),
            ),
          if (actions.isNotEmpty) Row(children: actions) else const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Pill(
                  wide: true,
                  color: l.text,
                  onTap: onPlay,
                  child: Row(
                    children: [
                      Icon(Icons.play_arrow, color: l.page, size: 22),
                      const SizedBox(width: 4),
                      Text('Play all', style: TextStyle(color: l.page)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Pill(wide: true, icon: Icons.shuffle, onTap: onShuffle, child: const Text('Shuffle')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A playlist of YouTube's.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen(this.p, {super.key});
  final Playlist p;
  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  PlaylistPage? _page;
  late final _pager = Pager((token) async {
    final tube = context.app.tube;
    if (token != null) return tube.more(token);
    final p = await tube.playlist(widget.p.id);
    if (mounted) setState(() => _page = p);
    return p.page;
  });

  @override
  void initState() {
    super.initState();
    _pager.start();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  List<Video> get _videos => _pager.items.whereType<Video>().toList();
  String get _title => (_page?.title ?? '').isEmpty ? widget.p.title : _page!.title;

  void _play(Video v, [List<Video>? list]) => context.watch(v, list: list ?? _videos, name: _title);

  @override
  Widget build(BuildContext context) {
    final lib = context.app.library;
    return Scaffold(
      appBar: AppBar(),
      body: ListenableBuilder(
        listenable: Listenable.merge([_pager, lib]),
        builder: (context, _) {
          final p = _page;
          if (p == null) {
            return _pager.error != null
                ? Trouble('${_pager.error}', onRetry: _pager.retry)
                : const Center(child: CircularProgressIndicator());
          }
          final videos = _videos;
          final kept = Playlist(id: widget.p.id, title: _title, by: p.by, count: widget.p.count, thumb: p.thumb);
          final saved = lib.isSaved(widget.p.id);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ListHead(
                  title: _title,
                  thumb: p.thumb,
                  by: p.by,
                  facts: p.facts,
                  about: p.about,
                  onBy: () => openChannel(context, p.byId),
                  onPlay: videos.isEmpty ? null : () => _play(videos.first),
                  onShuffle: videos.isEmpty
                      ? null
                      : () {
                          final mixed = [...videos]..shuffle();
                          _play(mixed.first, mixed);
                        },
                  actions: [
                    IconButton(
                      tooltip: saved ? 'Remove from library' : 'Save to library',
                      onPressed: () {
                        lib.keep(kept, !saved);
                        context.say(saved ? 'Removed from library' : 'Saved to library');
                      },
                      icon: Icon(saved ? Icons.bookmark_added : Icons.bookmark_add_outlined),
                    ),
                    IconButton(
                      tooltip: 'Share',
                      onPressed: () => share('https://youtube.com/playlist?list=${widget.p.id}'),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: videos.length,
                itemBuilder: (_, i) {
                  if (i >= videos.length - 5) Future.microtask(_pager.more);
                  return VideoRow(videos[i], onTap: () => _play(videos[i]));
                },
              ),
              SliverToBoxAdapter(
                child: _pager.done
                    ? const SizedBox(height: 90)
                    : const Padding(
                        padding: EdgeInsets.all(30),
                        child: Center(child: CircularProgressIndicator()),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A list kept on this phone: Watch later, Liked videos, or a playlist made here.
class OwnListScreen extends StatelessWidget {
  const OwnListScreen({super.key, required this.title, required this.videos, required this.remove, this.own});
  final String title;
  final List<Video> Function(Library) videos;
  final void Function(Library, Video) remove;

  /// The playlist, when it's one that can be renamed and put in another order.
  final OwnList? own;

  @override
  Widget build(BuildContext context) {
    final lib = context.app.library;
    final own = this.own;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final all = [...videos(lib)];
        final name = own?.name ?? title;
        void play(Video v, [List<Video>? list]) => v.short
            ? openShorts(context, all.where((x) => x.short).toList(), v)
            : context.watch(v, list: list ?? all.where((x) => !x.short).toList(), name: name);
        final long = all.where((v) => !v.short).toList();
        Widget row(int i) => VideoRow(
          all[i],
          key: ValueKey(all[i].id),
          hold: own == null,
          onTap: () => play(all[i]),
          onMenu: () => videoMenu(
            context,
            all[i],
            extra: (_) => [SheetRow(Icons.delete_outline, 'Remove from $name', () => remove(lib, all[i]))],
          ),
        );
        return Scaffold(
          appBar: AppBar(
            actions: [
              if (own != null)
                IconButton(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => showSheet<void>(
                    context,
                    (_) => [
                      SheetRow(Icons.edit_outlined, 'Rename playlist', () async {
                        final to = await askName(context, 'Rename playlist', own.name);
                        if (to != null) lib.rename(own, to);
                      }),
                      SheetRow(Icons.delete_outline, 'Delete playlist', () => _delete(context, lib, own)),
                    ],
                  ),
                ),
            ],
          ),
          body: all.isEmpty
              ? Center(
                  child: Blank(name, about: 'No videos here yet', icon: Icons.playlist_play),
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: ListHead(
                        title: name,
                        thumb: all.first.bigThumb,
                        by: 'You',
                        facts: '${all.length} ${all.length == 1 ? 'video' : 'videos'} · On this phone',
                        onPlay: long.isEmpty ? null : () => play(long.first),
                        onShuffle: long.isEmpty
                            ? null
                            : () {
                                final mixed = [...long]..shuffle();
                                play(mixed.first, mixed);
                              },
                      ),
                    ),
                    if (own != null)
                      SliverReorderableList(
                        itemCount: all.length,
                        onReorderItem: (from, to) => lib.move(own, from, to),
                        itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                          key: ValueKey(all[i].id),
                          index: i,
                          child: Material(color: Look.of(context).page, child: row(i)),
                        ),
                      )
                    else
                      SliverList.builder(itemCount: all.length, itemBuilder: (_, i) => row(i)),
                    const SliverToBoxAdapter(child: SizedBox(height: 90)),
                  ],
                ),
        );
      },
    );
  }

  void _delete(BuildContext context, Library lib, OwnList own) => showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('Delete ${own.name}?'),
      content: const Text('Deleting a playlist can\'t be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        TextButton(
          onPressed: () {
            Navigator.pop(d);
            Navigator.pop(context);
            lib.delete(own);
          },
          child: const Text('Delete'),
        ),
      ],
    ),
  );
}
