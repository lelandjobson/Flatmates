import 'package:flutter/foundation.dart';
import 'model.dart';

enum CutEffectStyle {
  fadeStatic('Fade static'),
  fadeFall('Fade fall'),
  pop('Pop');

  const CutEffectStyle(this.label);
  final String label;
}

/// Session-only presentation settings, independent of saves and undo history.
class CutEffectSettings extends ChangeNotifier {
  CutEffectStyle _style = CutEffectStyle.pop;
  final _durations = {for (final style in CutEffectStyle.values) style: 250};
  CutEffectStyle get style => _style;
  set style(CutEffectStyle value) {
    if (value == _style) return;
    _style = value;
    notifyListeners();
  }

  int durationMs(CutEffectStyle style) => _durations[style]!;
  void setDurationMs(CutEffectStyle style, int value) {
    value = value.clamp(0, 1000);
    if (_durations[style] == value) return;
    _durations[style] = value;
    notifyListeners();
  }
}

/// The actual removed material, captured before the world changes. Holes and
/// earlier cuts are absent. This event is never replayed by load or undo/redo.
class RoomCut {
  RoomCut(this.markId, this.surface, List<Region> regions)
    : regions = List.unmodifiable(regions);
  final String markId;
  final RoomSurface surface;
  final List<Region> regions;
}
