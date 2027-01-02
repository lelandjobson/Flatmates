/// Placement timings are independent of the removal/split effect duration.
enum PaperFillAnimation {
  flyIn('Fly in', 200),
  fade('Fade', 300),
  pixelFill('Pixel fill', 400);

  const PaperFillAnimation(this.label, this.durationMs);
  final String label;
  final int durationMs;
  Duration get duration => Duration(milliseconds: durationMs);
}
