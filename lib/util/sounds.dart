import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// App sounds: a short tick when an item is tapped, and a 3 second bell
/// on the kitchen phone when a new KOT arrives. Both use the media volume.
class Sounds {
  static final List<AudioPlayer> _ticks = [];
  static int _next = 0;
  static AudioPlayer? _bell;

  /// The sound files are in the main folder of the project.
  static final _files = AudioCache(prefix: '');

  static Future<void> _play(AudioPlayer p) async {
    await p.stop();
    await p.resume();
  }

  /// Item selected. A few players take turns so fast taps all sound.
  static Future<void> tap() async {
    try {
      if (_ticks.length < 3) {
        final p = AudioPlayer()..audioCache = _files;
        _ticks.add(p);
        await p.setAudioContext(AudioContext(
            android: const AudioContextAndroid(audioFocus: AndroidAudioFocus.none)));
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setSource(AssetSource('tap.wav'));
        await p.resume();
        return;
      }
      _next = (_next + 1) % _ticks.length;
      await _play(_ticks[_next]);
    } catch (e) {
      debugPrint('tap sound: $e');
    }
  }

  /// New KOT: rings for 3 seconds.
  static Future<void> kotBell() async {
    try {
      var p = _bell;
      if (p == null) {
        p = _bell = AudioPlayer()..audioCache = _files;
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setVolume(1);
        await p.setSource(AssetSource('kot_bell.wav'));
        await p.resume();
        return;
      }
      await _play(p);
    } catch (e) {
      debugPrint('KOT bell: $e');
    }
  }
}
