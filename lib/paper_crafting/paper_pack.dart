import 'package:flutter/material.dart';
import 'price_tag.dart';
import 'catalog.dart';
import 'paper_swatch.dart';
import 'shop_catalog.dart';

/// Use the stronger black/white contrast for each paper's own base color.
Color paperPackInk(String paper) {
  final luminance = paperColors[paper]!.computeLuminance();
  return (luminance + .05) / .05 >= 1.05 / (luminance + .05)
      ? Colors.black
      : Colors.white;
}

class PaperPack extends StatelessWidget {
  const PaperPack({
    super.key,
    required this.paper,
    required this.details,
    this.swatchKey,
    this.nameKey,
    this.affordable = true,
  });
  final String paper;
  final bool affordable;
  final double details;
  final Key? swatchKey, nameKey;
  @override
  Widget build(BuildContext context) {
    final product = paperShopItems['paper/$paper']!;
    final ink = paperPackInk(paper);
    Widget label(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: paperColors[paper]!.withValues(alpha: .9),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: child,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        PaperSwatch(key: swatchKey, paper: paper),
        const IgnorePointer(child: CustomPaint(painter: _PlasticWrap())),
        // Off-center packs contain no text widgets, rather than invisible labels.
        if (details > 0)
          IgnorePointer(
            child: Opacity(
              opacity: details,
              child: LayoutBuilder(
                builder: (context, box) => Padding(
                  padding: EdgeInsets.all(box.maxWidth * .07),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Align(
                        alignment: Alignment.topRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topRight,
                          child: label(
                            Text(
                              product.label,
                              key: nameKey,
                              maxLines: 1,
                              style: TextStyle(
                                color: ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: ShopPriceTag(
                                  coins: product.price,
                                  affordable: affordable,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: label(
                                Text(
                                  '${product.packSize} sheets',
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Neutral film: sealed edges, folded corners and a broad transparent reflection.
class _PlasticWrap extends CustomPainter {
  const _PlasticWrap();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.7);
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x28ffffff),
            Color(0x02ffffff),
            Color(0x04ffffff),
            Color(0x35ffffff),
            Color(0x06ffffff),
            Color(0x12ffffff),
          ],
          stops: [0, .27, .43, .48, .55, 1],
        ).createShader(rect),
    );
    final seam = Paint()
      ..color = const Color(0x80ffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(rect.deflate(2), seam);
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0x40000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
    final fold = size.shortestSide * .12;
    for (final p in [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ]) {
      final x = p.dx < size.width / 2 ? 1 : -1;
      final y = p.dy < size.height / 2 ? 1 : -1;
      canvas.drawPath(
        Path()
          ..moveTo(p.dx + x * fold, p.dy)
          ..lineTo(p.dx + x * 3, p.dy + y * 3)
          ..lineTo(p.dx, p.dy + y * fold),
        seam,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlasticWrap oldDelegate) => false;
}
