import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:url_launcher/url_launcher.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/taste.dart';
import '../data/parse.dart' show age, clock;
import '../player/player.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'search_page.dart';

enum _Panel { about, comments, queue, chapters, transcript }

/// What's under the video: what it is, its channel, its comments and what to watch next.
class WatchPage extends StatefulWidget {
  const WatchPage({super.key});
  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  late final _app = context.app;
  Player get _p => _app.player;
  _Panel? _panel;
  late final _related = Pager((token) async {
    if (token != null) {
      final p = await _app.tube.moreRelated(token);
      return Page(Taste(_app.library).rank(p.items), p.next);
    }
    return _p.info?.related ?? const Page([]);
  });
  Pager? _byChannel;
  int _chip = 0;
  WatchInfo? _had;
  CommentPage? _comments;

  /// Kept while the panel is closed, so that it opens where it was.
  Future<CommentPage>? _asked;

  @override
  void initState() {
    super.initState();
    _p.addListener(_changed);
    _app.nav.closePanel = () {
      if (_panel == null) return false;
      setState(() => _panel = null);
      return true;
    };
    _changed();
  }

  @override
  void dispose() {
    _p.removeListener(_changed);
    _related.dispose();
    _byChannel?.dispose();
    super.dispose();
  }

  void _changed() {
    final i = _p.info;
    if (i != null && i != _had) {
      _had = i;
      unawaited(_related.start());
      if (i.commentsToken != null) {
        final f = _asked = _app.tube.comments(i.commentsToken!);
        f.then(
          (c) => mounted ? setState(() => _comments = c) : null,
          onError: (Object e) => debugPrint('comments: $e'),
        );
      }
    }
    if (mounted) setState(() {});
  }

  void _open(_Panel p) => setState(() => _panel = p);

  @override
  Widget build(BuildContext context) {
    final v = _p.video;
    if (v == null) return const SizedBox.shrink();
    final i = _p.info;
    return Stack(
      children: [
        Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _About(v, i, onMore: () => _open(_Panel.about))),
                  SliverToBoxAdapter(child: _ChannelLine(v, i)),
                  SliverToBoxAdapter(child: _Actions(v, i)),
                  if (i == null && _p.infoError != null)
                    SliverToBoxAdapter(child: Trouble(_p.infoError!, onRetry: _p.loadInfo))
                  else if (i == null)
                    SliverList.builder(itemCount: 2, itemBuilder: (_, _) => const GhostCard())
                  else ...[
                    SliverToBoxAdapter(child: _CommentTeaser(i, _comments, () => _open(_Panel.comments))),
                    if (i.chapters.isNotEmpty)
                      SliverToBoxAdapter(child: _ChapterRow(i.chapters, _p, () => _open(_Panel.chapters))),
                    SliverToBoxAdapter(
                      child: Chips(['All', 'From ${v.channel}'], _chip, (n) {
                        if (n == 1 && v.channelId != null) {
                          _byChannel ??= Pager((token) async {
                            if (token != null) return _app.tube.more(token);
                            return (await _app.tube.channelTab(v.channelId!, Tube.videosTab)).$1;
                          })..start();
                        }
                        setState(() => _chip = n);
                      }),
                    ),
                    PagerSliver(_chip == 1 && _byChannel != null ? _byChannel! : _related, empty: 'Nothing related'),
                  ],
                ],
              ),
            ),
            if (_p.list.isNotEmpty) _QueueBar(_p, () => _open(_Panel.queue)),
          ],
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, a) => SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(a),
            child: child,
          ),
          child: switch (_panel) {
            null => const SizedBox.shrink(),
            _Panel.about => _PanelFrame(
              key: const ValueKey('about'),
              title: 'Description',
              onClose: _app.nav.closePanel,
              child: _Description(v, i, _p, onTranscript: () => _open(_Panel.transcript)),
            ),
            _Panel.comments => _PanelFrame(
              key: const ValueKey('comments'),
              title: 'Comments',
              count: _comments?.count ?? i?.commentCount ?? '',
              onClose: _app.nav.closePanel,
              child: Comments(_asked, _p),
            ),
            _Panel.queue => _PanelFrame(
              key: const ValueKey('queue'),
              title: _p.queueName.isEmpty ? 'Queue' : _p.queueName,
              count: '${_p.queueIndex + 1}/${_p.list.length}',
              onClose: _app.nav.closePanel,
              child: _Queue(_p),
            ),
            _Panel.chapters => _PanelFrame(
              key: const ValueKey('chapters'),
              title: 'Chapters',
              onClose: _app.nav.closePanel,
              child: _Chapters(i?.chapters ?? const [], _p),
            ),
            _Panel.transcript => _PanelFrame(
              key: const ValueKey('transcript'),
              title: 'Transcript',
              onClose: _app.nav.closePanel,
              child: _Transcript(_p),
            ),
          },
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About(this.v, this.i, {required this.onMore});
  final Video v;
  final WatchInfo? i;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final tag = RegExp(r'#[\p{L}\p{N}_]+', unicode: true).firstMatch(i?.description ?? '')?[0];
    return InkWell(
      onTap: onMore,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700, color: l.text),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Flexible(
                  child: Text(
                    [v.views, v.when, ?tag].where((s) => s.isNotEmpty).join('  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: l.soft),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '...more',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: l.text),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelLine extends StatelessWidget {
  const _ChannelLine(this.v, this.i);
  final Video v;
  final WatchInfo? i;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return InkWell(
      onTap: () => openChannel(context, v.channelId),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            Avatar(v.avatar, name: v.channel),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Named(
                      v.channel,
                      verified: v.verified,
                      artist: v.artist,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text((i?.subscribers ?? '').split(' ').first, style: TextStyle(fontSize: 12, color: l.soft)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (v.channelId != null)
              SubscribeButton(
                Channel(
                  id: v.channelId!,
                  name: v.channel,
                  avatar: v.avatar,
                  subscribers: i?.subscribers ?? '',
                  verified: v.verified,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions(this.v, this.i);
  final Video v;
  final WatchInfo? i;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final lib = app.library;
    final l = Look.of(context);
    return SizedBox(
      height: 52,
      child: ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final liked = lib.liked(v.id), not = lib.dislikes.contains(v.id);
          final kept = lib.isLater(v.id) || lib.lists.any((p) => p.videos.any((x) => x.id == v.id));
          return ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            children: [
              Material(
                color: l.chip,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    InkWell(
                      onTap: () {
                        lib.like(v, !liked);
                        if (!liked) context.say('Added to Liked videos');
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 12, 0),
                        child: Row(
                          children: [
                            Icon(liked ? Icons.thumb_up : Icons.thumb_up_outlined, size: 20, color: l.text),
                            const SizedBox(width: 8),
                            Text(
                              (i?.likes ?? '').isEmpty ? 'Like' : i!.likes,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: 22, child: VerticalDivider(width: 1, color: l.soft.withValues(alpha: 0.4))),
                    InkWell(
                      onTap: () => lib.dislike(v, !not),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Icon(not ? Icons.thumb_down : Icons.thumb_down_outlined, size: 20, color: l.text),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(icon: Icons.share_outlined, onTap: () => share(v.link), child: const Text('Share')),
              const SizedBox(width: 8),
              Pill(
                icon: kept ? Icons.bookmark : Icons.bookmark_border,
                onTap: () => saveTo(context, v),
                child: Text(kept ? 'Saved' : 'Save'),
              ),
              const SizedBox(width: 8),
              Pill(
                icon: Icons.picture_in_picture_alt,
                onTap: () async {
                  if (!await app.window.enterPip() && context.mounted) {
                    context.say('This phone doesn\'t allow picture-in-picture for MyTube');
                  }
                },
                child: const Text('Pop-up'),
              ),
              const SizedBox(width: 8),
              Pill(
                icon: Icons.open_in_browser,
                onTap: () =>
                    launchUrl(Uri.parse('https://m.youtube.com/watch?v=${v.id}'), mode: LaunchMode.inAppBrowserView),
                child: const Text('Browser'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CommentTeaser extends StatelessWidget {
  const _CommentTeaser(this.i, this.page, this.onTap);
  final WatchInfo i;
  final CommentPage? page;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final first = page?.comments.firstOrNull;
    if (i.commentsToken == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Text('Comments are turned off', style: TextStyle(fontSize: 13, color: l.soft)),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Material(
        color: l.card,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Comments',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: l.text),
                    ),
                    const SizedBox(width: 6),
                    Text(i.commentCount, style: TextStyle(fontSize: 13, color: l.soft)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Avatar(first?.avatar, size: 24, name: first?.author ?? ''),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        first?.text.replaceAll('\n', ' ') ?? '…',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, height: 1.35, color: l.text),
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

class _ChapterRow extends StatelessWidget {
  const _ChapterRow(this.all, this.p, this.onAll);
  final List<Chapter> all;
  final Player p;
  final VoidCallback onAll;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onAll,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Chapters',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: l.text),
                  ),
                ),
                Text('View all', style: TextStyle(fontSize: 13, color: l.link)),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: all.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => p.seek(all[i].start),
              child: SizedBox(
                width: 128,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: AspectRatio(aspectRatio: 16 / 9, child: Pic(all[i].thumb, cache: 360)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      all[i].title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, height: 1.25, color: l.text),
                    ),
                    Text(clockOf(all[i].start), style: TextStyle(fontSize: 12, color: l.link)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QueueBar extends StatelessWidget {
  const _QueueBar(this.p, this.onTap);
  final Player p;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final next = p.queueIndex + 1 < p.list.length ? p.list[p.queueIndex + 1] : null;
    return Material(
      color: l.card,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(
            children: [
              Icon(Icons.playlist_play, color: l.text),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      next == null ? 'End of playlist' : 'Next: ${next.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
                    ),
                    Text(
                      '${p.queueName.isEmpty ? 'Queue' : p.queueName} · ${p.queueIndex + 1}/${p.list.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: l.soft),
                    ),
                  ],
                ),
              ),
              Icon(Icons.keyboard_arrow_up, color: l.text),
            ],
          ),
        ),
      ),
    );
  }
}

/// A list over the page, under the video.
class _PanelFrame extends StatelessWidget {
  const _PanelFrame({super.key, required this.title, this.count = '', required this.onClose, required this.child});
  final String title, count;
  final bool Function() onClose;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Material(
      color: l.page,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (d) => (d.primaryVelocity ?? 0) > 200 ? onClose() : null,
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(color: l.line, borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: title),
                              TextSpan(
                                text: '  $count',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: l.soft),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
                        ),
                      ),
                      IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: l.line),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Text whose links, times and hashtags can be tapped.
class Linked extends StatefulWidget {
  const Linked(this.text, {super.key, required this.player, this.style, this.maxLines});
  final String text;
  final Player player;
  final TextStyle? style;
  final int? maxLines;
  @override
  State<Linked> createState() => _LinkedState();
}

class _LinkedState extends State<Linked> {
  static final _kinds = RegExp(r'https?://[^\s]+|#[\p{L}\p{N}_]+|\b(?:\d{1,2}:)?\d{1,2}:\d{2}\b', unicode: true);
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  void _tap(String s) {
    final app = context.app;
    final at = clock(s);
    if (at != null) {
      app.player.seek(at);
    } else if (s.startsWith('#')) {
      app.nav.push(SearchScreen(query: s));
    } else if (RegExp(r'^https?://((www|m)\.)?(youtube\.com|youtu\.be)/').hasMatch(s)) {
      app.window.onLink(s);
    } else if (Uri.tryParse(s) case final Uri u) {
      launchUrl(u, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final l = Look.of(context);
    final spans = <InlineSpan>[];
    var from = 0;
    for (final m in _kinds.allMatches(widget.text)) {
      if (m.start > from) spans.add(TextSpan(text: widget.text.substring(from, m.start)));
      final s = m[0]!;
      final tap = TapGestureRecognizer()..onTap = () => _tap(s);
      _taps.add(tap);
      spans.add(
        TextSpan(
          text: s,
          style: TextStyle(color: l.link),
          recognizer: tap,
        ),
      );
      from = m.end;
    }
    spans.add(TextSpan(text: widget.text.substring(from)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
      style: widget.style ?? TextStyle(fontSize: 14, height: 1.45, color: l.text),
    );
  }
}

class _Description extends StatelessWidget {
  const _Description(this.v, this.i, this.p, {required this.onTranscript});
  final Video v;
  final WatchInfo? i;
  final Player p;
  final VoidCallback onTranscript;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final i = this.i;
    if (i == null) return const Center(child: CircularProgressIndicator());
    final date = i.date.replaceFirst(RegExp(r'^(Premiered|Streamed live on|Started streaming on|Published on)\s*'), '');
    final day = date.split(', ');
    Widget fact(String big, String small) => Expanded(
      child: Column(
        children: [
          Text(
            big,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: l.text),
          ),
          const SizedBox(height: 2),
          Text(small, style: TextStyle(fontSize: 12, color: l.soft)),
        ],
      ),
    );
    final views = i.fullViews.split(' ');
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Text(
          v.title,
          style: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700, color: l.text),
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: () => openChannel(context, v.channelId),
          child: Row(
            children: [
              Avatar(v.avatar, size: 24, name: v.channel),
              const SizedBox(width: 10),
              Named(
                v.channel,
                verified: v.verified,
                artist: v.artist,
                style: TextStyle(fontSize: 14, color: l.text),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            fact(i.likes.isEmpty ? '–' : i.likes, 'Likes'),
            fact(views.first, views.length > 1 ? '${views[1][0].toUpperCase()}${views[1].substring(1)}' : 'Views'),
            fact(day.first, day.length > 1 ? day.last : ''),
          ],
        ),
        const SizedBox(height: 18),
        if (i.description.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: l.card, borderRadius: BorderRadius.circular(12)),
            child: Linked(i.description, player: p),
          ),
        if (p.playable?.captions.isNotEmpty ?? false) ...[
          const SizedBox(height: 20),
          Text(
            'Transcript',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: l.text),
          ),
          const SizedBox(height: 4),
          Text('Follow along using the transcript.', style: TextStyle(fontSize: 13, color: l.soft)),
          const SizedBox(height: 10),
          Pill(wide: true, onTap: onTranscript, child: const Text('Show transcript')),
        ],
      ],
    );
  }
}

class _Chapters extends StatelessWidget {
  const _Chapters(this.all, this.p);
  final List<Chapter> all;
  final Player p;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return ListView(
      children: [
        for (final c in all)
          InkWell(
            onTap: () => p.seek(c.start),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 128, height: 72, child: Pic(c.thumb, cache: 360)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.title, maxLines: 2, style: TextStyle(fontSize: 14, color: l.text)),
                        const SizedBox(height: 4),
                        Text(clockOf(c.start), style: TextStyle(fontSize: 12, color: l.link)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Transcript extends StatefulWidget {
  const _Transcript(this.p);
  final Player p;
  @override
  State<_Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<_Transcript> {
  late final Future<List<Cue>> _cues = () {
    final p = widget.p;
    if (p.cues.isNotEmpty) return Future.value(p.cues);
    final all = p.playable!.captions;
    return context.app.tube.captions(p.captionTrack ?? all.where((c) => !c.auto).firstOrNull ?? all.first);
  }();

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return FutureBuilder(
      future: _cues,
      builder: (context, s) {
        if (s.hasError) return Blank('${s.error}');
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return ListView.builder(
          itemCount: s.data!.length,
          itemBuilder: (_, i) {
            final c = s.data![i];
            return InkWell(
              onTap: () => widget.p.seek(c.start),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(clockOf(c.start), style: TextStyle(fontSize: 12, height: 1.6, color: l.link)),
                    ),
                    Expanded(
                      child: Text(
                        c.text.replaceAll('\n', ' '),
                        style: TextStyle(fontSize: 14, height: 1.4, color: l.text),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Queue extends StatelessWidget {
  const _Queue(this.p);
  final Player p;
  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: ScrollController(initialScrollOffset: (p.queueIndex * 102.0).clamp(0, double.infinity)),
    itemCount: p.list.length,
    itemBuilder: (_, i) => VideoRow(p.list[i], playing: i == p.queueIndex, onTap: () => p.playAt(i)),
  );
}

/// The comments of a video, and the replies to one of them.
class Comments extends StatefulWidget {
  const Comments(this.first, this.player, {super.key});
  final Future<CommentPage>? first;
  final Player player;
  @override
  State<Comments> createState() => _CommentsState();
}

class _CommentsState extends State<Comments> {
  final _all = <Comment>[];
  List<ChipLink> _sorts = const [];
  String? _next;
  int _sort = 0, _turn = 0;
  bool _loading = true;
  Object? _error;

  /// The comment whose replies are open.
  Comment? _of;
  final _replies = <Comment>[];
  String? _nextReplies;
  bool _loadingReplies = false;

  @override
  void initState() {
    super.initState();
    if (widget.first == null) {
      _loading = false;
    } else {
      _take(widget.first!, fresh: true);
    }
  }

  Future<void> _take(Future<CommentPage> f, {bool fresh = false}) async {
    final turn = ++_turn;
    setState(() {
      _loading = true;
      _error = null;
      if (fresh) _all.clear();
    });
    try {
      final p = await f;
      if (!mounted || turn != _turn) return;
      _all.addAll(p.comments);
      _next = p.next;
      if (p.sorts.isNotEmpty) _sorts = p.sorts;
    } catch (e) {
      if (!mounted || turn != _turn) return;
      _error = e;
    }
    setState(() => _loading = false);
  }

  void _more() {
    if (_loading || _next == null || _error != null) return;
    _take(context.app.tube.comments(_next!));
  }

  Future<void> _open(Comment c) async {
    setState(() {
      _of = c;
      _replies.clear();
      _nextReplies = c.repliesToken;
    });
    await _moreReplies();
  }

  Future<void> _moreReplies() async {
    final of = _of, token = _nextReplies;
    if (_loadingReplies || token == null) return;
    setState(() => _loadingReplies = true);
    try {
      final p = await context.app.tube.comments(token);
      if (!mounted || _of != of) return;
      _replies.addAll(p.comments);
      _nextReplies = p.next;
    } catch (e) {
      _nextReplies = null;
      if (mounted) context.say('$e');
    } finally {
      if (mounted) setState(() => _loadingReplies = false);
    }
  }

  static const _spin = Padding(
    padding: EdgeInsets.all(24),
    child: Center(child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 3))),
  );

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final under = MediaQuery.paddingOf(context).bottom;
    if (_of case final Comment of) {
      return Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back to comments',
                onPressed: () => setState(() => _of = null),
                icon: const Icon(Icons.arrow_back),
              ),
              Text(
                'Replies',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: l.text),
              ),
            ],
          ),
          Divider(height: 1, color: l.line),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.only(bottom: under),
              itemCount: _replies.length + 2,
              itemBuilder: (_, i) {
                if (i == 0) return ColoredBox(color: l.card, child: _CommentView(of, widget.player));
                if (i <= _replies.length) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: _CommentView(_replies[i - 1], widget.player),
                  );
                }
                if (_loadingReplies) return _spin;
                if (_nextReplies == null) return const SizedBox(height: 20);
                scheduleMicrotask(_moreReplies);
                return _spin;
              },
            ),
          ),
        ],
      );
    }
    if (_error != null && _all.isEmpty) {
      return Trouble('$_error', onRetry: () => _take(context.app.tube.comments(widget.player.info!.commentsToken!)));
    }
    return Column(
      children: [
        if (_sorts.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Chips([for (final s in _sorts) s.title], _sort, (n) {
              if (n == _sort) return;
              _sort = n;
              _take(context.app.tube.comments(_sorts[n].token), fresh: true);
            }),
          ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.only(bottom: under),
            itemCount: _all.length + 1,
            itemBuilder: (_, i) {
              if (i < _all.length) {
                if (i > _all.length - 5) scheduleMicrotask(_more);
                return _CommentView(_all[i], widget.player, onReplies: () => _open(_all[i]));
              }
              return _loading
                  ? _spin
                  : _all.isEmpty
                  ? const Center(child: Blank('No comments yet'))
                  : const SizedBox(height: 20);
            },
          ),
        ),
      ],
    );
  }
}

class _CommentView extends StatefulWidget {
  const _CommentView(this.c, this.player, {this.onReplies});
  final Comment c;
  final Player player;
  final VoidCallback? onReplies;
  @override
  State<_CommentView> createState() => _CommentViewState();
}

class _CommentViewState extends State<_CommentView> {
  bool _whole = false;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final c = widget.c;
    final long = '\n'.allMatches(c.text).length > 3 || c.text.length > 220;
    final small = TextStyle(fontSize: 12, color: l.soft);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Avatar(c.avatar, size: 26, name: c.author, onTap: () => openChannel(context, c.authorId)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (c.pinned)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(Icons.push_pin_outlined, size: 13, color: l.soft),
                        Text(' Pinned', style: small),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: c.creator ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1) : null,
                        decoration: c.creator
                            ? BoxDecoration(color: l.chip, borderRadius: BorderRadius.circular(9))
                            : null,
                        child: Named(
                          c.author,
                          verified: c.verified,
                          style: small.copyWith(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                    Text(' · ${c.when}', style: small),
                  ],
                ),
                const SizedBox(height: 4),
                Linked(
                  c.text,
                  player: widget.player,
                  maxLines: _whole || !long ? null : 4,
                  style: TextStyle(fontSize: 14, height: 1.4, color: l.text),
                ),
                if (long)
                  GestureDetector(
                    onTap: () => setState(() => _whole = !_whole),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _whole ? 'Show less' : 'Read more',
                        style: small.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.thumb_up_outlined, size: 16, color: l.text),
                    if (c.likes.isNotEmpty) Text('  ${c.likes}', style: small),
                    if (c.hearted) ...[const SizedBox(width: 20), const Icon(Icons.favorite, size: 15, color: red)],
                  ],
                ),
                if (c.replies > 0 && widget.onReplies != null)
                  InkWell(
                    onTap: widget.onReplies,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 12, 12, 4),
                      child: Text(
                        '${c.replies} ${c.replies == 1 ? 'reply' : 'replies'}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: l.link),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether a video is newer than a week, for the subscriptions' chips.
bool isNew(Video v, Duration within) => age(v.when) <= within;
