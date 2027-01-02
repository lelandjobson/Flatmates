import 'dart:io';
import 'package:flutter/services.dart';

Future<void> loadScreenshotFonts() async {
  // Optional real fonts for developer visual QA, never a dependency of CI.
  const fonts = String.fromEnvironment('PIPELINE_FONT_DIR');
  if (fonts.isNotEmpty) {
    final loader = FontLoader('Roboto')
      ..addFont(
        File(
          '$fonts/Roboto-Regular.ttf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await loader.load();
    final fallback = FontLoader('Ahem')
      ..addFont(
        File(
          '$fonts/Roboto-Regular.ttf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await fallback.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '$fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
  }
}
