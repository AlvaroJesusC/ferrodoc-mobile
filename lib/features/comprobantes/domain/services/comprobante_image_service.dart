import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ferrodoc_app/features/configuracion/domain/models/configuracion_negocio.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/venta.dart';

/// Contrato para generar comprobantes digitales en formato Imagen PNG real (F11 / P17).
abstract interface class ComprobanteImageService {
  /// Renderiza el comprobante a bytes PNG de alta legibilidad.
  Future<Uint8List> generarImagenBytes({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  });

  /// Genera y persiste el comprobante PNG en `[cacheDir]/comprobantes/{numeroVenta}.png`.
  Future<String> generarYGuardarImagen({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  });
}

/// Implementación local offline que dibuja el tique de venta en PNG usando `dart:ui`.
class CanvasComprobanteImageService implements ComprobanteImageService {
  const CanvasComprobanteImageService();

  static const double _ticketWidth = 720.0;
  static const double _padding = 40.0;

  @override
  Future<Uint8List> generarImagenBytes({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) async {
    ui.Image? logoImg;
    if (configuracion.logoPath != null && configuracion.logoPath!.isNotEmpty) {
      final logoFile = File(configuracion.logoPath!);
      if (logoFile.existsSync()) {
        try {
          final raw = await logoFile.readAsBytes();
          final codec = await ui.instantiateImageCodec(
            raw,
            targetWidth: 120,
            targetHeight: 120,
          );
          final frame = await codec.getNextFrame();
          logoImg = frame.image;
        } catch (_) {}
      }
    }

    final fechaStr =
        '${venta.creadoEn.day.toString().padLeft(2, '0')}/${venta.creadoEn.month.toString().padLeft(2, '0')}/${venta.creadoEn.year} '
        '${venta.creadoEn.hour.toString().padLeft(2, '0')}:${venta.creadoEn.minute.toString().padLeft(2, '0')}';

    // 1. Calcular altura dinámica según líneas de productos y bloques opcionales
    var estimatedHeight = 620.0 + (venta.lineas.length * 64.0);
    if (logoImg != null) estimatedHeight += 120.0;
    if (venta.anulada) estimatedHeight += 110.0;
    if (venta.cliente != null) estimatedHeight += 48.0;
    if (venta.descuentoMonto > 0) estimatedHeight += 40.0;
    if (venta.metodoPago.esEfectivo) estimatedHeight += 72.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const contentWidth = _ticketWidth - (_padding * 2);

    // Fondo blanco del ticket
    canvas.drawRect(
      Rect.fromLTWH(0, 0, _ticketWidth, estimatedHeight),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    // Franja superior corporativa naranja de Ferretería AYM
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _ticketWidth, 14),
      Paint()..color = const Color(0xFFF97316),
    );

    var y = 44.0;

    // Logo si existe
    if (logoImg != null) {
      const logoSize = 96.0;
      final dst = Rect.fromLTWH(
        (_ticketWidth - logoSize) / 2,
        y,
        logoSize,
        logoSize,
      );
      final src = Rect.fromLTWH(
        0,
        0,
        logoImg.width.toDouble(),
        logoImg.height.toDouble(),
      );
      canvas.drawImageRect(logoImg, src, dst, Paint());
      logoImg.dispose();
      y += logoSize + 18;
    }

    // Cabecera negocio
    y = _drawCenteredText(
      canvas,
      configuracion.nombre,
      y,
      contentWidth,
      const TextStyle(
        color: Color(0xFFF97316),
        fontSize: 34,
        fontWeight: FontWeight.w900,
      ),
    );
    y += 6;
    y = _drawCenteredText(
      canvas,
      'RUC: ${configuracion.ruc}',
      y,
      contentWidth,
      const TextStyle(
        color: Color(0xFF0F172A),
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    );
    y += 4;
    if (configuracion.direccion.isNotEmpty) {
      y = _drawCenteredText(
        canvas,
        configuracion.direccion,
        y,
        contentWidth,
        const TextStyle(color: Color(0xFF475569), fontSize: 19),
      );
      y += 4;
    }
    if (configuracion.telefono.isNotEmpty) {
      y = _drawCenteredText(
        canvas,
        'Tel: ${configuracion.telefono}',
        y,
        contentWidth,
        const TextStyle(color: Color(0xFF475569), fontSize: 19),
      );
    }

    y += 20;
    y = _drawDashedLine(canvas, y);
    y += 20;

    // Sello de venta anulada si corresponde
    if (venta.anulada) {
      final boxRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(_padding, y, contentWidth, 84),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        boxRect,
        Paint()..color = const Color(0xFFFEE2E2),
      );
      canvas.drawRRect(
        boxRect,
        Paint()
          ..color = const Color(0xFFDC2626)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      _drawCenteredText(
        canvas,
        'VENTA ANULADA',
        y + 14,
        contentWidth,
        const TextStyle(
          color: Color(0xFFDC2626),
          fontSize: 24,
          fontWeight: FontWeight.w900,
        ),
      );
      if (venta.motivoAnulacion != null && venta.motivoAnulacion!.isNotEmpty) {
        _drawCenteredText(
          canvas,
          'Motivo: ${venta.motivoAnulacion}',
          y + 48,
          contentWidth - 16,
          const TextStyle(color: Color(0xFF991B1B), fontSize: 17),
        );
      }
      y += 104;
    }

    // Datos de la venta
    y = _drawKeyValueRow(
      canvas,
      'NOTA DE VENTA',
      venta.numeroVenta,
      y,
      contentWidth,
      leftStyle: const TextStyle(
        color: Color(0xFF64748B),
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
      rightStyle: const TextStyle(
        color: Color(0xFF0F172A),
        fontSize: 24,
        fontWeight: FontWeight.w900,
      ),
    );
    y += 6;
    y = _drawLeftText(
      canvas,
      'Fecha: $fechaStr',
      y,
      contentWidth,
      const TextStyle(color: Color(0xFF475569), fontSize: 19),
    );
    if (venta.cliente?.nombre != null && venta.cliente!.nombre!.isNotEmpty) {
      y += 6;
      y = _drawLeftText(
        canvas,
        'Cliente: ${venta.cliente!.nombre}',
        y,
        contentWidth,
        const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    y += 18;
    y = _drawDashedLine(canvas, y);
    y += 18;

    // Líneas de productos
    for (final linea in venta.lineas) {
      y = _drawKeyValueRow(
        canvas,
        '${linea.cantidad}x ${linea.nombre}',
        linea.subtotalFormateado,
        y,
        contentWidth,
        leftStyle: const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 21,
          fontWeight: FontWeight.w600,
        ),
        rightStyle: const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 21,
          fontWeight: FontWeight.w800,
        ),
      );
      y += 10;
    }

    y += 10;
    y = _drawDashedLine(canvas, y);
    y += 18;

    // Totales
    y = _drawKeyValueRow(
      canvas,
      'Subtotal',
      venta.subtotalFormateado,
      y,
      contentWidth,
      leftStyle: const TextStyle(color: Color(0xFF475569), fontSize: 20),
      rightStyle: const TextStyle(color: Color(0xFF0F172A), fontSize: 20),
    );
    if (venta.descuentoMonto > 0) {
      y += 8;
      y = _drawKeyValueRow(
        canvas,
        'Descuento',
        '- S/ ${venta.descuentoMonto.toStringAsFixed(2)}',
        y,
        contentWidth,
        leftStyle: const TextStyle(color: Color(0xFFDC2626), fontSize: 20),
        rightStyle: const TextStyle(
          color: Color(0xFFDC2626),
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      );
    }
    y += 12;
    y = _drawKeyValueRow(
      canvas,
      'TOTAL',
      venta.totalFormateado,
      y,
      contentWidth,
      leftStyle: const TextStyle(
        color: Color(0xFF0F172A),
        fontSize: 28,
        fontWeight: FontWeight.w900,
      ),
      rightStyle: const TextStyle(
        color: Color(0xFFF97316),
        fontSize: 30,
        fontWeight: FontWeight.w900,
      ),
    );
    y += 12;
    y = _drawLeftText(
      canvas,
      'Método de pago: ${venta.metodoPago.etiqueta}',
      y,
      contentWidth,
      const TextStyle(color: Color(0xFF475569), fontSize: 19),
    );
    if (venta.metodoPago.esEfectivo) {
      y += 6;
      y = _drawKeyValueRow(
        canvas,
        'Recibido: ${venta.montoRecibidoFormateado}',
        'Vuelto: ${venta.vueltoFormateado}',
        y,
        contentWidth,
        leftStyle: const TextStyle(color: Color(0xFF475569), fontSize: 19),
        rightStyle: const TextStyle(
          color: Color(0xFF059669),
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    y += 20;
    y = _drawDashedLine(canvas, y);
    y += 20;

    y = _drawCenteredText(
      canvas,
      configuracion.mensajePie,
      y,
      contentWidth,
      const TextStyle(
        color: Color(0xFF475569),
        fontSize: 20,
        fontStyle: FontStyle.italic,
      ),
    );

    final finalHeight = (y + 44).ceil().clamp(400, 4000);
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(_ticketWidth.toInt(), finalHeight);
    final byteData = await rendered.toByteData(format: ui.ImageByteFormat.png);
    rendered.dispose();
    picture.dispose();

    if (byteData == null) {
      throw const FormatException('No se pudo generar la imagen PNG del comprobante');
    }
    return byteData.buffer.asUint8List();
  }

  double _drawCenteredText(
    Canvas canvas,
    String text,
    double y,
    double maxWidth,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

    final dx = (_ticketWidth - painter.width) / 2;
    painter.paint(canvas, Offset(dx, y));
    return y + painter.height;
  }

  double _drawLeftText(
    Canvas canvas,
    String text,
    double y,
    double maxWidth,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

    painter.paint(canvas, Offset(_padding, y));
    return y + painter.height;
  }

  double _drawKeyValueRow(
    Canvas canvas,
    String left,
    String right,
    double y,
    double maxWidth, {
    required TextStyle leftStyle,
    required TextStyle rightStyle,
  }) {
    final rightPainter = TextPainter(
      text: TextSpan(text: right, style: rightStyle),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth * 0.45);

    final leftPainter = TextPainter(
      text: TextSpan(text: left, style: leftStyle),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth - rightPainter.width - 16);

    leftPainter.paint(canvas, Offset(_padding, y));
    rightPainter.paint(
      canvas,
      Offset(_ticketWidth - _padding - rightPainter.width, y),
    );
    final rowHeight =
        leftPainter.height > rightPainter.height ? leftPainter.height : rightPainter.height;
    return y + rowHeight;
  }

  double _drawDashedLine(Canvas canvas, double y) {
    final paint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 2;
    var x = _padding;
    while (x < _ticketWidth - _padding) {
      canvas.drawLine(Offset(x, y), Offset(x + 10, y), paint);
      x += 18;
    }
    return y + 2;
  }

  @override
  Future<String> generarYGuardarImagen({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) async {
    final bytes = await generarImagenBytes(
      venta: venta,
      configuracion: configuracion,
    );

    final baseDir = Platform.environment.containsKey('FLUTTER_TEST')
        ? Directory.systemTemp
        : await getTemporaryDirectory();
    final dir = Directory(p.join(baseDir.path, 'comprobantes'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final fileName = '${venta.numeroVenta}.png';
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}

/// Fake determinista para pruebas de generación de comprobante en imagen.
class FakeComprobanteImageService implements ComprobanteImageService {
  FakeComprobanteImageService({this.mockImagePath = 'fake_comprobante.png'});

  final String mockImagePath;
  int generateCallCount = 0;

  @override
  Future<Uint8List> generarImagenBytes({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) async {
    generateCallCount++;
    return Uint8List.fromList(const [137, 80, 78, 71, 13, 10, 26, 10]);
  }

  @override
  Future<String> generarYGuardarImagen({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) async {
    generateCallCount++;
    return mockImagePath;
  }
}

final comprobanteImageServiceProvider = Provider<ComprobanteImageService>((ref) {
  return const CanvasComprobanteImageService();
});
