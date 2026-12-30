import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's side of things: picture-in-picture, links opened with the app, speech.
class PhoneWindow {
  PhoneWindow() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pip':
          inPip.value = call.arguments == true;
        case 'toggle':
          onToggle();
        case 'link':
          onLink('${call.arguments}');
        case 'upright':
          onUpright();
      }
    });
  }

  static const _channel = MethodChannel('mytube/window');
  final inPip = ValueNotifier(false);
  void Function() onToggle = () {};
  void Function(String url) onLink = (_) {};

  /// The phone is held upright again.
  void Function() onUpright = () {};

  Future<T?> _ask<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null; // In tests.
    } on PlatformException catch (e) {
      debugPrint('$method: $e');
      return null;
    }
  }

  /// Whether leaving the app now makes the video a small window, and its shape.
  void pip({required bool auto, required bool playing, required double aspect}) =>
      _ask<void>('pip', {'auto': auto, 'playing': playing, 'aspect': aspect});

  Future<bool> enterPip() async => await _ask<bool>('enterPip') ?? false;

  /// The link the app was opened with.
  Future<String?> firstLink() => _ask<String>('firstLink');

  /// What was said to the phone's speech recognition, null when nothing or there's none.
  Future<String?> listen() => _ask<String>('listen');
}
