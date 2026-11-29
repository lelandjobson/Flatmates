import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'construction.dart';

class PaperSwatchPicker extends StatelessWidget {
  const PaperSwatchPicker({
    super.key,
    required this.selected,
    required this.onSelected,
    this.papers = ConstructionPaper.values,
    this.stock,
    this.price,
    this.onBuy,
  });
  final ConstructionPaper selected;
  final ValueChanged<ConstructionPaper> onSelected;
  final List<ConstructionPaper> papers;
  final int? stock, price;
  final VoidCallback? onBuy;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xee202020),
    borderRadius: BorderRadius.circular(14),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stock != null)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$stock units',
                style: const TextStyle(color: Colors.white70),
              ),
              TextButton(
                key: const ValueKey('buy-paper'),
                onPressed: onBuy,
                child: Text('+16 / $price coins'),
              ),
            ],
          ),
        SizedBox(
          height: 90,
          child: ScrollConfiguration(
            behavior: const MaterialScrollBehavior().copyWith(
              dragDevices: PointerDeviceKind.values.toSet(),
            ),
            child: ListView.separated(
              key: const ValueKey('paper-swatch-list'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(10),
              itemCount: papers.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final paper = papers[index];
                final label = paper == ConstructionPaper.building
                    ? 'Building'
                    : 'Cloth';
                return Semantics(
                  label: label,
                  button: true,
                  selected: paper == selected,
                  child: Tooltip(
                    message: label,
                    child: InkWell(
                      key: ValueKey('paper-material-${paper.name}'),
                      onTap: () => onSelected(paper),
                      child: Container(
                        width: 70,
                        height: 70,
                        decoration: BoxDecoration(
                          color: paper.material.base,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: paper == selected
                                ? Colors.white
                                : Colors.white24,
                            width: 2,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 4,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}
