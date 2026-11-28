import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:ferrodoc_app/features/documentos/domain/models/crop_quad.dart';

/// Contrato para procesamiento fuera del hilo UI (Isolate) de hojas escaneadas (F01).
abstract interface class DocumentImageProcessor {
  /// Analiza una foto capturada y propone el cuadrilátero de bordes del documento.
  Future<CropQuad> detectarBordes(String imagePath);

  /// Aplica orientación EXIF, rotación real en grados y recorte/corrección de perspectiva,
  /// escribiendo el archivo JPEG final en [rutaDestino].
  Future<String> procesarHoja({
    required String rutaOrigen,
    required String rutaDestino,
    required int rotacionGrados,
    CropQuad? cropQuad,
  });

  /// Rota físicamente los píxeles de una imagen codificada y devuelve el JPEG rotado.
  Future<Uint8List> rotarImagenBytes(Uint8List bytes, int rotacionGrados);
}

/// Implementación real basada en `package:image` ejecutada siempre en `Isolate.run`.
class IsolateDocumentImageProcessor implements DocumentImageProcessor {
  const IsolateDocumentImageProcessor();

  @override
  Future<CropQuad> detectarBordes(String imagePath) async {
    final file = File(imagePath);
    if (!file.existsSync()) {
      return CropQuad.defaultInset;
    }

    try {
      final bytes = await file.readAsBytes();
      if (bytes.length < 100) {
        return CropQuad.defaultInset;
      }
      return await Isolate.run(() => _detectDocumentQuadInIsolate(bytes));
    } catch (_) {
      return CropQuad.defaultInset;
    }
  }

  @override
  Future<String> procesarHoja({
    required String rutaOrigen,
    required String rutaDestino,
    required int rotacionGrados,
    CropQuad? cropQuad,
  }) async {
    final sourceFile = File(rutaOrigen);
    if (!sourceFile.existsSync()) {
      throw FileSystemException('Archivo origen inexistente', rutaOrigen);
    }

    final bytes = await sourceFile.readAsBytes();
    final rotNorm = ((rotacionGrados % 360) + 360) % 360;

    // Si es un archivo mínimo de prueba/placeholder (<100 bytes), copiar sin decodificar
    if (bytes.length < 100) {
      await File(rutaDestino).writeAsBytes(bytes, flush: true);
      return rutaDestino;
    }

    try {
      final processedBytes = await Isolate.run(
        () => _processImageInIsolate(
          bytes: bytes,
          rotacionGrados: rotNorm,
          cropQuad: cropQuad,
        ),
      );

      final targetFile = File(rutaDestino);
      await targetFile.writeAsBytes(processedBytes, flush: true);
      return targetFile.path;
    } catch (_) {
      // Fallback seguro: nunca bloquear el guardado si el JPEG tiene metadata EXIF atípica
      final copied = await sourceFile.copy(rutaDestino);
      return copied.path;
    }
  }

  @override
  Future<Uint8List> rotarImagenBytes(
    Uint8List bytes,
    int rotacionGrados,
  ) async {
    final rotNorm = ((rotacionGrados % 360) + 360) % 360;
    if (rotNorm == 0 || bytes.length < 100) return bytes;

    return Isolate.run(() {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      final oriented = img.bakeOrientation(decoded);
      final rotated = img.copyRotate(oriented, angle: rotNorm);
      return Uint8List.fromList(img.encodeJpg(rotated, quality: 88));
    });
  }
}

/// Detecta de forma ligera el contorno principal del documento contrastado sobre el fondo.
CropQuad _detectDocumentQuadInIsolate(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return CropQuad.defaultInset;

  final oriented = img.bakeOrientation(decoded);
  const maxDim = 220;
  final scale = oriented.width >= oriented.height
      ? maxDim / oriented.width
      : maxDim / oriented.height;
  final small = scale < 1.0
      ? img.copyResize(
          oriented,
          width: math.max(32, (oriented.width * scale).round()),
          height: math.max(32, (oriented.height * scale).round()),
        )
      : oriented;

  final w = small.width;
  final h = small.height;
  if (w < 24 || h < 24) return CropQuad.defaultInset;

  // 1. Estimar color promedio del marco exterior (mesa / fondo)
  var bgR = 0.0;
  var bgG = 0.0;
  var bgB = 0.0;
  var bgCount = 0;
  final marginX = math.max(2, (w * 0.03).round());
  final marginY = math.max(2, (h * 0.03).round());

  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final isBorder =
          x < marginX || x >= w - marginX || y < marginY || y >= h - marginY;
      if (!isBorder) continue;
      final p = small.getPixel(x, y);
      bgR += p.r;
      bgG += p.g;
      bgB += p.b;
      bgCount++;
    }
  }
  if (bgCount == 0) return CropQuad.defaultInset;
  bgR /= bgCount;
  bgG /= bgCount;
  bgB /= bgCount;

  // 2. Calcular distancia al fondo y construir mapa de densidad de primer plano
  final mask = Uint8List(w * h);
  final rowHits = Int32List(h);
  final colHits = Int32List(w);
  var totalHits = 0;

  for (int y = marginY; y < h - marginY; y++) {
    for (int x = marginX; x < w - marginX; x++) {
      final p = small.getPixel(x, y);
      final dr = (p.r - bgR).abs();
      final dg = (p.g - bgG).abs();
      final db = (p.b - bgB).abs();
      final diff = (dr + dg + db) / 3.0;
      if (diff > 28.0) {
        mask[y * w + x] = 1;
        rowHits[y]++;
        colHits[x]++;
        totalHits++;
      }
    }
  }

  final fillRatio = totalHits / (w * h);
  if (fillRatio < 0.14 || fillRatio > 0.94) {
    return CropQuad.defaultInset;
  }

  // 3. Filtrar ruido usando filas/columnas con cobertura significativa (>= 15%)
  final minRowDensity = (w * 0.15).round();
  final minColDensity = (h * 0.15).round();
  var minY = h;
  var maxY = 0;
  var minX = w;
  var maxX = 0;

  for (int y = marginY; y < h - marginY; y++) {
    if (rowHits[y] >= minRowDensity) {
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  for (int x = marginX; x < w - marginX; x++) {
    if (colHits[x] >= minColDensity) {
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
    }
  }

  if (maxX <= minX + 10 || maxY <= minY + 10) {
    return CropQuad.defaultInset;
  }

  // 4. Buscar las 4 esquinas extremas dentro del bounding box filtrado
  CropPoint tl = CropPoint(minX / w, minY / h);
  CropPoint tr = CropPoint(maxX / w, minY / h);
  CropPoint br = CropPoint(maxX / w, maxY / h);
  CropPoint bl = CropPoint(minX / w, maxY / h);

  var minSum = 1 << 30;
  var maxSum = -1;
  var maxDiff = -(1 << 30);
  var minDiff = 1 << 30;

  for (int y = minY; y <= maxY; y++) {
    for (int x = minX; x <= maxX; x++) {
      if (mask[y * w + x] == 0) continue;
      final sum = x + y;
      final diff = x - y;
      if (sum < minSum) {
        minSum = sum;
        tl = CropPoint(x / w, y / h);
      }
      if (sum > maxSum) {
        maxSum = sum;
        br = CropPoint(x / w, y / h);
      }
      if (diff > maxDiff) {
        maxDiff = diff;
        tr = CropPoint(x / w, y / h);
      }
      if (diff < minDiff) {
        minDiff = diff;
        bl = CropPoint(x / w, y / h);
      }
    }
  }

  final candidate = CropQuad(
    topLeft: tl.clamped(),
    topRight: tr.clamped(),
    bottomRight: br.clamped(),
    bottomLeft: bl.clamped(),
  );

  if (!candidate.isValidConvex ||
      candidate.normalizedArea < 0.16 ||
      candidate.normalizedArea > 0.96) {
    return CropQuad.defaultInset;
  }

  return candidate;
}

/// Decodifica, normaliza tamaño máximo para evitar OOM en cámaras de alta resolución,
/// corrige orientación EXIF, rota y aplica recorte/corrección de perspectiva real.
Uint8List _processImageInIsolate({
  required Uint8List bytes,
  required int rotacionGrados,
  CropQuad? cropQuad,
}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;

  var work = img.bakeOrientation(decoded);

  // Reducir antes de rotar/recortar si supera 1800px para máxima velocidad y baja RAM
  const maxWorkSide = 1800;
  final longest = math.max(work.width, work.height);
  if (longest > maxWorkSide) {
    final scale = maxWorkSide / longest;
    work = img.copyResize(
      work,
      width: math.max(16, (work.width * scale).round()),
      height: math.max(16, (work.height * scale).round()),
    );
  }

  if (rotacionGrados != 0) {
    work = img.copyRotate(work, angle: rotacionGrados);
  }

  if (cropQuad != null && !cropQuad.isFullFrame && cropQuad.isValidConvex) {
    work = _warpPerspectiveCrop(work, cropQuad);
  }

  return Uint8List.fromList(img.encodeJpg(work, quality: 86));
}

/// Aplica corrección de perspectiva proyectiva (homografía 3x3) desde las 4 esquinas
/// normalizadas hacia una hoja rectangular enderezada con interpolación bilineal.
img.Image _warpPerspectiveCrop(img.Image src, CropQuad quad) {
  final w = src.width.toDouble();
  final h = src.height.toDouble();

  final tlx = quad.topLeft.x * (w - 1);
  final tly = quad.topLeft.y * (h - 1);
  final trx = quad.topRight.x * (w - 1);
  final try_ = quad.topRight.y * (h - 1);
  final brx = quad.bottomRight.x * (w - 1);
  final bry = quad.bottomRight.y * (h - 1);
  final blx = quad.bottomLeft.x * (w - 1);
  final bly = quad.bottomLeft.y * (h - 1);

  final topWidth = math.sqrt(math.pow(trx - tlx, 2) + math.pow(try_ - tly, 2));
  final bottomWidth =
      math.sqrt(math.pow(brx - blx, 2) + math.pow(bry - bly, 2));
  final leftHeight =
      math.sqrt(math.pow(blx - tlx, 2) + math.pow(bly - tly, 2));
  final rightHeight =
      math.sqrt(math.pow(brx - trx, 2) + math.pow(bry - try_, 2));

  var outW = math.max(topWidth, bottomWidth).round().clamp(16, 1600);
  var outH = math.max(leftHeight, rightHeight).round().clamp(16, 1600);

  // Limitar lado mayor a 1600px preservando relación de aspecto
  const maxSide = 1600;
  if (outW > maxSide || outH > maxSide) {
    final factor = maxSide / math.max(outW, outH);
    outW = math.max(16, (outW * factor).round());
    outH = math.max(16, (outH * factor).round());
  }

  // Matriz homográfica H que mapea destino [0..outW-1, 0..outH-1] -> origen (quad)
  final hMatrix = _computeHomography(
    dstPts: [
      (0.0, 0.0),
      (outW - 1.0, 0.0),
      (outW - 1.0, outH - 1.0),
      (0.0, outH - 1.0),
    ],
    srcPts: [
      (tlx, tly),
      (trx, try_),
      (brx, bry),
      (blx, bly),
    ],
  );

  if (hMatrix == null) {
    // Fallback seguro a recorte rectangular si el sistema es singular
    final minX = [tlx, trx, brx, blx].reduce(math.min).floor().clamp(0, src.width - 1);
    final maxX = [tlx, trx, brx, blx].reduce(math.max).ceil().clamp(minX + 1, src.width);
    final minY = [tly, try_, bry, bly].reduce(math.min).floor().clamp(0, src.height - 1);
    final maxY = [tly, try_, bry, bly].reduce(math.max).ceil().clamp(minY + 1, src.height);
    return img.copyCrop(
      src,
      x: minX,
      y: minY,
      width: maxX - minX,
      height: maxY - minY,
    );
  }

  final out = img.Image(width: outW, height: outH);
  final maxSrcX = src.width - 1;
  final maxSrcY = src.height - 1;

  final h0 = hMatrix[0];
  final h1 = hMatrix[1];
  final h2 = hMatrix[2];
  final h3 = hMatrix[3];
  final h4 = hMatrix[4];
  final h5 = hMatrix[5];
  final h6 = hMatrix[6];
  final h7 = hMatrix[7];

  for (int y = 0; y < outH; y++) {
    for (int x = 0; x < outW; x++) {
      final denom = h6 * x + h7 * y + 1.0;
      if (denom.abs() < 1e-8) continue;
      final sx = ((h0 * x + h1 * y + h2) / denom).clamp(0.0, maxSrcX.toDouble());
      final sy = ((h3 * x + h4 * y + h5) / denom).clamp(0.0, maxSrcY.toDouble());

      final x0 = sx.floor();
      final y0 = sy.floor();
      final x1 = math.min(x0 + 1, maxSrcX);
      final y1 = math.min(y0 + 1, maxSrcY);
      final fx = sx - x0;
      final fy = sy - y0;

      final p00 = src.getPixel(x0, y0);
      final p10 = src.getPixel(x1, y0);
      final p01 = src.getPixel(x0, y1);
      final p11 = src.getPixel(x1, y1);

      final w00 = (1.0 - fx) * (1.0 - fy);
      final w10 = fx * (1.0 - fy);
      final w01 = (1.0 - fx) * fy;
      final w11 = fx * fy;

      final r = (p00.r * w00 + p10.r * w10 + p01.r * w01 + p11.r * w11).round();
      final g = (p00.g * w00 + p10.g * w10 + p01.g * w01 + p11.g * w11).round();
      final b = (p00.b * w00 + p10.b * w10 + p01.b * w01 + p11.b * w11).round();

      out.setPixelRgb(x, y, r, g, b);
    }
  }

  return out;
}

/// Resuelve los 8 coeficientes de la matriz de homografía 3x3 (con h8 = 1)
/// mediante eliminación gaussiana con pivoteo parcial.
List<double>? _computeHomography({
  required List<(double, double)> dstPts,
  required List<(double, double)> srcPts,
}) {
  final a = List.generate(8, (_) => List<double>.filled(9, 0.0));

  for (int i = 0; i < 4; i++) {
    final (dx, dy) = dstPts[i];
    final (sx, sy) = srcPts[i];
    final r1 = i * 2;
    final r2 = r1 + 1;

    a[r1][0] = dx;
    a[r1][1] = dy;
    a[r1][2] = 1.0;
    a[r1][6] = -sx * dx;
    a[r1][7] = -sx * dy;
    a[r1][8] = sx;

    a[r2][3] = dx;
    a[r2][4] = dy;
    a[r2][5] = 1.0;
    a[r2][6] = -sy * dx;
    a[r2][7] = -sy * dy;
    a[r2][8] = sy;
  }

  for (int col = 0; col < 8; col++) {
    var pivotRow = col;
    var maxVal = a[col][col].abs();
    for (int row = col + 1; row < 8; row++) {
      final val = a[row][col].abs();
      if (val > maxVal) {
        maxVal = val;
        pivotRow = row;
      }
    }
    if (maxVal < 1e-10) return null;

    if (pivotRow != col) {
      final tmp = a[col];
      a[col] = a[pivotRow];
      a[pivotRow] = tmp;
    }

    final pivot = a[col][col];
    for (int c = col; c < 9; c++) {
      a[col][c] /= pivot;
    }

    for (int row = 0; row < 8; row++) {
      if (row == col) continue;
      final factor = a[row][col];
      if (factor == 0.0) continue;
      for (int c = col; c < 9; c++) {
        a[row][c] -= factor * a[col][c];
      }
    }
  }

  return List<double>.generate(8, (i) => a[i][8]);
}

/// Provider del procesador de imágenes de documentos en Isolate.
final documentImageProcessorProvider = Provider<DocumentImageProcessor>((ref) {
  return const IsolateDocumentImageProcessor();
});
