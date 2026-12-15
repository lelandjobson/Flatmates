import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One short, bundled effect; audio failure never blocks a collection.
class FriendCollectionSound {
  AudioPlayer? _player;
  Future<void>? _ready;
  bool _disposed = false;

  Future<void> prepare() => _ready ??= _prepare();

  Future<void> _prepare() async {
    if (_disposed) return;
    final player = _player = AudioPlayer();
    await player.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.game,
          audioFocus: AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
      ),
    );
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setVolume(.65);
    await player.setSource(AssetSource('audio/friend_pop.wav'));
  }

  Future<bool> play() async {
    try {
      await prepare();
      if (_disposed) return false;
      await _player!.seek(Duration.zero);
      if (_disposed) return false;
      await _player!.resume();
      return true;
    } on MissingPluginException {
      // Headless/widget-test platforms have no audio device plugin.
    } catch (error) {
      debugPrint('Friend collection sound unavailable: $error');
    }
    return false;
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _ready;
      await _player?.dispose();
    } on MissingPluginException {
      // No native player was created.
    } catch (error) {
      debugPrint('Friend collection sound cleanup: $error');
    }
  }
}
