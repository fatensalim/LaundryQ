# Alarm sound files go here

Drop exactly these three files into this folder:

```
assets/sounds/bell.mp3
assets/sounds/chime.mp3
assets/sounds/melody.mp3
```

The filenames must match exactly (lowercase, `.mp3`) — `AlarmService`
(`lib/services/alarm_service.dart`) references them by these exact paths.
Once the files are here, no code changes are needed — just:

```bash
flutter pub get
flutter run
```

## Where to get free, properly-licensed sound effects

Both of these let you filter for royalty-free / no-attribution-required
sounds, which is what you want for a university project you'll submit:

- **https://pixabay.com/sound-effects/** — search "bell", "chime",
  "notification melody", etc. Pixabay's license allows free use, no
  attribution required.
- **https://freesound.org/** — huge library, but check each individual
  sound's license (many require attribution — look for ones marked
  **CC0** for no-attribution-required use).

## What to pick

Any length works — short notification "dings" or full songs both play
correctly. The alarm loops (replays from the start) if it finishes before
being dismissed, exactly like a phone alarm looping its ringtone, so a
full-length song will just play through once and then start over if
nobody's responded yet.

- **bell.mp3** — used for the "Bell" option in Settings.
- **chime.mp3** — used for the "Chime" option.
- **melody.mp3** — used for the "Melody" option.

MP3 format is required (that's what `audioplayers`'s `AssetSource` is
pointed at here); if your file is `.wav` or `.ogg` instead, rename the
extensions in `alarm_service.dart`'s `_assetFor` map to match.

Note: longer audio files make the app's build noticeably bigger — totally
fine for a university project demo, just don't be surprised if `flutter
run` takes a little longer to bundle everything the first time.
