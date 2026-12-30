import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/feed.dart';
import 'package:mytube/data/library.dart';
import 'package:mytube/data/settings.dart';
import 'package:mytube/data/update.dart';
import 'package:mytube/player/player.dart';
import 'package:mytube/player/window.dart';
import 'package:mytube/ui/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands in for ExoPlayer: time goes by, and the picture is a plain one.
class FakeVideo extends VideoPlayerPlatform {
  final opened = <String>[];
  final chosen = <String?>[];
  final speeds = <double>[];
  int _next = 0;
  final _events = <int, StreamController<VideoEvent>>{};
  final _clock = <int, Stopwatch>{};
  final _from = <int, Duration>{};
  Duration length = const Duration(minutes: 3, seconds: 33);
  Size size = const Size(1920, 1080);

  /// Videos opened as these say they can't be played.
  bool Function(DataSource) broken = (_) => false;
  Widget Function()? picture;

  @override
  Future<void> init() async {}
  @override
  Future<void> dispose(int playerId) async {
    _clock.remove(playerId)?.stop();
    unawaited(_events.remove(playerId)?.close());
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _next++;
    opened.add(options.dataSource.uri ?? '');
    _clock[id] = Stopwatch();
    _from[id] = Duration.zero;
    final e = _events[id] = StreamController<VideoEvent>();
    if (broken(options.dataSource)) {
      e.addError(PlatformException(code: 'VideoError', message: 'broken'));
    } else {
      e.add(VideoEvent(eventType: VideoEventType.initialized, duration: length, size: size));
    }
    return id;
  }

  int get last => _next - 1;
  void finish(int id) => _events[id]!.add(VideoEvent(eventType: VideoEventType.completed));

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async {
    _clock[playerId]?.start();
    _events[playerId]?.add(VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: true));
  }

  @override
  Future<void> pause(int playerId) async {
    _clock[playerId]?.stop();
    _events[playerId]?.add(VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: false));
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async => speeds.add(speed);
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    _from[playerId] = position;
    _clock[playerId]?.reset();
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      (_from[playerId] ?? Duration.zero) + (_clock[playerId]?.elapsed ?? Duration.zero);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setAllowBackgroundPlayback(bool allowBackgroundPlayback) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      picture?.call() ?? const ColoredBox(color: Color(0xFF335577), child: SizedBox.expand());
  @override
  Widget buildView(int playerId) => buildViewWithOptions(VideoViewOptions(playerId: playerId));
  @override
  bool isVideoTrackSupportAvailable() => true;
  @override
  bool isAudioTrackSupportAvailable() => true;
  @override
  Future<List<VideoAudioTrack>> getAudioTracks(int playerId) async => const [];
  @override
  Future<List<VideoTrack>> getVideoTracks(int playerId) async => [
    for (final (i, (w, h, c)) in const [
      (3840, 2160, 'vp9'),
      (1920, 1080, 'vp9'),
      (1280, 720, 'vp9'),
      (640, 360, 'vp9'),
      (1920, 1080, 'avc1.640028'),
      (1280, 720, 'avc1.4d401f'),
    ].indexed)
      VideoTrack(id: '0_$i', isSelected: i == 1, width: w, height: h, frameRate: 25, codec: c),
  ];
  @override
  Future<void> selectVideoTrack(int playerId, VideoTrack? track) async => chosen.add(track?.id);
}

/// The network outside the test's own clock, which would hold every piece of an answer up.
class OutsideClient extends http.BaseClient {
  final _in = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Zone.root.run(() async {
    final r = await _in.send(request);
    final all = await r.stream.toBytes();
    return http.StreamedResponse(Stream.value(all), r.statusCode, headers: r.headers, request: request);
  });
}

/// The fonts a phone has, so that pictures of screens show words.
Future<void> loadFonts() async {
  final dir = '${File(Platform.resolvedExecutable).parent.parent.parent.path}/artifacts/material_fonts';
  final root = Directory(dir).existsSync()
      ? dir
      : '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  ByteData read(String f) => ByteData.sublistView(File(f).readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(Future.value(read('$root/Roboto-$w.ttf')));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(Future.value(read('$root/MaterialIcons-Regular.otf')))).load();
}

void mockPhone() {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final folder = Directory.systemTemp.createTempSync('mytube').path;
  m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => folder);
  m.setMockMethodCallHandler(const MethodChannel('mytube/window'), (_) async => null);
  m.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (_) async => const StandardMessageCodec().encodeMessage([null]),
  );
}

typedef Made = ({
  App Function(Widget) app,
  Player player,
  Library library,
  Nav nav,
  FakeVideo video,
  Settings settings,
});

Future<Made> make({Tube? tube, Library? library, Updater? updater, Map<String, Object> settings = const {}}) async {
  SharedPreferences.setMockInitialValues(settings);
  mockPhone();
  final video = FakeVideo();
  VideoPlayerPlatform.instance = video;
  final prefs = await SharedPreferences.getInstance();
  final s = Settings(prefs);
  final lib = library ?? Library(null);
  final t = tube ?? Tube();
  final w = PhoneWindow();
  final p = Player(t, lib, s, w);
  final nav = Nav();
  return (
    app: (Widget child) => App(
      tube: t,
      library: lib,
      settings: s,
      player: p,
      window: w,
      subs: SubscriptionFeed(t, lib),
      nav: nav,
      updater:
          updater ??
          Updater(() async => Directory.systemTemp, client: MockClient((_) async => http.Response('[]', 200))),
      child: child,
    ),
    player: p,
    library: lib,
    nav: nav,
    video: video,
    settings: s,
  );
}
