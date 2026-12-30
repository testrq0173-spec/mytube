# MyTube

A personal Android video app that looks and works like YouTube's, made with Flutter. It's for its
owner's own phone only, and it isn't made or approved by YouTube or Google.

- No API key and no sign-in. Subscriptions, history, likes and playlists stay on the phone, in one file.
- It reads YouTube's own undocumented requests, which is against YouTube's terms and can stop working
  whenever they change. When no video plays, look at `_players` in `lib/data/api.dart` first.

## Where things are

- `lib/data/api.dart` asks YouTube, `parse.dart` reads its answers, `manifest.dart` makes the DASH
  manifest that gives every quality; `library.dart` is what's kept on the phone; `feed.dart` makes Home.
- `lib/player/player.dart` plays, in the background too. `MainActivity.kt` does picture-in-picture.
- `lib/ui/player_layer.dart` moves the video between the page, the small player and the full screen.

## Checks

    flutter analyze
    flutter test
    flutter test --run-skipped test/live_test.dart                            # YouTube as it is today
    flutter test --run-skipped --update-goldens test/shots_live_test.dart     # pictures in test/shots/

## Build

    flutter build apk --release --target-platform android-arm64

It's signed with this PC's debug key, so a newer build installs over the older one and keeps its data.
Losing that key (`~/.android/debug.keystore`) means phones refuse every later update.

## Publishing a version

The app looks at the releases of `testrq0173-spec/mytube-releases` (`lib/data/update.dart`).

1. Raise the version in `pubspec.yaml` (both numbers) and `appVersion` in `lib/data/update.dart`.
2. Run the checks, build, and copy the APK to `MyTube-<version>.apk`; the app looks for that name.
3. `gh release create v<version> MyTube-<version>.apk -R testrq0173-spec/mytube-releases --notes "What's new"`

## License

How a video's addresses are found is taken from Duotone, which follows ytm-rs
(github.com/grapedjuice/ytm-rs, GPL-3.0). So this app is under GPL-3.0 as well, should it ever be shared.
