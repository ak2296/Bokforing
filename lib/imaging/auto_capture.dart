import 'dart:typed_data';

/// Variance of the Laplacian on the middle of a luminance plane ([w] x [h], [stride] bytes
/// a row): high when the print has sharp edges, low when it is blurred, 0 when flat. Only
/// to be compared with itself, scene by scene: the scale depends on the paper and light.
double centreSharpness(Uint8List b, int w, int h, int stride) {
  var n = 0;
  var sum = 0.0, sumSq = 0.0;
  for (var row = (h * 0.3).round(); row < h * 0.7; row += 3) {
    for (var col = (w * 0.3).round(); col < w * 0.7; col += 3) {
      final i = row * stride + col;
      if (i - stride < 0 || i + stride >= b.length) continue;
      final lap = 4 * b[i] - b[i - 1] - b[i + 1] - b[i - stride] - b[i + stride];
      sum += lap;
      sumSq += lap * lap;
      n++;
    }
  }
  if (n == 0) return 0;
  final mean = sum / n;
  return sumSq / n - mean * mean;
}

/// Whether "Auto" takes the photo now. Every condition must hold:
/// the option is on, the last photo has been left behind ([armed]), no photo is being made,
/// the document is steady, and the picture is as sharp as this scene has been
/// ([best] is the sharpest reading of it so far, including [sharp]) and not flat.
bool autoShutterReady({
  required bool on,
  required bool armed,
  required bool steady,
  required bool busy,
  required double sharp,
  required double best,
}) =>
    on && armed && steady && !busy && sharp > 5 && sharp >= best * 0.85;

/// A photo this sharp (by [jpegSharpness]) needs no second try. The owner's good photos
/// measured 334 to 1417; the quality check calls anything under 60 blurry.
const sharpEnough = 300.0;

/// Whether to take more photos of the same paper right away: only when the first is soft.
bool needsMoreFrames(double firstSharpness) => firstSharpness < sharpEnough;

/// The index of the sharpest of [sharpness], or 0 when none can be told apart: the first photo
/// is kept unless another is clearly sharper (10 % or more). Photos are never mixed; one whole
/// photo is chosen.
int pickSharpest(List<double> sharpness) {
  var best = 0;
  for (var i = 1; i < sharpness.length; i++) {
    if (sharpness[i] > sharpness[best] * 1.1) best = i;
  }
  return best;
}

/// How much to enlarge a photo for a second reading, from the height of its text lines in
/// pixels: lines under 26 px are small print and are enlarged towards about 30 px, between
/// 1.3 and 3 times. Null when the print is big enough as it is.
double? enlargeFactor(double? medianLineHeight) {
  if (medianLineHeight == null || medianLineHeight <= 0 || medianLineHeight >= 26) return null;
  return (30 / medianLineHeight).clamp(1.3, 3.0);
}
