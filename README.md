# MyTube

A personal Android video app that looks and works like YouTube's, made with Flutter. It's for its
owner's own phone only, and it isn't made or approved by YouTube or Google.

- No API key and no sign-in. Subscriptions, history, likes and playlists stay on the phone, in one file.
- It reads YouTube's own undocumented requests, which is against YouTube's terms and can stop working
  whenever they change. When no video plays, look at `_players` in `lib/data/api.dart` first.

## Where things are

- `lib/data/api.dart` asks YouTube, `parse.dart` reads its answers, `manifest.dart` makes the DASH
  manifest that gives every quality; `library.dart` is what's kept on the phone; `feed.dart` makes Home and
  Shorts out of what `taste.dart` learns from the history (on the phone only).
- `lib/player/player.dart` plays, in the background too. `MainActivity.kt` does picture-in-picture.
- `lib/ui/player_layer.dart` moves the video between the page, the small player and the full screen.

## Checks

    flutter analyze
    flutter test
    flutter test --run-skipped test/live_test.dart                            # YouTube as it is today
    flutter test --run-skipped test/taste_live_test.dart                      # Home and Shorts for two tastes
    flutter test --run-skipped --update-goldens test/shots_live_test.dart     # pictures in test/shots/

## Build

    flutter build apk --release --target-platform android-arm64

It's signed with this PC's debug key, so a newer build installs over the older one and keeps its data.
Losing that key (`~/.android/debug.keystore`) means phones refuse every later update.

## Publishing a version

GitHub builds and publishes it (`.github/workflows/release.yml`), and the app finds it in this
repository's releases.

1. Raise the version in `pubspec.yaml` (both numbers) and `appVersion` in `lib/data/update.dart`.
2. Say what's new in `WHATSNEW.md`; the app shows it.
3. Run the checks above, those that ask YouTube too, as GitHub doesn't, and push to `main`.

The signing key is there as the secret `ANDROID_KEYSTORE`, which can't be read back: the file itself
still needs a backup.

## License

GPL-3.0, see [LICENSE](LICENSE). How a video's addresses are found is taken from
[Duotone](https://github.com/testrq0173-spec/duotone), which follows
[ytm-rs](https://github.com/grapedjuice/ytm-rs).
