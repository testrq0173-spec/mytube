import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/feed.dart';
import '../data/library.dart';
import '../data/models.dart';
import '../data/settings.dart';
import '../data/update.dart';
import '../player/player.dart';
import '../player/window.dart';
import 'look.dart';
import 'shell.dart';

/// What every screen needs.
class App extends InheritedWidget {
  const App({
    super.key,
    required this.tube,
    required this.library,
    required this.settings,
    required this.player,
    required this.window,
    required this.subs,
    required this.nav,
    required this.updater,
    required super.child,
  });
  final Tube tube;
  final Library library;
  final Settings settings;
  final Player player;
  final PhoneWindow window;
  final SubscriptionFeed subs;
  final Nav nav;
  final Updater updater;

  static App of(BuildContext context) => context.getInheritedWidgetOfExactType<App>()!;

  @override
  bool updateShouldNotify(App old) => false;
}

/// Where the viewer is, and how to get elsewhere from anywhere.
class Nav extends ChangeNotifier {
  final keys = [for (var i = 0; i < 4; i++) GlobalKey<NavigatorState>()];
  int tab = 0;

  /// The watch page is open, rather than the mini player.
  bool expanded = false;

  /// Goes up when the tab that's open is tapped again.
  final again = ValueNotifier(0);

  /// The video fills the screen.
  bool full = false;

  /// Closes what's open on the watch page; false when nothing is.
  bool Function() closePanel = () => false;

  void go(int to) {
    if (to == tab && !expanded) {
      final n = keys[to].currentState;
      n != null && n.canPop() ? n.popUntil((r) => r.isFirst) : again.value++;
    }
    tab = to;
    expanded = false;
    notifyListeners();
  }

  void expand(bool on) {
    if (expanded == on) return;
    expanded = on;
    notifyListeners();
  }

  void setFull(bool on) {
    if (full == on) return;
    full = on;
    notifyListeners();
  }

  /// Opens a page in the tab that's shown, with the video made small.
  void push(Widget page) {
    if (full) full = false;
    expand(false);
    keys[tab].currentState?.push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

extension Go on BuildContext {
  App get app => App.of(this);

  /// Opens the watch page with [v].
  void watch(Video v, {List<Video>? list, String name = '', String? mix, Duration? from}) {
    app.nav.expand(true);
    app.player.open(v, list: list, name: name, mix: mix, from: from);
  }

  /// One line at the bottom of the screen.
  void say(String message, {String? action, VoidCallback? onAction}) {
    final l = Look.of(this);
    ScaffoldMessenger.of(this)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: TextStyle(color: l.page, fontSize: 14)),
          backgroundColor: l.text,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(8, 0, 8, 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          duration: const Duration(seconds: 3),
          persist: false,
          action: action == null
              ? null
              : SnackBarAction(
                  label: action,
                  textColor: l == Look.dark ? Look.light.link : Look.dark.link,
                  onPressed: onAction!,
                ),
        ),
      );
  }
}

class MyTubeApp extends StatelessWidget {
  const MyTubeApp({super.key, required this.make});

  /// Puts the services around the app.
  final App Function(Widget child) make;

  @override
  Widget build(BuildContext context) => make(
    Builder(
      builder: (context) {
        final s = context.app.settings;
        return ListenableBuilder(
          listenable: s,
          builder: (context, _) => MaterialApp(
            title: 'MyTube',
            debugShowCheckedModeBanner: false,
            theme: themeOf(Brightness.light),
            darkTheme: themeOf(Brightness.dark),
            themeMode: s.theme,
            themeAnimationDuration: Duration.zero,
            home: const Shell(),
          ),
        );
      },
    ),
  );
}
