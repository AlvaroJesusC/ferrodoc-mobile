import 'dart:math' as math;
import 'package:flutter/foundation.dart';

/// Identificador de cada esquina editable del cuadrilátero de recorte (P05).
enum CropCorner {
  topLeft,
  topRight,
  bottomRight,
  bottomLeft,
}

/// Punto normalizado `(x, y)` en el rango `[0.0, 1.0]` independiente de `dart:ui`
/// para poder enviarse de forma segura a un `Isolate`.
@immutable
class CropPoint {
  const CropPoint(this.x, this.y);

  final double x;
  final double y;

  CropPoint clamped() => CropPoint(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));

  double distanceTo(CropPoint other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  Map<String, double> toMap() => {'x': x, 'y': y};

  factory CropPoint.fromMap(Map<String, dynamic> map) {
    return CropPoint(
      (map['x'] as num).toDouble(),
      (map['y'] as num).toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CropPoint &&
          runtimeType == other.runtimeType &&
          (x - other.x).abs() < 1e-6 &&
          (y - other.y).abs() < 1e-6;

  @override
  int get hashCode => Object.hash(
        (x * 10000).round(),
        (y * 10000).round(),
      );
}

/// Cuadrilátero normalizado de 4 esquinas para recorte y corrección de perspectiva (F01).
@immutable
class CropQuad {
  const CropQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  /// Marco completo (sin recorte).
  static const CropQuad full = CropQuad(
    topLeft: CropPoint(0.0, 0.0),
    topRight: CropPoint(1.0, 0.0),
    bottomRight: CropPoint(1.0, 1.0),
    bottomLeft: CropPoint(0.0, 1.0),
  );

  /// Margen sugerido por defecto cuando no se detecta un contorno nítido.
  static const CropQuad defaultInset = CropQuad(
    topLeft: CropPoint(0.05, 0.05),
    topRight: CropPoint(0.95, 0.05),
    bottomRight: CropPoint(0.95, 0.95),
    bottomLeft: CropPoint(0.05, 0.95),
  );

  final CropPoint topLeft;
  final CropPoint topRight;
  final CropPoint bottomRight;
  final CropPoint bottomLeft;

  List<CropPoint> get points => [topLeft, topRight, bottomRight, bottomLeft];

  /// Indica si el cuadrilátero cubre prácticamente todo el cuadro original.
  bool get isFullFrame {
    const eps = 0.006;
    return topLeft.x <= eps &&
        topLeft.y <= eps &&
        topRight.x >= 1.0 - eps &&
        topRight.y <= eps &&
        bottomRight.x >= 1.0 - eps &&
        bottomRight.y >= 1.0 - eps &&
        bottomLeft.x <= eps &&
        bottomLeft.y >= 1.0 - eps;
  }

  /// Área normalizada mediante fórmula del cordón (shoelace).
  double get normalizedArea {
    final pts = points;
    var sum = 0.0;
    for (int i = 0; i < 4; i++) {
      final curr = pts[i];
      final next = pts[(i + 1) % 4];
      sum += (curr.x * next.y) - (next.x * curr.y);
    }
    return sum.abs() * 0.5;
  }

  /// Verifica que las 4 esquinas formen un polígono estrictamente convexo en sentido horario
  /// con un área mínima razonable para evitar recortes invertidos o colapsados.
  bool get isValidConvex {
    if (normalizedArea < 0.04) return false;
    final pts = points;
    for (int i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      final c = pts[(i + 2) % 4];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross <= 1e-5) return false;
    }
    return true;
  }

  /// Retorna una copia con la esquina indicada movida y restringida al rango `[0, 1]`.
  CropQuad withCorner(CropCorner corner, CropPoint point) {
    final clamped = point.clamped();
    return switch (corner) {
      CropCorner.topLeft => CropQuad(
          topLeft: clamped,
          topRight: topRight,
          bottomRight: bottomRight,
          bottomLeft: bottomLeft,
        ),
      CropCorner.topRight => CropQuad(
          topLeft: topLeft,
          topRight: clamped,
          bottomRight: bottomRight,
          bottomLeft: bottomLeft,
        ),
      CropCorner.bottomRight => CropQuad(
          topLeft: topLeft,
          topRight: topRight,
          bottomRight: clamped,
          bottomLeft: bottomLeft,
        ),
      CropCorner.bottomLeft => CropQuad(
          topLeft: topLeft,
          topRight: topRight,
          bottomRight: bottomRight,
          bottomLeft: clamped,
        ),
    };
  }

  /// Rota las coordenadas 90° en sentido horario para acompañar la rotación visual.
  CropQuad rotated90Clockwise() {
    CropPoint rot(CropPoint p) => CropPoint(1.0 - p.y, p.x).clamped();
    return CropQuad(
      topLeft: rot(bottomLeft),
      topRight: rot(topLeft),
      bottomRight: rot(topRight),
      bottomLeft: rot(bottomRight),
    );
  }

  Map<String, dynamic> toMap() => {
        'topLeft': topLeft.toMap(),
        'topRight': topRight.toMap(),
        'bottomRight': bottomRight.toMap(),
        'bottomLeft': bottomLeft.toMap(),
      };

  factory CropQuad.fromMap(Map<String, dynamic> map) {
    return CropQuad(
      topLeft: CropPoint.fromMap(map['topLeft'] as Map<String, dynamic>),
      topRight: CropPoint.fromMap(map['topRight'] as Map<String, dynamic>),
      bottomRight: CropPoint.fromMap(map['bottomRight'] as Map<String, dynamic>),
      bottomLeft: CropPoint.fromMap(map['bottomLeft'] as Map<String, dynamic>),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CropQuad &&
          runtimeType == other.runtimeType &&
          topLeft == other.topLeft &&
          topRight == other.topRight &&
          bottomRight == other.bottomRight &&
          bottomLeft == other.bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);
}
