import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Settings extends ChangeNotifier {
  Settings(this.prefs, {this._region = 'IN'});
  final SharedPreferences prefs;
  final String _region;

  T _get<T>(String key, T or) => prefs.get('set_$key') is T ? prefs.get('set_$key') as T : or;
  void _set(String key, Object v) {
    switch (v) {
      case final bool b:
        prefs.setBool('set_$key', b);
      case final int i:
        prefs.setInt('set_$key', i);
      case final double d:
        prefs.setDouble('set_$key', d);
      default:
        prefs.setString('set_$key', '$v');
    }
    notifyListeners();
  }

  ThemeMode get theme => ThemeMode.values.byName(_get('theme', 'system'));
  set theme(ThemeMode v) => _set('theme', v.name);

  static const regions = {
    'IN': 'India', 'US': 'United States', 'GB': 'United Kingdom', 'CA': 'Canada', 'AU': 'Australia', 'DE': 'Germany',
    'FR': 'France', 'ES': 'Spain', 'IT': 'Italy', 'BR': 'Brazil', 'MX': 'Mexico', 'JP': 'Japan', 'KR': 'South Korea',
    'ID': 'Indonesia', 'PK': 'Pakistan', 'BD': 'Bangladesh', 'NP': 'Nepal', 'AE': 'United Arab Emirates', //
  };
  String get region => _get('region', regions.containsKey(_region) ? _region : 'IN');
  set region(String v) => _set('region', v);

  /// The highest quality to start with, in lines; 0 leaves it to the player.
  int get wifiQuality => _get('wifiQuality', 0);
  set wifiQuality(int v) => _set('wifiQuality', v);

  bool get autoplay => _get('autoplay', true);
  set autoplay(bool v) => _set('autoplay', v);

  /// Looks for new versions of the app by itself.
  bool get autoUpdate => _get('autoUpdate', true);
  set autoUpdate(bool v) => _set('autoUpdate', v);
  bool get background => _get('background', true);
  set background(bool v) => _set('background', v);
  bool get pip => _get('pip', true);
  set pip(bool v) => _set('pip', v);
  bool get captions => _get('captions', false);
  set captions(bool v) => _set('captions', v);
  bool get restricted => _get('restricted', false);
  set restricted(bool v) => _set('restricted', v);
  bool get pauseHistory => _get('pauseHistory', false);
  set pauseHistory(bool v) => _set('pauseHistory', v);
  bool get pauseSearches => _get('pauseSearches', false);
  set pauseSearches(bool v) => _set('pauseSearches', v);

  /// The older mini player, a bar as wide as the screen, instead of the floating one.
  bool get miniBar => _get('miniBar', false);
  set miniBar(bool v) => _set('miniBar', v);

  /// Seconds a double tap moves by.
  int get skip => _get('skip', 10);
  set skip(int v) => _set('skip', v);
}
