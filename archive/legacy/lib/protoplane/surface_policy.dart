import 'construction.dart';
import 'models.dart';

/// Tool choice is unrestricted; each operation validates its physical result.
Set<ConstructionTool> surfaceTools(
  CraftPlane plane,
  CraftObject? owner, {
  required bool landscape,
}) {
  return ConstructionTool.values.toSet();
}
