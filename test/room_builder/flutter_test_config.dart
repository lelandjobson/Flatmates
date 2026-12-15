import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    // Widget tests have no native audio device. Acknowledge the plugin's global
    // event subscription; method calls still report MissingPluginException,
    // exercising the sound service's unavailable-device path. Native integration
    // tests use the real plugin and bundled WAV.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('xyz.luan/audioplayers.global/events'),
          (_) async => null,
        );
  });
  await testMain();
}
