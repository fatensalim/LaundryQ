import 'package:audioplayers/audioplayers.dart';
import '../models/models.dart';

/// Plays the three alarm sounds offered in Settings (Figure 43).
///
/// Expects three short MP3 files bundled as Flutter assets:
///   assets/sounds/bell.mp3
///   assets/sounds/chime.mp3
///   assets/sounds/melody.mp3
/// (registered under `flutter: assets:` in pubspec.yaml). Drop your own
/// royalty-free sound effects in with exactly those three filenames — see
/// assets/sounds/README.md for where to get free ones — no code changes
/// needed beyond that.
class AlarmService {
  final AudioPlayer _player = AudioPlayer();

  static const _assetFor = {
    AlarmSound.bell: 'sounds/bell.mp3',
    AlarmSound.chime: 'sounds/chime.mp3',
    AlarmSound.melody: 'sounds/melody.mp3',
  };

  /// Plays the chosen sound once through and stops — no repeat. The
  /// dismiss banner in the UI stays visible independently of this, so the
  /// person still has a persistent reminder even after the audio ends;
  /// this just avoids a long track (e.g. a full song) looping indefinitely
  /// and disturbing a shared laundry room if nobody's nearby to dismiss it.
  Future<void> play(AlarmSound sound) async {
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.play(AssetSource(_assetFor[sound]!));
    } catch (_) {
      // Missing asset file, blocked browser autoplay, or no audio device
      // available — the in-app banner/pop-up still shows regardless; a
      // failed alarm sound should never crash or block the rest of the app.
    }
  }

  /// Still exposed — if the ringing event gets resolved (user scans in,
  /// responds Yes/Skip, etc.) before the track finishes, playback is cut
  /// off immediately rather than finishing the full 1.5 minutes.
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }

  void dispose() => _player.dispose();
}
