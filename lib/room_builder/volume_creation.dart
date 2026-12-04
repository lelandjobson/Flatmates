import 'package:flutter/animation.dart';
import 'package:flutter/material.dart' show Color, Colors;

const volumeCreationDuration = Duration(milliseconds: 580);
const _whiteArrivalFraction = 80 / 580;

double volumeCreationOpacity(double progress) =>
    Curves.easeOut.transform((progress / _whiteArrivalFraction).clamp(0, 1));

Color volumeCreationColor(Color material, double progress) => Color.lerp(
  Colors.white,
  material,
  Curves.easeOut.transform(
    ((progress - _whiteArrivalFraction) / (1 - _whiteArrivalFraction)).clamp(
      0,
      1,
    ),
  ),
)!;
