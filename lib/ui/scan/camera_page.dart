import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../app_icons.dart';
import 'crop_page.dart';
import '../../imaging/auto_capture.dart';
import '../../imaging/preprocess.dart';

const _accent = Color(0xFF5FE0B0);
const _background = Color(0xFF0C1411);

/// Document camera with a framing guide. Returns the captured file paths
/// (several with "I delar") or null when cancelled. It takes a photo by itself
/// only when the owner has switched "Auto" on and the document is steady and
/// sharp; otherwise, when the document looks steady, it only suggests it.
class CameraPage extends StatefulWidget {
  final bool online;
  /// The owner's invoice to a customer is being photographed.
  final bool sale;
  const CameraPage({super.key, this.online = false, this.sale = false});

  static final _frames = <String, List<double>>{};

  /// The paper's corners as the user placed them on photo [path], as
  /// fractions (top-left, top-right, bottom-right, bottom-left, x then y).
  static List<double>? cornersFor(String path) => _frames.remove(path);

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  CameraController? _controller;

  /// The flash choice (Av, Auto, På) is kept between scans while the app runs.
  static FlashMode _flash = FlashMode.auto;
  /// "Auto": take the photo when the document is steady and sharp. Off until the owner
  /// turns it on, then kept between scans while the app runs.
  static bool _auto = false;

  /// Set again after each photo, and only when the view has moved, so one steady
  /// document gives one photo.
  bool _armed = true;
  double _sharpBest = 0;

  /// Where the owner tapped to focus, in the preview's own pixels, for the ring.
  Offset? _focusRing;
  Timer? _focusTimer;
  bool _permissionDenied = false;
  String? _error;
  bool _busy = false;
  bool _streaming = false;
  final List<String> _shots = [];

  /// The end of the last photo, shown faded at the top of the camera in "I delar".
  Uint8List? _tail;

  /// "I delar": several photos of one long document.
  bool _inParts = false;

  bool _detected = false;
  bool _steady = false;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  double? _lastMean;
  DateTime? _steadySince;

  /// Corners of the page in the viewfinder, as fractions of the upright
  /// preview (top-left, top-right, bottom-right, bottom-left), or null.
  List<Offset>? _quad;

  /// Phone tilt from the accelerometer, for the level bubble.
  Offset _tilt = Offset.zero;
  StreamSubscription<AccelerometerEvent>? _level;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Upright on phones and tablets alike: the page outline follows the
    // camera sensor, which is laid out for portrait.
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _init();
    try {
      _level = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        final t = Offset(e.x, -e.y);
        if (mounted && (t - _tilt).distance > 0.15) setState(() => _tilt = t);
      }, onError: (Object _) {});
    } catch (_) {
      // No accelerometer: no bubble.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    _level?.cancel();
    _focusTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.inactive) {
      _controller = null;
      _streaming = false;
      c?.dispose();
    } else if (state == AppLifecycleState.resumed && c == null) {
      _init();
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _permissionDenied = false;
    });
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'Ingen kamera hittades.');
        return;
      }
      final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first);
      // The highest resolution the phone offers: small print needs the pixels.
      final c = CameraController(back, ResolutionPreset.max,
          enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
      await c.initialize();
      try {
        await c.setFlashMode(_flash);
      } on CameraException {
        // Not all devices support flash control.
      }
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
      await _startStream();
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code.contains('AccessDenied') || e.code.contains('Permission')) {
          _permissionDenied = true;
        } else {
          _error = 'Kameran kunde inte startas (${e.code}).';
        }
      });
    }
  }

  Future<void> _startStream() async {
    final c = _controller;
    if (c == null || _streaming) return;
    try {
      await c.startImageStream(_onFrame);
      _streaming = true;
    } catch (_) {
      // The live hint is optional; capture still works without it.
      _streaming = false;
    }
  }

  Future<void> _stopStream() async {
    final c = _controller;
    if (c == null || !_streaming) return;
    try {
      await c.stopImageStream();
    } catch (_) {}
    _streaming = false;
  }

  /// Cheap live check on the luminance plane: a bright area with some dark
  /// text in the centre counts as a document; a stable mean counts as steady.
  void _onFrame(CameraImage image) {
    final now = DateTime.now();
    if (now.difference(_lastFrame).inMilliseconds < 400) return;
    _lastFrame = now;
    if (image.planes.isEmpty) return;
    final y = image.planes.first;
    final w = image.width, h = image.height, stride = y.bytesPerRow;
    var bright = 0, dark = 0, n = 0, sum = 0;
    for (var row = (h * 0.15).round(); row < h * 0.85; row += 12) {
      for (var col = (w * 0.15).round(); col < w * 0.85; col += 12) {
        final i = row * stride + col;
        if (i >= y.bytes.length) continue;
        final v = y.bytes[i];
        sum += v;
        n++;
        if (v > 130) bright++;
        if (v < 90) dark++;
      }
    }
    if (n == 0) return;
    final quad = _findPage(image);
    final mean = sum / n;
    final detected = bright > n * 0.5 && dark > n * 0.01;
    final stable = _lastMean != null && (mean - _lastMean!).abs() < 4;
    _lastMean = mean;
    if (detected && stable) {
      _steadySince ??= now;
    } else {
      _steadySince = null;
    }
    final steady = _steadySince != null && now.difference(_steadySince!).inMilliseconds > 1200;
    // Sharpness of the centre, to wait for the focus to settle: it must be close to the
    // best this scene has shown. A new scene (no document) starts again.
    final sharp = centreSharpness(image.planes.first.bytes, image.width, image.height, image.planes.first.bytesPerRow);
    if (!detected) _sharpBest = 0;
    if (sharp > _sharpBest) _sharpBest = sharp;
    if (!steady) _armed = true;
    if (mounted && autoShutterReady(on: _auto, armed: _armed, steady: steady, busy: _busy, sharp: sharp, best: _sharpBest)) {
      _armed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
    }
    if (mounted) {
      setState(() {
        _detected = detected;
        _steady = steady;
        _quad = quad;
      });
    }
  }

  /// A tap on the picture: focus and measure the light there. [local] is the tap inside
  /// the visible picture of size [box], which shows the preview cropped to fill it.
  Future<void> _focusAt(Offset local, Size box) async {
    final c = _controller;
    final preview = c?.value.previewSize;
    if (c == null || preview == null || box.isEmpty) return;
    // The preview is shown upright and cropped to fill the box.
    final pw = preview.height, ph = preview.width;
    final scale = (box.width / pw) > (box.height / ph) ? box.width / pw : box.height / ph;
    final dx = (pw * scale - box.width) / 2, dy = (ph * scale - box.height) / 2;
    final point = Offset(((local.dx + dx) / (pw * scale)).clamp(0.0, 1.0), ((local.dy + dy) / (ph * scale)).clamp(0.0, 1.0));
    setState(() => _focusRing = local);
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusRing = null);
    });
    try {
      await c.setFocusPoint(point);
      await c.setExposurePoint(point);
    } on CameraException {
      // Not every phone can set the point; the automatic focus stays.
    }
    // A new focus means a new look at the scene.
    _sharpBest = 0;
  }

  /// The page under the camera: the bright area around the centre on a
  /// coarse grid of the luminance plane, and its four outermost corners.
  /// Null when no page stands out or it fills the whole view.
  List<Offset>? _findPage(CameraImage image) {
    final plane = image.planes.first;
    final w = image.width, h = image.height, stride = plane.bytesPerRow;
    final step = (w > h ? w : h) ~/ 120;
    if (step < 1) return null;
    final gw = w ~/ step, gh = h ~/ step;
    final cells = List<int>.filled(gw * gh, 0);
    final histogram = List<int>.filled(256, 0);
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        // The mean of 3 x 3 points per cell, so print and text blur away and
        // only the paper and its edges stay.
        var sum = 0, n = 0;
        for (var sy = 0; sy < 3; sy++) {
          for (var sx = 0; sx < 3; sx++) {
            final i = (gy * step + sy * step ~/ 3) * stride + gx * step + sx * step ~/ 3;
            if (i < plane.bytes.length) {
              sum += plane.bytes[i];
              n++;
            }
          }
        }
        final v = n == 0 ? 0 : sum ~/ n;
        cells[gy * gw + gx] = v;
        histogram[v]++;
      }
    }
    // Otsu threshold between paper and background.
    final total = gw * gh;
    var sumAll = 0.0;
    for (var t = 0; t < 256; t++) {
      sumAll += t * histogram[t];
    }
    var sumB = 0.0, wB = 0, best = 0.0, threshold = 128;
    for (var t = 0; t < 256; t++) {
      wB += histogram[t];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += t * histogram[t];
      final mB = sumB / wB, mF = (sumAll - sumB) / wF;
      final between = wB * wF * (mB - mF) * (mB - mF);
      if (between > best) {
        best = between;
        threshold = t;
      }
    }
    // Grow the bright area from the centre.
    var start = -1;
    for (var r = 0; r < 6 && start < 0; r++) {
      for (final (dx, dy) in [(0, 0), (r, 0), (-r, 0), (0, r), (0, -r)]) {
        final i = (gh ~/ 2 + dy) * gw + gw ~/ 2 + dx;
        if (cells[i] > threshold) {
          start = i;
          break;
        }
      }
    }
    if (start < 0) return null;
    // A step in brightness between two neighbouring cells is an edge: the
    // shadow or tone change where the top paper lies on another one. The
    // area never grows across it.
    final edgeStep = (cells[start] * 0.07).round().clamp(8, 24);
    final seen = List<bool>.filled(total, false);
    seen[start] = true;
    final queue = [start];
    var minS = 1 << 30, maxS = -1, minD = 1 << 30, maxD = -(1 << 30);
    var tl = start, br = start, tr = start, bl = start, edges = 0;
    for (var k = 0; k < queue.length; k++) {
      final i = queue[k];
      final x = i % gw, y = i ~/ gw;
      if (x == 0 || y == 0 || x == gw - 1 || y == gh - 1) edges++;
      if (x + y < minS) {
        minS = x + y;
        tl = i;
      }
      if (x + y > maxS) {
        maxS = x + y;
        br = i;
      }
      if (x - y > maxD) {
        maxD = x - y;
        tr = i;
      }
      if (x - y < minD) {
        minD = x - y;
        bl = i;
      }
      for (final j in [if (x > 0) i - 1, if (x < gw - 1) i + 1, if (y > 0) i - gw, if (y < gh - 1) i + gw]) {
        if (!seen[j] && cells[j] > threshold && (cells[j] - cells[i]).abs() < edgeStep) {
          seen[j] = true;
          queue.add(j);
        }
      }
    }
    // Too small to be the page, or running off every side (no edges to show).
    if (queue.length < total * 0.12 || edges > (gw + gh) * 1.2) return null;
    final turn = _controller?.description.sensorOrientation ?? 90;
    Offset upright(int i) {
      final u = (i % gw + 0.5) / gw, v = (i ~/ gw + 0.5) / gh;
      return turn == 270 ? Offset(v, 1 - u) : Offset(1 - v, u);
    }

    // Sensor corners turned upright, then ordered by their upright position.
    final pts = [tl, tr, br, bl].map(upright).toList();
    pts.sort((a, b) => (a.dx + a.dy).compareTo(b.dx + b.dy));
    final topLeft = pts.first, bottomRight = pts.last;
    final rest = [pts[1], pts[2]]..sort((a, b) => (b.dx - b.dy).compareTo(a.dx - a.dy));
    return [topLeft, rest.first, bottomRight, rest.last];
  }

  /// The frame found in the viewfinder sits on the bright part of the page, a
  /// little inside it, and the print at the top edge (date, Z number) was left
  /// out. The start frame is made a little larger, more at the top; the user
  /// still drags the corners.
  List<Offset>? _growFrame(List<Offset>? q) {
    if (q == null || q.length != 4) return q;
    final cx = q.fold<double>(0, (a, o) => a + o.dx) / 4, cy = q.fold<double>(0, (a, o) => a + o.dy) / 4;
    return [
      for (final o in q)
        Offset(
          (cx + (o.dx - cx) * 1.05).clamp(0.0, 1.0),
          (cy + (o.dy - cy) * 1.05 - (o.dy < cy ? 0.025 : 0)).clamp(0.0, 1.0),
        ),
    ];
  }

  /// Av -> Auto -> På (the lamp stays lit while framing) -> Av.
  Future<void> _nextFlash() async {
    final c = _controller;
    if (c == null) return;
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      _ => FlashMode.off,
    };
    try {
      await c.setFlashMode(next);
      if (mounted) setState(() => _flash = next);
    } on CameraException {
      // No flash on this device: the choice stays as it was.
    }
  }

  Widget _flashButton() {
    final (icon, label) = switch (_flash) {
      FlashMode.auto => (AppIcons.flash, 'Auto'),
      FlashMode.torch || FlashMode.always => (AppIcons.flash, 'På'),
      _ => (AppIcons.flashOff, 'Av'),
    };
    final lit = _flash != FlashMode.off;
    return Semantics(
      button: true,
      label: 'Blixt: $label. Tryck för att byta.',
      child: TextButton.icon(
        onPressed: _nextFlash,
        icon: Icon(icon, size: 20, color: lit ? _accent : Colors.white70),
        label: Text('Blixt $label', style: TextStyle(color: lit ? _accent : Colors.white70, fontSize: 13)),
      ),
    );
  }

  /// Cuts the end of the photo just taken. The camera does not wait for it.
  Future<void> _showTail(String path, List<double> corners) async {
    setState(() => _tail = null);
    final count = _shots.length;
    try {
      final strip = await compute(paperTail, PaperTail(await File(path).readAsBytes(), corners: corners));
      // A later photo has its own strip.
      if (mounted && _shots.length == count) setState(() => _tail = strip);
    } catch (_) {
      // The guide is a help; scanning works without it.
    }
  }

  /// A soft first photo gets up to two more right after it, and the sharpest whole photo
  /// is kept; the others are deleted. Not with the flash on Auto or På, which would fire
  /// each time. Any fault keeps the first photo.
  Future<XFile> _sharpestOf(CameraController c, XFile first) async {
    if (_flash == FlashMode.auto || _flash == FlashMode.always) return first;
    try {
      final shots = [first];
      final scores = [await compute(jpegSharpness, await first.readAsBytes())];
      while (needsMoreFrames(scores.reduce((a, b) => a > b ? a : b)) && shots.length < 3 && mounted) {
        final next = await c.takePicture();
        shots.add(next);
        scores.add(await compute(jpegSharpness, await next.readAsBytes()));
      }
      final best = pickSharpest(scores);
      for (var i = 0; i < shots.length; i++) {
        if (i == best) continue;
        try {
          await File(shots[i].path).delete();
        } on FileSystemException {
          // Camera temp file; the cache is cleaned at start anyway.
        }
      }
      return shots[best];
    } catch (_) {
      return first;
    }
  }

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || _busy || !c.value.isInitialized) return;
    _armed = false;
    setState(() => _busy = true);
    try {
      final seen = _growFrame(_quad);
      await _stopStream();
      var file = await c.takePicture();
      file = await _sharpestOf(c, file);
      if (!mounted) return;
      // The user places the corners on the photo itself; only the paper
      // inside them is read.
      final corners = await Navigator.of(context)
          .push<List<double>>(MaterialPageRoute(builder: (_) => CropPage(path: file.path, initial: seen)));
      if (corners == null) {
        try {
          await File(file.path).delete();
        } on FileSystemException {
          // Camera temp file; the cache is cleaned at start anyway.
        }
        await _startStream();
        return;
      }
      _shots.add(file.path);
      CameraPage._frames[file.path] = corners;
      if (_inParts) _showTail(file.path, corners);
      if (!_inParts) {
        if (mounted) Navigator.pop(context, List<String>.of(_shots));
        return;
      }
      await _startStream();
    } on CameraException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Bilden kunde inte tas (${e.code}). Försök igen.')));
      }
      await _startStream();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    Widget body;
    if (_permissionDenied) {
      body = _Message(
        icon: AppIcons.cameraOff,
        text: 'Appen behöver tillgång till kameran för att skanna dokument.\n\n'
            'Om du tidigare har nekat: öppna telefonens Inställningar → Appar → Quee → Behörigheter och tillåt Kamera.',
        action: FilledButton(onPressed: _retry, child: const Text('Försök igen')),
      );
    } else if (_error != null) {
      body = _Message(
          icon: AppIcons.error,
          text: _error!,
          action: FilledButton(onPressed: _retry, child: const Text('Försök igen')));
    } else if (c == null || !c.value.isInitialized) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final preview = c.value.previewSize;
      final hint = _steady
          ? (_auto ? 'Dokument upptäckt – håll stilla, bilden tas av sig själv' : 'Dokument upptäckt – håll stilla och tryck på knappen')
          : _detected
              ? 'Dokument upptäckt'
              : widget.online
                  ? 'Placera partnerns betalningsbekräftelse inom ramen'
                  : widget.sale
                      ? 'Placera din försäljningsfaktura inom ramen'
                      : 'Placera fakturan eller Z-rapporten inom ramen';
      body = Column(
        children: [
          // The frame takes all the room between the title and the button.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (d) => _focusAt(d.localPosition, box.biggest),
                    child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(
                        width: preview?.height ?? 720,
                        height: preview?.width ?? 1280,
                        // The page outline is drawn on the preview itself, so it
                        // is cropped and scaled exactly like the picture.
                        child: Stack(fit: StackFit.expand, children: [
                          CameraPreview(c),
                          if (_quad != null) CustomPaint(painter: _PagePainter(_quad!)),
                        ]),
                      ),
                    ),
                    CustomPaint(painter: _FramePainter(_detected)),
                    Positioned(right: 14, bottom: 14, child: _LevelBubble(_tilt)),
                    if (_focusRing != null)
                      Positioned(
                        left: _focusRing!.dx - 32,
                        top: _focusRing!.dy - 32,
                        child: IgnorePointer(
                          child: Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _accent, width: 2))),
                        ),
                      ),
                    if (_tail == null)
                      Positioned(left: 40, right: 40, top: 22, child: _Hint(hint, highlight: _detected))
                    else ...[
                      Positioned(left: 20, right: 20, top: 12, child: IgnorePointer(child: _TailGuide(_tail!, _shots.length))),
                      const Positioned(
                          left: 24, right: 90, bottom: 18, child: _Hint('Lägg samma rader på de tonade överst och ta bilden', highlight: false)),
                    ],
                  ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          CaptureBar(
            inParts: _inParts,
            auto: _auto,
            shots: _shots.length,
            busy: _busy,
            steady: _steady,
            onParts: (v) => setState(() => _inParts = v),
            onAuto: (v) => setState(() {
              _auto = v;
              _armed = false;
            }),
            onShutter: _capture,
            onDone: () => Navigator.pop(context, List<String>.of(_shots)),
          ),
          if (_inParts && _shots.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Börja överst. Ta en bild i taget med lite överlapp.',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        foregroundColor: Colors.white,
        toolbarHeight: 44,
        titleTextStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontSize: 14),
        title: Text(widget.online
            ? 'Skanna onlineförsäljning'
            : widget.sale
                ? 'Skanna försäljningsfaktura'
                : 'Skanna dokument'),
        actions: [if (_controller != null) _flashButton()],
      ),
      body: SafeArea(child: body),
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;
  final bool highlight;
  const _Hint(this.text, {required this.highlight});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: (highlight ? Colors.green.shade800 : Colors.black).withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
      );
}

class _FramePainter extends CustomPainter {
  final bool detected;
  const _FramePainter(this.detected);

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 10.0, arm = 28.0, r = 12.0;
    final paint = Paint()
      ..color = detected ? _accent : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final right = size.width - inset, bottom = size.height - inset;
    void corner(double x, double y, double dx, double dy) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * arm)
          ..lineTo(x, y + dy * r)
          ..quadraticBezierTo(x, y, x + dx * r, y)
          ..lineTo(x + dx * arm, y),
        paint,
      );
    }

    corner(inset, inset, 1, 1);
    corner(right, inset, -1, 1);
    corner(inset, bottom, 1, -1);
    corner(right, bottom, -1, -1);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.detected != detected;
}

/// The end of the last photo at the top of the live camera, fading into it, so the
/// next photo starts with the same rows. The app does not check how they line up.
class _TailGuide extends StatelessWidget {
  final Uint8List strip;
  final int photo;
  const _TailGuide(this.strip, this.photo);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(color: const Color(0xFFFFD600), borderRadius: BorderRadius.circular(7)),
          child: Text('Slutet på bild $photo',
              style: const TextStyle(color: Color(0xFF222222), fontSize: 11.5, fontWeight: FontWeight.w700)),
        ),
        ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xEB000000), Color(0xD9000000), Color(0x00000000)],
            stops: [0, 0.6, 1],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: Image.memory(strip, width: double.infinity, fit: BoxFit.fitWidth, gaplessPlayback: true,
              semanticLabel: 'De sista raderna på förra bilden'),
        ),
      ]);
}

/// Yellow outline of the page the camera sees, so the user can tell it from
/// papers underneath before taking the photo.
class _PagePainter extends CustomPainter {
  final List<Offset> quad;
  const _PagePainter(this.quad);

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [for (final p in quad) Offset(p.dx * size.width, p.dy * size.height)];
    final path = Path()..addPolygon(pts, true);
    canvas.drawPath(path, Paint()..color = const Color(0x33FFD600));
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFFFD600)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide / 110
          ..strokeJoin = StrokeJoin.round);
    for (final p in pts) {
      canvas.drawCircle(p, size.shortestSide / 45, Paint()..color = const Color(0xFFFFD600));
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.quad != quad;
}

/// A spirit level: the bubble sits in the middle ring when the phone is held
/// flat over the paper. Only a help; the photo can be taken any time.
class _LevelBubble extends StatelessWidget {
  final Offset tilt;
  const _LevelBubble(this.tilt);

  @override
  Widget build(BuildContext context) {
    const size = 64.0, bubble = 16.0;
    final level = tilt.distance < 0.8;
    // About 25 degrees of tilt moves the bubble to the edge.
    final d = tilt / 4.0;
    final off = d.distance > 1 ? d / d.distance : d;
    final color = level ? _accent : const Color(0xFFFFD600);
    return Semantics(
      label: level ? 'Telefonen hålls rakt' : 'Håll telefonen rakt över pappret',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.45),
          border: Border.all(color: Colors.white70, width: 1.5),
        ),
        child: Stack(alignment: Alignment.center, children: [
          Container(
            width: bubble + 8,
            height: bubble + 8,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white54)),
          ),
          Transform.translate(
            offset: off * ((size - bubble) / 2 - 2),
            child: Container(
              width: bubble,
              height: bubble,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget action;
  const _Message({required this.icon, required this.text, required this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 48),
              const SizedBox(height: 16),
              Text(text, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              action,
            ],
          ),
        ),
      );
}

/// The bottom of the camera: a switch for one photo or "I delar", the shutter, and a switch
/// for taking the photo by itself. Once photos are taken in parts, the count and "Klar"
/// take the place of the parts switch.
class CaptureBar extends StatelessWidget {
  final bool inParts;
  final bool auto;
  final int shots;
  final bool busy;
  final bool steady;
  final ValueChanged<bool> onParts;
  final ValueChanged<bool> onAuto;
  final VoidCallback onShutter;
  final VoidCallback onDone;
  const CaptureBar({
    super.key,
    required this.inParts,
    required this.auto,
    required this.shots,
    required this.busy,
    required this.steady,
    required this.onParts,
    required this.onAuto,
    required this.onShutter,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: shots == 0
                ? _CameraSwitch(label: inParts ? 'I delar' : 'Hela', on: inParts, onChanged: onParts, semantics: 'Ta dokumentet i delar')
                : _CameraSwitch(label: 'Auto ${auto ? 'på' : 'av'}', on: auto, onChanged: onAuto, semantics: 'Automatisk bild', above: '$shots ${shots == 1 ? 'bild' : 'bilder'}'),
          ),
          GestureDetector(
            onTap: busy ? null : onShutter,
            child: Semantics(
              button: true,
              label: 'Ta bild',
              child: Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: steady ? _accent : Colors.white, width: 3)),
                child: Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: steady ? _accent : Colors.white),
                  child: busy ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 3)) : null,
                ),
              ),
            ),
          ),
          Expanded(
            child: shots == 0
                ? _CameraSwitch(label: 'Auto ${auto ? 'på' : 'av'}', on: auto, onChanged: onAuto, semantics: 'Automatisk bild')
                : Center(child: FilledButton.tonal(onPressed: busy ? null : onDone, child: const Text('Klar'))),
          ),
        ]),
      );
}

/// A toggle switch on the dark camera with its name under it.
class _CameraSwitch extends StatelessWidget {
  final String label;
  final bool on;
  final ValueChanged<bool> onChanged;
  final String semantics;
  final String? above;
  const _CameraSwitch({required this.label, required this.on, required this.onChanged, required this.semantics, this.above});

  @override
  Widget build(BuildContext context) => Semantics(
        label: semantics,
        toggled: on,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(!on),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (above != null) Text(above!, style: const TextStyle(color: Colors.white, fontSize: 12)),
              ExcludeSemantics(
                child: Switch(
                  value: on,
                  onChanged: onChanged,
                  activeThumbColor: _background,
                  activeTrackColor: _accent,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  trackOutlineColor: WidgetStatePropertyAll(on ? _accent : Colors.white54),
                ),
              ),
              Text(label, style: TextStyle(color: on ? _accent : Colors.white70, fontSize: 13, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
            ]),
          ),
        ),
      );
}
