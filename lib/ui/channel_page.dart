import 'package:flutter/material.dart' hide Page;

import '../data/models.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'search_page.dart';

class ChannelScreen extends StatefulWidget {
  const ChannelScreen(this.id, {super.key});
  final String id;
  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  late Future<ChannelPage> _page = context.app.tube.channel(widget.id);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _page,
    builder: (context, s) {
      if (s.hasData) return _Channel(s.data!);
      return Scaffold(
        appBar: AppBar(),
        body: s.hasError
            ? Trouble('${s.error}', onRetry: () => setState(() => _page = context.app.tube.channel(widget.id)))
            : const Center(child: CircularProgressIndicator()),
      );
    },
  );
}

class _Channel extends StatelessWidget {
  const _Channel(this.p);
  final ChannelPage p;

  /// The tabs whose contents can be shown here.
  static const _known = {'Home', 'Videos', 'Shorts', 'Live', 'Podcasts', 'Shows', 'Playlists', 'Releases', 'Posts'};

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final c = p.channel;
    final tabs = [
      for (final t in p.tabs)
        if (_known.contains(t.$1)) t,
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(c.name),
          actions: [
            IconButton(
              tooltip: 'Search',
              onPressed: () => context.app.nav.push(const SearchScreen()),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: 'More',
              onPressed: () => showSheet<void>(
                context,
                (_) => [
                  SheetRow(
                    Icons.share_outlined,
                    'Share',
                    () => share('https://youtube.com/${c.handle.isEmpty ? 'channel/${c.id}' : c.handle}'),
                  ),
                  SheetRow(Icons.block, 'Don\'t recommend channel', () {
                    context.app.library.hideChannel(c.id);
                    context.say('We won\'t recommend videos from this channel');
                  }),
                ],
              ),
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ),
        body: NestedScrollView(
          headerSliverBuilder: (_, _) => [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (p.banner != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(aspectRatio: 6.2, child: Pic(p.banner, cache: 1080)),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Avatar(c.avatar, size: 72, name: c.name),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Named(
                                c.name,
                                verified: c.verified,
                                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: l.text),
                              ),
                              const SizedBox(height: 3),
                              if (c.handle.isNotEmpty)
                                Text(
                                  c.handle,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: l.text),
                                ),
                              const SizedBox(height: 3),
                              Text(
                                [c.subscribers, p.videoCount].where((s) => s.isNotEmpty).join(' · '),
                                style: TextStyle(fontSize: 12, color: l.soft),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.about.isNotEmpty)
                    InkWell(
                      onTap: () => showSheet<void>(
                        context,
                        title: c.name,
                        (_) => [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: SelectableText(c.about, style: TextStyle(fontSize: 14, height: 1.45, color: l.text)),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                c.about.replaceAll('\n', ' '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: l.soft),
                              ),
                            ),
                            Text(
                              ' ...more',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: l.text),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: SubscribeButton(c, wide: true)),
                ],
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _Tabs(
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final t in tabs) Tab(text: t.$1)],
                ),
                l.page,
              ),
            ),
          ],
          body: TabBarView(children: [for (final t in tabs) _TabPage(p, t.$1, t.$2)]),
        ),
      ),
    );
  }
}

class _Tabs extends SliverPersistentHeaderDelegate {
  const _Tabs(this.bar, this.color);
  final TabBar bar;
  final Color color;
  @override
  double get minExtent => bar.preferredSize.height;
  @override
  double get maxExtent => bar.preferredSize.height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => ColoredBox(color: color, child: bar);
  @override
  bool shouldRebuild(_Tabs old) => old.color != color || old.bar.tabs.length != bar.tabs.length;
}

class _TabPage extends StatefulWidget {
  const _TabPage(this.p, this.name, this.params);
  final ChannelPage p;
  final String name, params;
  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage> with AutomaticKeepAliveClientMixin {
  List<ChipLink> _chips = const [];
  int _chip = 0;

  /// The token of the chip that's chosen, for its first page.
  String? _from;

  late final _pager = Pager((token) async {
    final tube = context.app.tube;
    if (token == null && _from == null && widget.name == 'Home') return _named(widget.p.home);
    if (token == null && _from == null) {
      final (page, chips) = await tube.channelTab(widget.p.channel.id, widget.params);
      if (mounted) setState(() => _chips = chips);
      return _named(page);
    }
    return _named(await tube.more(token ?? _from!));
  });

  /// A channel's own lists leave its name out, which the watch page and history want.
  Page _named(Page p) {
    final c = widget.p.channel;
    Item name(Item i) => switch (i) {
      final Video v when v.channelId == null || v.channelId == c.id => v.copyWith(
        channel: c.name,
        channelId: c.id,
        avatar: c.avatar,
        verified: c.verified,
      ),
      final Shelf s => Shelf(s.title, s.items.map(name).toList(), playlist: s.playlist),
      _ => i,
    };
    return Page(p.items.map(name).toList(), p.next);
  }

  @override
  bool get wantKeepAlive => true;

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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return CustomScrollView(
      key: PageStorageKey(widget.name),
      slivers: [
        if (_chips.length > 1)
          SliverToBoxAdapter(
            child: Chips([for (final c in _chips) c.title], _chip, (i) {
              setState(() => _chip = i);
              _from = _chips[i].token;
              _pager.items.clear();
              _pager.start();
            }),
          ),
        PagerSliver(_pager, rows: widget.name != 'Home', empty: 'This channel has nothing here'),
      ],
    );
  }
}
