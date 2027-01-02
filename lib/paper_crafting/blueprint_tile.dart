import 'package:flutter/material.dart';
import 'model.dart';
import 'craft_icon.dart';

class PaperSampleDrag {
  const PaperSampleDrag(this.color);
  final String color;
}

class SavedBlueprintDrag {
  const SavedBlueprintDrag(this.id);
  final String id;
}

class CraftingBlueprintTile extends StatelessWidget {
  const CraftingBlueprintTile({super.key, required this.blueprint, this.onTap});
  final CraftingBlueprintDefinition blueprint;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{}, items = <String, CraftItem>{};
    for (final item in blueprint.latest.outputs) {
      counts.update(item.key, (n) => n + 1, ifAbsent: () => 1);
      items[item.key] = item;
    }
    final child = CustomPaint(
      painter: _BlueprintGrid(),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              blueprint.designation,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in counts.entries)
                  SizedBox(
                    width: 48,
                    height: 46,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CraftIcon(
                            kind: items[entry.key]!.kind,
                            contentRevision: items[entry.key]!.contentRevision,
                            colors: items[entry.key]!.colors,
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${entry.value}',
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    return Draggable<SavedBlueprintDrag>(
      data: SavedBlueprintDrag(blueprint.id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(color: Colors.transparent, child: child),
      childWhenDragging: Opacity(opacity: .3, child: child),
      child: InkWell(onTap: onTap, child: child),
    );
  }
}

class _BlueprintGrid extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      Paint()..color = const Color(0xff274354),
    );
    final paint = Paint()
      ..color = Colors.white12
      ..strokeWidth = .7;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_BlueprintGrid oldDelegate) => false;
}
