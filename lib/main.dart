import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/api.dart';
import 'data/feed.dart';
import 'data/library.dart';
import 'data/settings.dart';
import 'data/update.dart';
import 'player/player.dart';
import 'player/window.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(prefs, region: PlatformDispatcher.instance.locale.countryCode ?? 'IN');
  final library = Library(File('${(await getApplicationSupportDirectory()).path}/library.json'));
  final tube = Tube(region: settings.region, prefs: prefs)..restricted = settings.restricted;
  final window = PhoneWindow();
  final player = await AudioService.init(
    builder: () => Player(tube, library, settings, window),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.mytube.mytube.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationIcon: 'drawable/ic_play',
      androidNotificationOngoing: true,
    ),
  );
  final subs = SubscriptionFeed(tube, library);
  final nav = Nav();
  final updater = Updater(getApplicationCacheDirectory);
  runApp(
    MyTubeApp(
      make: (child) => App(
        tube: tube,
        library: library,
        settings: settings,
        player: player,
        window: window,
        subs: subs,
        nav: nav,
        updater: updater,
        child: child,
      ),
    ),
  );
}
