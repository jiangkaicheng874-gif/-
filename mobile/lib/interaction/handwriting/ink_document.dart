import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

const inkSize = ui.Size(1000, 680);

enum InkTool { pen, eraser }

@immutable
class InkPoint {
  const InkPoint(this.position, this.pressure);

  final ui.Offset position;
  final double? pressure;
}

@immutable
class InkStroke {
  InkStroke(this.color, this.width, Iterable<InkPoint> points)
      : points = List.unmodifiable(points) {
    var left = this.points.first.position.dx;
    var right = left;
    var top = this.points.first.position.dy;
    var bottom = top;
    for (final point in this.points.skip(1)) {
      left = math.min(left, point.position.dx);
      right = math.max(right, point.position.dx);
      top = math.min(top, point.position.dy);
      bottom = math.max(bottom, point.position.dy);
    }
    bounds = ui.Rect.fromLTRB(left, top, right, bottom).inflate(width);
  }

  final ui.Color color;
  final double width;
  final List<InkPoint> points;
  late final ui.Rect bounds;
}

class InkDocument extends ChangeNotifier {
  final toolsChanged = ChangeNotifier();
  final _undo = <List<InkStroke>>[];
  final _redo = <List<InkStroke>>[];
  List<InkStroke> _strokes = const [];
  final _active = <InkPoint>[];
  List<InkStroke>? _beforeErase;
  ui.Picture? _completedInk;
  int? _pointer;
  bool _penPointer = false;
  Duration? _lastPenEvent;
  ui.Offset? _lastErasePosition;
  InkTool _tool = InkTool.pen;
  ui.Color _color = const ui.Color(0xff151b23);
  double _width = 5;
  bool _penOnly = false;

  int revision = 0;

  List<InkStroke> get strokes => _strokes;
  InkTool get tool => _tool;
  ui.Color get color => _color;
  double get width => _width;
  bool get penOnly => _penOnly;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void selectTool(InkTool value) {
    finishGesture();
    _tool = value;
    toolsChanged.notifyListeners();
  }

  void selectColor(ui.Color value) {
    finishGesture();
    _color = value;
    _tool = InkTool.pen;
    toolsChanged.notifyListeners();
  }

  void selectWidth(double value) {
    finishGesture();
    _width = value;
    _tool = InkTool.pen;
    toolsChanged.notifyListeners();
  }

  void setPenOnly(bool value) {
    finishGesture();
    _penOnly = value;
    toolsChanged.notifyListeners();
  }

  static bool _isPen(PointerEvent event) =>
      event.kind == ui.PointerDeviceKind.stylus ||
      event.kind == ui.PointerDeviceKind.invertedStylus;

  void hover(PointerHoverEvent event) {
    if (_isPen(event)) _lastPenEvent = event.timeStamp;
  }

  void start(PointerDownEvent event) {
    final pen = _isPen(event);
    if (!pen) {
      if (_penOnly || event.kind != ui.PointerDeviceKind.touch) return;
      final lastPen = _lastPenEvent;
      if (_penPointer ||
          (lastPen != null &&
              (event.timeStamp - lastPen).abs() <
                  const Duration(milliseconds: 250))) {
        return;
      }
    }
    if (_pointer != null) {
      if (!pen || _penPointer) return;
      // A pen takes precedence over a still-active touch on the drawing area.
      _cancelTouch();
    }
    _pointer = event.pointer;
    _penPointer = pen;
    if (pen) _lastPenEvent = event.timeStamp;
    if (_tool == InkTool.eraser) {
      _eraseAt(event.localPosition);
    } else {
      _appendPoint(event);
    }
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (_penPointer) _lastPenEvent = event.timeStamp;
    if (_tool == InkTool.eraser) {
      _eraseAt(event.localPosition);
    } else {
      _appendPoint(event);
    }
  }

  void end(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    if (_penPointer) _lastPenEvent = event.timeStamp;
    if (_tool == InkTool.eraser) {
      _eraseAt(event.localPosition);
    }
    if (_active.isNotEmpty) {
      final position = _clampPoint(event.localPosition);
      if ((position - _active.last.position).distanceSquared >= 0.6) {
        // Pointer-up pressure is frequently zero. Retain the last width.
        _active.add(InkPoint(position, _active.last.pressure));
      }
    }
    finishGesture();
  }

  void cancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    if (_penPointer) {
      _lastPenEvent = event.timeStamp;
      finishGesture();
    } else {
      _cancelTouch();
    }
  }

  void finishGesture() {
    if (_pointer == null) return;
    final before = _beforeErase;
    if (_active.isNotEmpty) {
      final previous = _strokes;
      _replace([...previous, InkStroke(_color, _width, _active)]);
      _remember(previous);
    } else if (before != null) {
      _remember(before);
    }
    _resetGesture();
    notifyListeners();
    toolsChanged.notifyListeners();
  }

  void _cancelTouch() {
    if (_beforeErase case final List<InkStroke> previous) _replace(previous);
    _resetGesture();
    notifyListeners();
  }

  void _resetGesture() {
    _active.clear();
    _beforeErase = null;
    _lastErasePosition = null;
    _pointer = null;
    _penPointer = false;
  }

  void _appendPoint(PointerEvent event) {
    final position = _clampPoint(event.localPosition);
    if (_active.isNotEmpty &&
        (position - _active.last.position).distanceSquared < 0.6) {
      return;
    }
    final range = event.pressureMax - event.pressureMin;
    final pressure = _penPointer && range > 0 && event.pressure > 0
        ? ((event.pressure - event.pressureMin) / range).clamp(0.0, 1.0)
        : null;
    _active.add(InkPoint(position, pressure));
    notifyListeners();
  }

  ui.Offset _clampPoint(ui.Offset p) => ui.Offset(
        p.dx.clamp(0.0, inkSize.width),
        p.dy.clamp(0.0, inkSize.height),
      );

  void _eraseAt(ui.Offset position) {
    final end = _clampPoint(position);
    final start = _lastErasePosition ?? end;
    _lastErasePosition = end;
    const radius = 14.0;
    final region = ui.Rect.fromPoints(start, end).inflate(radius);
    final remaining = _strokes.where((stroke) {
      return !region.overlaps(stroke.bounds) ||
          !_touchesStroke(stroke, start, end, radius);
    }).toList();
    if (remaining.length == _strokes.length) return;
    _beforeErase ??= _strokes;
    _replace(remaining);
    notifyListeners();
  }

  static bool _touchesStroke(
      InkStroke stroke, ui.Offset start, ui.Offset end, double radius) {
    final points = stroke.points;
    final limit = radius + stroke.width / 2;
    if (points.length == 1) {
      return _pointSegment(points.first.position, start, end) <= limit * limit;
    }
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1].position;
      final b = points[i].position;
      if (_segmentDistance(a, b, start, end) <= limit * limit) return true;
    }
    return false;
  }

  static double _segmentDistance(
      ui.Offset a, ui.Offset b, ui.Offset c, ui.Offset d) {
    double cross(ui.Offset u, ui.Offset v) => u.dx * v.dy - u.dy * v.dx;
    if (cross(b - a, c - a) * cross(b - a, d - a) < 0 &&
        cross(d - c, a - c) * cross(d - c, b - c) < 0) {
      return 0;
    }
    return math.min(
      math.min(_pointSegment(a, c, d), _pointSegment(b, c, d)),
      math.min(_pointSegment(c, a, b), _pointSegment(d, a, b)),
    );
  }

  static double _pointSegment(ui.Offset p, ui.Offset a, ui.Offset b) {
    final delta = b - a;
    final length = delta.distanceSquared;
    if (length == 0) return (p - a).distanceSquared;
    final relative = p - a;
    final projection =
        (relative.dx * delta.dx + relative.dy * delta.dy) / length;
    return (p - (a + delta * projection.clamp(0.0, 1.0))).distanceSquared;
  }

  void _remember(List<InkStroke> previous) {
    _undo.add(previous);
    if (_undo.length > 64) _undo.removeAt(0);
    _redo.clear();
  }

  void _replace(List<InkStroke> value) {
    _strokes = List.unmodifiable(value);
    revision++;
    _completedInk?.dispose();
    _completedInk = null;
  }

  void undo() {
    finishGesture();
    if (!canUndo) return;
    _redo.add(_strokes);
    _replace(_undo.removeLast());
    _publish();
  }

  void redo() {
    finishGesture();
    if (!canRedo) return;
    _undo.add(_strokes);
    _replace(_redo.removeLast());
    _publish();
  }

  void clear() {
    finishGesture();
    if (_strokes.isEmpty) return;
    _remember(_strokes);
    _replace(const []);
    _publish();
  }

  void _publish() {
    notifyListeners();
    toolsChanged.notifyListeners();
  }

  Map<String, Object?> toJson() {
    double compact(double x) => (x * 10).round() / 10;
    return {
      'version': 1,
      'width': inkSize.width.toInt(),
      'height': inkSize.height.toInt(),
      'strokes': [
        for (final stroke in _strokes)
          {
            'color': stroke.color.toARGB32(),
            'width': stroke.width,
            'points': [
              for (final point in stroke.points)
                [
                  compact(point.position.dx),
                  compact(point.position.dy),
                  point.pressure
                ],
            ],
          },
      ],
    };
  }

  void restore(Map ink) {
    if (ink['version'] != 1 || ink['width'] != 1000 || ink['height'] != 680) {
      throw const FormatException('不支持的画布尺寸');
    }
    final rows = ink['strokes'] as List;
    var count = 0;
    final strokes = <InkStroke>[];
    for (final row in rows.cast<Map>()) {
      final points = <InkPoint>[];
      for (final point in (row['points'] as List).cast<List>()) {
        final position = ui.Offset(
            (point[0] as num).toDouble(), (point[1] as num).toDouble());
        final pressure = (point[2] as num?)?.toDouble();
        if (!position.isFinite || (pressure != null && !pressure.isFinite)) {
          throw const FormatException('笔迹坐标无效');
        }
        points.add(InkPoint(_clampPoint(position), pressure));
      }
      count += points.length;
      final width = (row['width'] as num).toDouble();
      if (points.isEmpty || count > 48000 || width < 1 || width > 20) {
        throw const FormatException('笔迹过多或格式无效');
      }
      strokes.add(InkStroke(ui.Color(row['color'] as int), width, points));
    }
    _resetGesture();
    _undo.clear();
    _redo.clear();
    _replace(strokes);
    _publish();
  }

  Future<Uint8List> exportPng() async {
    finishGesture();
    if (strokes.isEmpty) throw StateError('画布为空');
    final paper = ui.Offset.zero & inkSize;
    final cropped = strokes
        .map((stroke) => stroke.bounds)
        .reduce((a, b) => a.expandToInclude(b))
        .inflate(24)
        .intersect(paper);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    canvas.translate(-cropped.left, -cropped.top);
    paint(canvas);
    final picture = recorder.endRecording();
    try {
      final image =
          await picture.toImage(cropped.width.ceil(), cropped.height.ceil());
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('无法导出板书图片');
        return bytes.buffer
            .asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void paint(ui.Canvas canvas) {
    if (_completedInk == null) {
      final recorder = ui.PictureRecorder();
      final completed = ui.Canvas(recorder);
      for (final stroke in _strokes) {
        _draw(completed, stroke.points, stroke.color, stroke.width);
      }
      _completedInk = recorder.endRecording();
    }
    canvas.drawPicture(_completedInk!);
    if (_active.isNotEmpty) _draw(canvas, _active, _color, _width);
  }

  static void _draw(
      ui.Canvas canvas, List<InkPoint> points, ui.Color color, double width) {
    final paint = ui.Paint()
      ..color = color
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeWidth = width;
    double widthAt(InkPoint point) =>
        width * (point.pressure == null ? 1 : 0.55 + point.pressure! * 0.9);
    if (points.length == 1) {
      canvas.drawCircle(
          points.first.position, widthAt(points.first) / 2, paint);
      return;
    }
    paint.style = ui.PaintingStyle.stroke;
    var previous = points.first;
    var from = previous.position;
    final path = ui.Path()..moveTo(from.dx, from.dy);
    final variable = points.any((point) => point.pressure != null);
    for (final point in points.skip(1)) {
      final midpoint = (previous.position + point.position) / 2;
      final segment = variable ? (ui.Path()..moveTo(from.dx, from.dy)) : path;
      segment.quadraticBezierTo(
          previous.position.dx, previous.position.dy, midpoint.dx, midpoint.dy);
      if (variable) {
        paint.strokeWidth = (widthAt(previous) + widthAt(point)) / 2;
        canvas.drawPath(segment, paint);
      }
      previous = point;
      from = midpoint;
    }
    if (variable) {
      paint.strokeWidth = widthAt(previous);
      canvas.drawLine(from, previous.position, paint);
    } else {
      path.lineTo(previous.position.dx, previous.position.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  void dispose() {
    _completedInk?.dispose();
    toolsChanged.dispose();
    super.dispose();
  }
}
