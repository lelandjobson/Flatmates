import 'package:flutter/material.dart';

class ShopPriceTag extends StatelessWidget {
  const ShopPriceTag({super.key, required this.coins, this.affordable = true});
  final int coins;
  final bool affordable;
  static const unaffordable = Color(0xffff7676);
  static const gold = Color(0xffe6c65a);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.black,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.toll, size: 17, color: affordable ? gold : unaffordable),
        const SizedBox(width: 5),
        Text(
          '$coins',
          style: TextStyle(
            color: affordable ? gold : unaffordable,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
