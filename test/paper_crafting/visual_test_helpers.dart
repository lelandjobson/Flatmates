import 'dart:io';
import 'package:flutter/services.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

Future<void> loadCraftScreenshotFonts() async {
  await loadScreenshotFonts();
  // Native system monospace for optional local screenshots; CI stays font-free.
  if (const String.fromEnvironment('PIPELINE_FONT_DIR').isEmpty) return;
  final mono = File('/System/Library/Fonts/Menlo.ttc');
  if (!await mono.exists()) return;
  final loader = FontLoader('monospace')
    ..addFont(mono.readAsBytes().then(ByteData.sublistView));
  await loader.load();
}
