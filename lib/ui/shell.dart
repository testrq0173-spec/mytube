import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/update.dart';
import 'app.dart';
import 'channel_page.dart';
import 'home_page.dart';
import 'look.dart';
import 'player_layer.dart';
import 'playlist_page.dart';
import 'shorts_page.dart';
import 'subscriptions_page.dart';
import 'update_dialog.dart';
import 'you_page.dart';

/// The four tabs, the bar under them, and the player over them.
class Shell extends StatefulWidget {
  const Shell({super.key});
  static const bar = 50.0;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late final _app = context.app;
  final _built = {0};

  /// How far the watch page is open, 0 to 1.
  final _open = ValueNotifier(0.0);

  @override
  void initState() {
    super.initState();
    _app.nav.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    _app.updater.addListener(_offer);
    if (_app.settings.autoUpdate) unawaited(_app.updater.auto());
    _app.window.onLink = _link;
    unawaited(_app.window.firstLink().then((l) => l == null || !mounted ? null : _link(l)));
  }

  @override
  void dispose() {
    _app.nav.removeListener(_changed);
    _app.updater.removeListener(_offer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_app.settings.autoUpdate) return;
    if (state == AppLifecycleState.resumed) unawaited(_app.updater.auto());
    // Installing closes the app, so never while something plays.
    if (state == AppLifecycleState.paused && !_app.player.playing) unawaited(_app.updater.installQuietly());
  }

  /// The version already spoken of, which isn't again until the app is started anew.
  String? _offered;

  /// Speaks of a new version once, and not over a video or while it's still being looked at.
  void _offer() {
    final u = _app.updater;
    final v = u.release?.version;
    if (v == null || v == _offered || _app.nav.expanded || !_app.settings.autoUpdate) return;
    if (u.state != UpdateState.ready && u.state != UpdateState.found) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // One that's found may be downloading by now, and is spoken of when that's done.
      final now = u.state == UpdateState.ready || u.state == UpdateState.found;
      if (!mounted || !now || v == _offered || _app.nav.expanded || _busy) return;
      _offered = v;
      unawaited(showUpdate(context));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// A dialog or page is over the tabs already.
  bool get _busy => ModalRoute.of(context)?.isCurrent == false;

  void _changed() {
    setState(() => _built.add(_app.nav.tab));
    _offer();
  }

  /// A link of YouTube's, opened with this app or shared to it.
  void _link(String said) {
    final url = RegExp(r'https?://\S+').firstMatch(said)?[0];
    final u = url == null ? null : Uri.tryParse(url);
    if (u == null) return;
    final path = u.pathSegments.where((s) => s.isNotEmpty).toList();
    final list = u.queryParameters['list'];
    final short = u.host == 'youtu.be';
    final id =
        u.queryParameters['v'] ??
        (short || const {'live', 'embed', 'v', 'shorts'}.contains(path.firstOrNull) ? path.lastOrNull : null);
    final at = RegExp(r'^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$').firstMatch(u.queryParameters['t'] ?? '');
    int part(int i) => int.tryParse(at?[i] ?? '') ?? 0;
    final from = Duration(hours: part(1), minutes: part(2), seconds: part(3));
    if (id != null && path.firstOrNull == 'shorts') {
      _app.nav.push(
        ShortsScreen(
          start: [Video(id: id, title: '', short: true)],
        ),
      );
    } else if (id != null) {
      context.watch(
        Video(id: id, title: ''),
        mix: list,
        list: list == null ? null : const [],
        from: from == Duration.zero ? null : from,
      );
    } else if (list != null) {
      _app.nav.push(PlaylistScreen(Playlist(id: list, title: '')));
    } else if (path.firstOrNull == 'channel' && path.length > 1) {
      _app.nav.push(ChannelScreen(path[1]));
    } else if (path.firstOrNull?.startsWith('@') ?? false) {
      _app.nav.push(ChannelScreen(path.first));
    } else {
      context.say('This link can\'t be opened here');
    }
  }

  void _back() {
    final nav = _app.nav;
    if (_app.player.locked) return;
    if (nav.full) return nav.setFull(false);
    if (nav.expanded) {
      if (!nav.closePanel()) nav.expand(false);
      return;
    }
    final here = nav.keys[nav.tab].currentState;
    if (here != null && here.canPop()) {
      here.pop();
    } else if (nav.tab != 0) {
      nav.go(0);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final nav = _app.nav;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) => did ? null : _back(),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(
              bottom: Shell.bar + MediaQuery.paddingOf(context).bottom,
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: IndexedStack(
                  index: nav.tab,
                  children: [
                    for (var i = 0; i < 4; i++)
                      if (_built.contains(i))
                        TabShown(
                          shown: nav.tab == i && !nav.expanded,
                          child: Navigator(
                            key: nav.keys[i],
                            onGenerateRoute: (_) => MaterialPageRoute<void>(
                              builder: (_) => switch (i) {
                                0 => const HomeScreen(),
                                1 => const ShortsScreen(),
                                2 => const SubscriptionsScreen(),
                                _ => const YouScreen(),
                              },
                            ),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
            Positioned.fill(child: PlayerLayer(open: _open)),
            Positioned(left: 0, right: 0, bottom: 0, child: _Bar(_open, nav.tab, nav.go)),
          ],
        ),
      ),
    );
  }
}

/// Tells the pages of a tab whether they're in view, so that Shorts stop when they're not.
class TabShown extends InheritedWidget {
  const TabShown({super.key, required this.shown, required super.child});
  final bool shown;
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TabShown>()?.shown ?? true;
  @override
  bool updateShouldNotify(TabShown old) => old.shown != shown;
}

class _Bar extends StatelessWidget {
  const _Bar(this.open, this.tab, this.onTap);
  final ValueNotifier<double> open;
  final int tab;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    // The Shorts tab is dark in both themes, and so is its bar.
    final l = tab == 1 ? Look.dark : Look.of(context);
    final under = MediaQuery.paddingOf(context).bottom;
    Widget one(int i, String name, Widget icon) => Expanded(
      child: InkResponse(
        onTap: () => onTap(i),
        radius: 40,
        child: Semantics(
          selected: i == tab,
          button: true,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              const SizedBox(height: 3),
              Text(name, style: TextStyle(fontSize: 10, height: 1.2, color: l.text)),
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder(
      valueListenable: open,
      builder: (_, t, child) => FractionalTranslation(translation: Offset(0, t), child: child),
      child: Material(
        color: l.page,
        child: Container(
          height: Shell.bar + under,
          padding: EdgeInsets.only(bottom: under),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: l.line, width: 0.6)),
          ),
          child: Row(
            children: [
              one(0, 'Home', Icon(tab == 0 ? Icons.home_filled : Icons.home_outlined, size: 25, color: l.text)),
              one(
                1,
                'Shorts',
                Theme(
                  data: themeOf(l == Look.dark ? Brightness.dark : Brightness.light),
                  child: ShortsIcon(filled: tab == 1, size: 25, color: l.text),
                ),
              ),
              one(
                2,
                'Subscriptions',
                Icon(tab == 2 ? Icons.subscriptions : Icons.subscriptions_outlined, size: 24, color: l.text),
              ),
              one(
                3,
                'You',
                Icon(tab == 3 ? Icons.account_circle : Icons.account_circle_outlined, size: 25, color: l.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
