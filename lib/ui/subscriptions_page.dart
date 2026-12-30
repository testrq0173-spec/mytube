import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/parse.dart' show age;
import 'app.dart';
import 'common.dart';
import 'home_page.dart';
import 'look.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});
  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  late final _app = context.app;
  static const _chips = ['All', 'Today', 'Videos', 'Shorts', 'Live', 'Continue watching', 'Unwatched'];
  int _chip = 0;
  bool _loading = false;
  Object? _error;
  int _count = 0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _app.subs.addListener(_draw);
    _app.library.addListener(_changed);
    _app.nav.again.addListener(_again);
    _count = _app.library.subscriptions.length;
    _load();
  }

  @override
  void dispose() {
    _app.subs.removeListener(_draw);
    _app.library.removeListener(_changed);
    _app.nav.again.removeListener(_again);
    _scroll.dispose();
    super.dispose();
  }

  void _draw() {
    if (mounted) setState(() {});
  }

  void _changed() {
    final n = _app.library.subscriptions.length;
    if (n > _count) _load();
    _count = n;
    _draw();
  }

  void _again() {
    if (_app.nav.tab != 2 || !_scroll.hasClients) return;
    _scroll.offset > 10
        ? _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic)
        : _load(again: true);
  }

  Future<void> _load({bool again = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _app.subs.load(again: again);
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Video> _pick(List<Video> all) => switch (_chips[_chip]) {
    'Today' => all.where((v) => age(v.when) < const Duration(days: 1) || v.live).toList(),
    'Videos' => all.where((v) => !v.short).toList(),
    'Shorts' => all.where((v) => v.short).toList(),
    'Live' => all.where((v) => v.live).toList(),
    'Continue watching' => all.where((v) {
      final p = _app.library.partOf(v.id);
      return p > 0.02 && p < 0.95;
    }).toList(),
    'Unwatched' => all.where((v) => !v.short && _app.library.seen(v.id) == null).toList(),
    _ => all,
  };

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final channels = _app.library.subscriptions;
    final all = _app.subs.videos;
    final picked = _pick(all);
    final shorts = _chip == 0 ? picked.where((v) => v.short).take(16).toList() : const <Video>[];
    final videos = _chip == 0 ? picked.where((v) => !v.short).toList() : picked;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          edgeOffset: 48,
          color: l.text,
          backgroundColor: l.sheet,
          onRefresh: () => _load(again: true),
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              const TopBar(),
              if (channels.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Blank(
                          'Don\'t miss new videos',
                          about:
                              'Subscribe to channels and their new videos show up here. It\'s all kept on this phone.',
                          icon: Icons.subscriptions_outlined,
                        ),
                        Pill(onTap: () => _app.nav.go(0), child: const Text('Find channels')),
                      ],
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(child: _Channels(channels, all)),
                SliverToBoxAdapter(child: Chips(_chips, _chip, (i) => setState(() => _chip = i))),
                if (all.isEmpty && _loading)
                  SliverList.builder(itemCount: 3, itemBuilder: (_, _) => const GhostCard())
                else if (all.isEmpty && _error != null)
                  SliverFillRemaining(hasScrollBody: false, child: Trouble('$_error', onRetry: _load))
                else if (picked.isEmpty)
                  const SliverFillRemaining(hasScrollBody: false, child: Center(child: Blank('No videos here')))
                else if (_chips[_chip] == 'Shorts')
                  SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 0.6,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: picked.length,
                    itemBuilder: (_, i) => ShortCard(picked[i], picked),
                  )
                else ...[
                  if (videos.isNotEmpty) SliverToBoxAdapter(child: VideoCard(videos.first)),
                  if (shorts.isNotEmpty) SliverToBoxAdapter(child: ShortsShelf(Shelf('Shorts', shorts))),
                  SliverList.builder(
                    itemCount: videos.isEmpty ? 0 : videos.length - 1,
                    itemBuilder: (_, i) => VideoCard(videos[i + 1]),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 90)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The round pictures of the channels, with a dot on those with something new.
class _Channels extends StatelessWidget {
  const _Channels(this.all, this.videos);
  final List<Channel> all;
  final List<Video> videos;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final lib = context.app.library;
    final fresh = {
      for (final v in videos)
        if (age(v.when) < const Duration(days: 2) && lib.seen(v.id) == null) v.channelId,
    };
    return SizedBox(
      height: 98,
      child: Row(
        children: [
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 6),
              itemCount: all.length,
              itemBuilder: (_, i) {
                final c = all[i];
                return InkWell(
                  onTap: () => openChannel(context, c.id),
                  child: SizedBox(
                    width: 74,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Avatar(c.avatar, size: 56, name: c.name),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: l.soft),
                              ),
                            ),
                            if (fresh.contains(c.id))
                              Padding(
                                padding: const EdgeInsets.only(left: 3),
                                child: Icon(Icons.circle, size: 5, color: l.link),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          TextButton(onPressed: () => context.app.nav.push(const AllChannelsScreen()), child: const Text('All')),
        ],
      ),
    );
  }
}

class AllChannelsScreen extends StatefulWidget {
  const AllChannelsScreen({super.key});
  @override
  State<AllChannelsScreen> createState() => _AllChannelsScreenState();
}

class _AllChannelsScreenState extends State<AllChannelsScreen> {
  bool _byName = false;
  @override
  Widget build(BuildContext context) {
    final lib = context.app.library;
    final l = Look.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('All subscriptions')),
      body: ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final all = [...lib.subscriptions];
          if (_byName) all.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          return ListView(
            children: [
              Chips(const ['Newest first', 'A-Z'], _byName ? 1 : 0, (i) => setState(() => _byName = i == 1)),
              for (final c in all)
                InkWell(
                  onTap: () => openChannel(context, c.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        Avatar(c.avatar, size: 48, name: c.name),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Named(
                            c.name,
                            verified: c.verified,
                            style: TextStyle(fontSize: 15, color: l.text),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SubscribeButton(c),
                      ],
                    ),
                  ),
                ),
              if (all.isEmpty) const Blank('No subscriptions yet'),
            ],
          );
        },
      ),
    );
  }
}

/// Behind the bell: what the channels subscribed to put up in the last week.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key});
  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  late Future<List<Video>> _all = context.app.subs.load();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New videos')),
    body: FutureBuilder(
      future: _all,
      builder: (context, s) {
        if (s.hasError) {
          return Trouble('${s.error}', onRetry: () => setState(() => _all = context.app.subs.load(again: true)));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final fresh = s.data!.where((v) => !v.short && age(v.when) < const Duration(days: 8)).toList();
        if (fresh.isEmpty) {
          return const Center(
            child: Blank(
              'Nothing new',
              about: 'New videos from the channels you subscribe to show up here.',
              icon: Icons.notifications_none,
            ),
          );
        }
        return ListView(children: [for (final v in fresh) VideoRow(v), const SizedBox(height: 90)]);
      },
    ),
  );
}
