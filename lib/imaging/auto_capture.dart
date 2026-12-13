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
