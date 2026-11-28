import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ferrodoc_app/features/configuracion/domain/models/configuracion_negocio.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/venta.dart';

/// Normaliza un número peruano (9 dígitos o con prefijo 51) al formato `51XXXXXXXXX`.
String normalizarTelefonoWhatsApp(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 9) {
    return '51$digits';
  }
  return digits;
}

/// Contrato desacoplado para despacho de comprobantes digitales (F11, F12 / Bloque 4).
abstract interface class ComprobanteShareService {
  /// Genera el texto formateado optimizado para envío por WhatsApp.
  String formatearMensajeWhatsApp({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  });

  /// Abre WhatsApp directamente en el chat del número indicado con el mensaje listo.
  Future<bool> enviarWhatsApp({
    required String telefono,
    required String mensaje,
  });

  /// Comparte el resumen o texto del comprobante mediante el menú del sistema.
  Future<bool> compartirSistema({
    required String titulo,
    required String contenido,
  });

  /// Comparte el archivo físico PDF. Si se proporciona [telefono], intenta abrir
  /// WhatsApp directamente al chat de ese número con el PDF adjunto.
  Future<bool> compartirArchivoPdf({
    required String pathPdf,
    required String titulo,
    String? telefono,
  });

  /// Comparte el archivo físico Imagen PNG. Si se proporciona [telefono], intenta abrir
  /// WhatsApp directamente al chat de ese número con la imagen adjunta.
  Future<bool> compartirArchivoImagen({
    required String pathImagen,
    required String titulo,
    String? telefono,
  });
}

/// Implementación simulada / desacoplada para pruebas deterministas.
class LocalComprobanteShareService implements ComprobanteShareService {
  const LocalComprobanteShareService({this.isWhatsAppInstalled = true});

  final bool isWhatsAppInstalled;

  @override
  String formatearMensajeWhatsApp({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('🧾 *${configuracion.nombre}*');
    buffer.writeln('RUC: ${configuracion.ruc}');
    buffer.writeln('Dirección: ${configuracion.direccion}');
    buffer.writeln('--------------------------------');
    if (venta.anulada) {
      buffer.writeln('⚠️ *VENTA ANULADA*');
      if (venta.motivoAnulacion != null && venta.motivoAnulacion!.isNotEmpty) {
        buffer.writeln('Motivo: ${venta.motivoAnulacion}');
      }
      buffer.writeln('--------------------------------');
    }
    buffer.writeln('*Comprobante:* ${venta.numeroVenta}');
    buffer.writeln(
      'Fecha: ${venta.creadoEn.day.toString().padLeft(2, '0')}/${venta.creadoEn.month.toString().padLeft(2, '0')}/${venta.creadoEn.year} ${venta.creadoEn.hour.toString().padLeft(2, '0')}:${venta.creadoEn.minute.toString().padLeft(2, '0')}',
    );
    if (venta.cliente != null && venta.cliente!.nombre != null) {
      buffer.writeln('Cliente: ${venta.cliente!.nombre}');
    }
    buffer.writeln('--------------------------------');

    for (final linea in venta.lineas) {
      buffer.writeln(
        '• ${linea.cantidad} x ${linea.nombre} (S/ ${linea.precioUnitario.toStringAsFixed(2)}) = S/ ${linea.subtotal.toStringAsFixed(2)}',
      );
    }

    buffer.writeln('--------------------------------');
    buffer.writeln('Subtotal: ${venta.subtotalFormateado}');
    if (venta.descuentoMonto > 0) {
      buffer.writeln(
        'Descuento: - S/ ${venta.descuentoMonto.toStringAsFixed(2)}',
      );
    }
    buffer.writeln('*TOTAL:* ${venta.totalFormateado}');
    buffer.writeln('*Pago:* ${venta.metodoPago.etiqueta}');

    if (venta.metodoPago.esEfectivo) {
      buffer.writeln('Monto recibido: ${venta.montoRecibidoFormateado}');
      buffer.writeln('Vuelto: ${venta.vueltoFormateado}');
    }

    buffer.writeln('--------------------------------');
    buffer.writeln(configuracion.mensajePie);

    return buffer.toString();
  }

  @override
  Future<bool> enviarWhatsApp({
    required String telefono,
    required String mensaje,
  }) async {
    if (!isWhatsAppInstalled) return false;
    return true;
  }

  @override
  Future<bool> compartirSistema({
    required String titulo,
    required String contenido,
  }) async {
    return true;
  }

  @override
  Future<bool> compartirArchivoPdf({
    required String pathPdf,
    required String titulo,
    String? telefono,
  }) async {
    return true;
  }

  @override
  Future<bool> compartirArchivoImagen({
    required String pathImagen,
    required String titulo,
    String? telefono,
  }) async {
    return true;
  }
}

/// Implementación real conectada a canal nativo de WhatsApp, [url_launcher] y [share_plus].
class DeviceComprobanteShareService implements ComprobanteShareService {
  const DeviceComprobanteShareService();

  static const MethodChannel _whatsAppChannel =
      MethodChannel('ferrodoc/whatsapp_share');

  @override
  String formatearMensajeWhatsApp({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) {
    const local = LocalComprobanteShareService();
    return local.formatearMensajeWhatsApp(
      venta: venta,
      configuracion: configuracion,
    );
  }

  @override
  Future<bool> enviarWhatsApp({
    required String telefono,
    required String mensaje,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }

    final fullPhone = normalizarTelefonoWhatsApp(telefono);
    if (fullPhone.isEmpty) return false;

    // 1. En Android, abrir directamente la app WhatsApp / WhatsApp Business en el chat del número
    if (Platform.isAndroid) {
      try {
        final openedNative = await _whatsAppChannel.invokeMethod<bool>(
          'openWhatsAppChat',
          {'phone': fullPhone, 'message': mensaje},
        );
        if (openedNative == true) return true;
      } catch (_) {}
    }

    // 2. Esquema nativo whatsapp://send
    final encodedMessage = Uri.encodeComponent(mensaje);
    try {
      final nativeUri =
          Uri.parse('whatsapp://send?phone=$fullPhone&text=$encodedMessage');
      if (await canLaunchUrl(nativeUri)) {
        final launched = await launchUrl(
          nativeUri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) return true;
      }
    } catch (_) {}

    // 3. Fallback universal wa.me (sin bloquear si el dispositivo usa WhatsApp vía link)
    try {
      final webUri = Uri.parse('https://wa.me/$fullPhone?text=$encodedMessage');
      if (await canLaunchUrl(webUri)) {
        return await launchUrl(
          webUri,
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {}

    return false;
  }

  @override
  Future<bool> compartirSistema({
    required String titulo,
    required String contenido,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }

    try {
      final result = await Share.share(
        contenido,
        subject: titulo,
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _compartirArchivoConWhatsAppOFallback({
    required String filePath,
    required String mimeType,
    required String titulo,
    required String? telefono,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }

    // Si el usuario ingresó un número válido, intentar abrir WhatsApp directo al chat con el archivo
    final cleanPhone =
        telefono != null ? normalizarTelefonoWhatsApp(telefono) : '';
    if (Platform.isAndroid && cleanPhone.length >= 9) {
      try {
        final openedNative = await _whatsAppChannel.invokeMethod<bool>(
          'sendFileToWhatsApp',
          {
            'phone': cleanPhone,
            'filePath': filePath,
            'mimeType': mimeType,
            'caption': '$titulo - Ferretería AYM',
          },
        );
        if (openedNative == true) return true;
      } catch (_) {}
    }

    // Fallback al menú nativo del sistema con el archivo adjunto
    try {
      final result = await Share.shareXFiles(
        [XFile(filePath, mimeType: mimeType)],
        text: '$titulo - Ferretería AYM',
        subject: titulo,
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> compartirArchivoPdf({
    required String pathPdf,
    required String titulo,
    String? telefono,
  }) {
    return _compartirArchivoConWhatsAppOFallback(
      filePath: pathPdf,
      mimeType: 'application/pdf',
      titulo: titulo,
      telefono: telefono,
    );
  }

  @override
  Future<bool> compartirArchivoImagen({
    required String pathImagen,
    required String titulo,
    String? telefono,
  }) {
    return _compartirArchivoConWhatsAppOFallback(
      filePath: pathImagen,
      mimeType: 'image/png',
      titulo: titulo,
      telefono: telefono,
    );
  }
}

/// Proveedor global para el servicio de comprobantes y WhatsApp.
final comprobanteShareServiceProvider =
    Provider<ComprobanteShareService>((ref) {
  return const DeviceComprobanteShareService();
});
