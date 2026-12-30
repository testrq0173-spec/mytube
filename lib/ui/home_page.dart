import 'package:flutter/material.dart' hide Page;

import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../data/feed.dart';
import '../data/models.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';
import 'search_page.dart';
import 'subscriptions_page.dart';

/// The bar with the app's name that goes away on the way down and comes back on the way up.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.title, this.bottom, this.bottomHeight = 48, this.settings = false, this.onSettings});
  final String? title;
  final Widget? bottom;
  final double bottomHeight;
  final bool settings;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return SliverAppBar(
      floating: true,
      snap: true,
      automaticallyImplyLeading: false,
      toolbarHeight: 48,
      titleSpacing: 12,
      title: title != null
          ? Text(
              title!,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: l.text),
            )
          : Row(
              children: [
                const Sign(),
                const SizedBox(width: 7),
                Text(
                  'MyTube',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: l.text),
                ),
              ],
            ),
      actions: [
        IconButton(
          tooltip: 'New from your subscriptions',
          onPressed: () => context.app.nav.push(const NewsScreen()),
          icon: const Icon(Icons.notifications_none, size: 25),
        ),
        IconButton(
          tooltip: 'Search',
          onPressed: () => context.app.nav.push(const SearchScreen()),
          icon: const Icon(Icons.search, size: 26),
        ),
        if (settings)
          IconButton(tooltip: 'Settings', onPressed: onSettings, icon: const Icon(Icons.settings_outlined, size: 24)),
        const SizedBox(width: 4),
      ],
      bottom: bottom == null ? null : PreferredSize(preferredSize: Size.fromHeight(bottomHeight), child: bottom!),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final _app = context.app;
  late final _feed = HomeFeed(_app.tube, _app.library, _app.subs);
  late final _pager = Pager((token) async {
    if (token == null) {
      _at = DateTime.now();
      _feed.restart(_topic);
      _topics.value = _feed.topics;
    }
    final items = await _feed.more();
    return Page(items, items.isEmpty ? null : 'more');
  });
  final _scroll = ScrollController();
  String _topic = 'All';
  late final _topics = ValueNotifier(_feed.topics);
  DateTime _at = DateTime.now();

  /// Come back to after a while, it has new videos, unless the viewer is in the middle of it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _topic != 'All' || _app.nav.expanded) return;
    final top = !_scroll.hasClients || _scroll.offset < 10;
    if (top && DateTime.now().difference(_at) > const Duration(minutes: 30)) _pager.start();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pager.start();
    _app.nav.again.addListener(_again);
    _region = _app.settings.region;
    _app.settings.addListener(_settings);
  }

  late String _region;
  void _settings() {
    if (_app.settings.region == _region) return;
    _region = _app.settings.region;
    _pager.items.clear();
    _pager.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _app.nav.again.removeListener(_again);
    _app.settings.removeListener(_settings);
    _pager.dispose();
    _topics.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The tab was tapped again: up to the top, and there, new videos.
  void _again() {
    if (_app.nav.tab != 0 || !_scroll.hasClients) return;
    if (_scroll.offset > 10) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    } else {
      _pager.start();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: RefreshIndicator(
        edgeOffset: 96,
        color: Look.of(context).text,
        backgroundColor: Look.of(context).sheet,
        onRefresh: _pager.start,
        child: CustomScrollView(
          controller: _scroll,
          scrollCacheExtent: const ScrollCacheExtent.pixels(900),
          slivers: [
            TopBar(
              bottom: Align(
                alignment: Alignment.centerLeft,
                child: ValueListenableBuilder(
                  valueListenable: _topics,
                  builder: (_, topics, _) => Chips(topics, topics.indexOf(_topic), (i) {
                    setState(() => _topic = topics[i]);
                    _pager.items.clear();
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    _pager.start();
                  }),
                ),
              ),
            ),
            PagerSliver(_pager, home: true, empty: 'Nothing here yet'),
          ],
        ),
      ),
    ),
  );
}
