import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:ferrodoc_app/core/navigation/shell_tab_provider.dart';
import 'package:ferrodoc_app/features/catalogo/data/repositories/producto_repository.dart';
import 'package:ferrodoc_app/features/catalogo/domain/models/producto.dart';
import 'package:ferrodoc_app/features/catalogo/domain/services/catalogo_file_service.dart';
import 'package:ferrodoc_app/features/catalogo/presentation/widgets/csv_import_dialog.dart';
import 'package:ferrodoc_app/features/cierre_caja/data/cierre_caja_repository.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_image_service.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_pdf_service.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_share_service.dart';
import 'package:ferrodoc_app/features/comprobantes/presentation/comprobante_preview_screen.dart';
import 'package:ferrodoc_app/features/configuracion/data/configuracion_provider.dart';
import 'package:ferrodoc_app/features/configuracion/domain/models/configuracion_negocio.dart';
import 'package:ferrodoc_app/features/configuracion/domain/services/logo_picker_service.dart';
import 'package:ferrodoc_app/features/configuracion/presentation/configuracion_negocio_screen.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/tipo_documento.dart';
import 'package:ferrodoc_app/features/reportes/presentation/reporte_ventas_screen.dart';
import 'package:ferrodoc_app/features/respaldo/data/respaldo_file_gateway.dart';
import 'package:ferrodoc_app/features/respaldo/data/respaldo_provider.dart';
import 'package:ferrodoc_app/features/respaldo/data/respaldo_service.dart';
import 'package:ferrodoc_app/features/respaldo/domain/models/respaldo_envelope.dart';
import 'package:ferrodoc_app/features/respaldo/presentation/respaldo_screen.dart';
import 'package:ferrodoc_app/features/ventas/data/repositories/venta_repository.dart';
import 'package:ferrodoc_app/features/ventas/data/repositories/venta_repository_provider.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/cliente_venta.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/linea_venta.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/metodo_pago.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/venta.dart';
import 'package:ferrodoc_app/theme/app_theme.dart';

class _SpyShareService implements ComprobanteShareService {
  _SpyShareService({this.whatsAppInstalled = true});

  bool whatsAppInstalled;
  int compartirSistemaCalls = 0;
  int compartirPdfCalls = 0;
  int compartirImagenCalls = 0;
  String? lastPdfPhone;
  String? lastImagePhone;
  String? lastImagePath;

  @override
  String formatearMensajeWhatsApp({
    required Venta venta,
    required ConfiguracionNegocio configuracion,
  }) =>
      const LocalComprobanteShareService().formatearMensajeWhatsApp(
        venta: venta,
        configuracion: configuracion,
      );

  @override
  Future<bool> enviarWhatsApp({
    required String telefono,
    required String mensaje,
  }) async =>
      whatsAppInstalled;

  @override
  Future<bool> compartirSistema({
    required String titulo,
    required String contenido,
  }) async {
    compartirSistemaCalls++;
    return true;
  }

  @override
  Future<bool> compartirArchivoPdf({
    required String pathPdf,
    required String titulo,
    String? telefono,
  }) async {
    compartirPdfCalls++;
    lastPdfPhone = telefono;
    return true;
  }

  @override
  Future<bool> compartirArchivoImagen({
    required String pathImagen,
    required String titulo,
    String? telefono,
  }) async {
    compartirImagenCalls++;
    lastImagePhone = telefono;
    lastImagePath = pathImagen;
    return true;
  }
}

Widget _wrap(ProviderContainer container, Widget home) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: home,
    ),
  );
}

Venta _ventaEjemplo({bool anulada = false}) {
  return Venta(
    id: 'v_blk3_1',
    numeroVenta: 'V-000099',
    lineas: const [
      LineaVenta(
        id: 'l1',
        nombre: 'Cemento Sol',
        precioUnitario: 28.50,
        cantidad: 2,
      ),
    ],
    metodoPago: MetodoPago.efectivo,
    subtotal: 57.00,
    total: 57.00,
    montoRecibido: 60.00,
    vuelto: 3.00,
    cliente: const ClienteVenta(nombre: 'Juan Pérez', telefono: '987654321'),
    creadoEn: DateTime(2026, 11, 20, 15, 30),
    anulada: anulada,
    motivoAnulacion: anulada ? 'Error de digitación' : null,
  );
}

void main() {
  group('Bloque 1 — Respaldo cifrado AES-256-GCM + ZIP + archivos físicos', () {
    late LocalProductoRepository prodRepo;
    late LocalVentaRepository ventaRepo;
    late LocalDocumentoRepository docRepo;
    late LocalCierreCajaRepository cierreRepo;
    late RespaldoService service;
    late Directory tempDir;

    setUp(() {
      prodRepo = LocalProductoRepository();
      ventaRepo = LocalVentaRepository();
      docRepo = LocalDocumentoRepository();
      cierreRepo = LocalCierreCajaRepository();
      service = RespaldoService(
        productoRepository: prodRepo,
        ventaRepository: ventaRepo,
        documentoRepository: docRepo,
        cierreCajaRepository: cierreRepo,
        pbkdf2Iterations: 500,
      );
      tempDir = Directory.systemTemp.createTempSync('ferrodoc_backup_test_');
    });

    tearDown(() {
      prodRepo.dispose();
      ventaRepo.dispose();
      docRepo.dispose();
      cierreRepo.dispose();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('exporta con AES-256-GCM + SHA-256 real y restaura datos e imágenes físicas',
        () async {
      // Crear imagen física real de documento y logo
      final docImg = img.Image(width: 40, height: 60);
      img.fill(docImg, color: img.ColorRgb8(240, 120, 40));
      final docImgPath = p.join(tempDir.path, 'factura_hoja_0.jpg');
      File(docImgPath).writeAsBytesSync(img.encodeJpg(docImg));

      final logoImg = img.Image(width: 32, height: 32);
      img.fill(logoImg, color: img.ColorRgb8(30, 60, 200));
      final logoPath = p.join(tempDir.path, 'mi_logo.png');
      File(logoPath).writeAsBytesSync(img.encodePng(logoImg));

      final now = DateTime(2026, 11, 20);
      await prodRepo.saveProducto(
        Producto(
          id: 'p1',
          nombre: 'Martillo Stanley',
          precio: 35.0,
          categoria: 'Herramientas',
          creadoEn: now,
          actualizadoEn: now,
        ),
      );
      await docRepo.guardarDocumento(
        Documento(
          id: 'doc_b1',
          titulo: 'Factura Proveedor',
          tipo: TipoDocumento.factura,
          hojas: [HojaDocumento(id: 'h1', ruta: docImgPath)],
          fechaComprobante: now,
          creadoEn: now,
          actualizadoEn: now,
        ),
      );
      final configOriginal = ConfiguracionNegocio(
        nombre: 'Ferretería AYM Sur',
        logoPath: logoPath,
      );

      final respaldoJson = await service.exportarDatosCifrados(
        'ClaveSegura2026!',
        configOriginal,
      );

      final envelope = RespaldoEnvelope.fromJson(respaldoJson);
      expect(envelope.formatVersion, equals(2));
      expect(envelope.kdf, equals('PBKDF2-HMAC-SHA256'));
      expect(envelope.payloadSha256.length, equals(64));
      expect(envelope.saltBase64, isNotEmpty);
      expect(envelope.nonceBase64, isNotEmpty);
      expect(envelope.macBase64, isNotEmpty);
      expect(envelope.incluyeArchivos, isTrue);

      // Borrar todo (BD y archivos originales)
      await prodRepo.clearAll();
      await docRepo.clearAll();
      File(docImgPath).deleteSync();
      File(logoPath).deleteSync();

      // Contraseña incorrecta debe fallar
      await expectLater(
        service.restaurarDatos('ClaveMala', respaldoJson),
        throwsA(isA<FormatException>()),
      );

      // Archivo manipulado debe fallar por SHA-256
      final map = jsonDecode(respaldoJson) as Map<String, dynamic>;
      map['payloadSha256'] = '0' * 64;
      await expectLater(
        service.restaurarDatos('ClaveSegura2026!', jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );

      // Versión futura debe rechazarse
      final futureMap = jsonDecode(respaldoJson) as Map<String, dynamic>;
      futureMap['formatVersion'] = 99;
      await expectLater(
        service.restaurarDatos('ClaveSegura2026!', jsonEncode(futureMap)),
        throwsA(isA<FormatException>()),
      );

      // Restauración válida recupera datos + archivos físicos
      final restoredConfig = await service.restaurarDatos(
        'ClaveSegura2026!',
        respaldoJson,
      );
      expect(restoredConfig.nombre, equals('Ferretería AYM Sur'));
      expect(restoredConfig.logoPath, isNotNull);
      expect(File(restoredConfig.logoPath!).existsSync(), isTrue);

      final restoredProds = await prodRepo.getProductos(includeInactive: true);
      expect(restoredProds.length, equals(1));
      expect(restoredProds.first.nombre, equals('Martillo Stanley'));

      final restoredDocs = await docRepo.getDocumentos();
      expect(restoredDocs.length, equals(1));
      final restoredHojaFile = File(restoredDocs.first.hojas.first.ruta);
      expect(restoredHojaFile.existsSync(), isTrue);
      expect(restoredHojaFile.lengthSync(), greaterThan(100));

      // Limpieza archivos restaurados
      restoredHojaFile.deleteSync();
      File(restoredConfig.logoPath!).deleteSync();
    });

    test('RespaldoNotifier detecta espacio insuficiente y muestra mensaje oficial',
        () async {
      final fakeGateway = FakeRespaldoFileGateway(simulateNoSpace: true);
      final container = ProviderContainer(
        overrides: [
          respaldoFileGatewayProvider.overrideWithValue(fakeGateway),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(respaldoProvider.notifier)
          .crearRespaldo('clave1234');
      expect(ok, isFalse);
      expect(
        container.read(respaldoProvider).mensajeError,
        equals('No hay espacio suficiente para crear el respaldo'),
      );
    });

    testWidgets('P22 comparte archivo real y al restaurar redirige a pestaña Inicio (0)',
        (tester) async {
      final fakeGateway = FakeRespaldoFileGateway();
      final container = ProviderContainer(
        overrides: [
          respaldoFileGatewayProvider.overrideWithValue(fakeGateway),
        ],
      );
      addTearDown(container.dispose);

      // Simular estar en la pestaña "Más" (índice 4)
      container.read(shellTabIndexProvider.notifier).setTab(4);

      await tester.pumpWidget(_wrap(container, const RespaldoScreen()));
      await tester.pumpAndSettle();

      // Crear respaldo
      await tester.tap(find.text('Crear respaldo'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'miClave2026');
      await tester.enterText(fields.at(1), 'miClave2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
      await tester.pumpAndSettle();

      // Compartir archivo real mediante gateway
      await tester.tap(find.text('Guardar o compartir archivo'));
      await tester.pumpAndSettle();
      expect(fakeGateway.shareCalls, equals(1));
      expect(fakeGateway.lastSharedPath, endsWith('.ferrodoc'));

      // Configurar archivo seleccionado en fakeGateway y restaurar
      final generatedContent =
          container.read(respaldoProvider).ultimoArchivoGenerado!;
      fakeGateway.pickedFile = RespaldoPickedFile(
        name: 'respaldo_test.ferrodoc',
        content: generatedContent,
      );

      await tester.tap(find.text('Restaurar respaldo'));
      await tester.pumpAndSettle();
      expect(find.text('Archivo: respaldo_test.ferrodoc'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'miClave2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Continuar'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
      await tester.pumpAndSettle();

      expect(container.read(shellTabIndexProvider), equals(0));
    });
  });

  group('Bloque 2 — Selector CSV real (P09) y Selector de Logo real (P23)', () {
    testWidgets('CsvImportDialog elige archivo CSV del teléfono y muestra conteo',
        (tester) async {
      final fakeCsv = FakeCatalogoFileService(
        mockFile: const CsvPickedFile(
          fileName: 'lista_ferreteria.csv',
          content: 'nombre,precio,categoria\nClavos 2",5.50,Ferretería\nMartillo,25.00,Herramientas',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          catalogoFileServiceProvider.overrideWithValue(fakeCsv),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _wrap(
          container,
          Scaffold(
            body: CsvImportDialog(onImport: (_) async => 2),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Elegir archivo CSV'));
      await tester.pumpAndSettle();

      expect(fakeCsv.pickCalls, equals(1));
      expect(find.text('Archivo: lista_ferreteria.csv'), findsOneWidget);
      expect(
        find.text('Se encontraron 2 productos. ¿Importar?'),
        findsOneWidget,
      );
    });

    testWidgets('P23 usa LogoPickerService real al elegir logo de galería',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeLogo = FakeLogoPickerService(
        mockResultPath: '/data/configuracion_aym/logo_real.png',
      );
      final container = ProviderContainer(
        overrides: [
          logoPickerServiceProvider.overrideWithValue(fakeLogo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrap(container, const ConfiguracionNegocioScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agregar logo del negocio'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Elegir de la galería'));
      await tester.pumpAndSettle();

      expect(fakeLogo.pickCalls, equals(1));
      expect(fakeLogo.lastSource, equals(LogoSource.gallery));

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(
        container.read(configuracionProvider).logoPath,
        equals('/data/configuracion_aym/logo_real.png'),
      );
    });
  });

  group('Bloque 3 — Comprobante PNG real, WhatsApp directo por número y Reporte P18',
      () {
    test('normalizarTelefonoWhatsApp normaliza números de Perú', () {
      expect(normalizarTelefonoWhatsApp('987654321'), equals('51987654321'));
      expect(normalizarTelefonoWhatsApp('+51 987 654 321'), equals('51987654321'));
    });

    test('formatearMensajeWhatsApp incluye sello VENTA ANULADA cuando corresponde',
        () {
      const share = LocalComprobanteShareService();
      final msg = share.formatearMensajeWhatsApp(
        venta: _ventaEjemplo(anulada: true),
        configuracion: const ConfiguracionNegocio(),
      );
      expect(msg, contains('VENTA ANULADA'));
      expect(msg, contains('Error de digitación'));
    });

    testWidgets('CanvasComprobanteImageService genera archivo PNG real en disco',
        (tester) async {
      const imgService = CanvasComprobanteImageService();
      final path = await tester.runAsync(
        () => imgService.generarYGuardarImagen(
          venta: _ventaEjemplo(),
          configuracion: const ConfiguracionNegocio(),
        ),
      );
      expect(path, isNotNull);
      final file = File(path!);
      expect(file.existsSync(), isTrue);
      final bytes = file.readAsBytesSync();
      // Firma mágica PNG: 89 50 4E 47 0D 0A 1A 0A
      expect(bytes.take(4).toList(), equals([0x89, 0x50, 0x4E, 0x47]));
      file.deleteSync();
    });

    testWidgets(
      'P17 envía Imagen PNG real y PDF pasando el número ingresado a WhatsApp, y fallback sin WhatsApp no falla',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ventaRepo = LocalVentaRepository();
        addTearDown(ventaRepo.dispose);
        final venta = _ventaEjemplo();
        await ventaRepo.registrarVenta(venta);

        final spyShare = _SpyShareService(whatsAppInstalled: false);
        final fakeImage = FakeComprobanteImageService(mockImagePath: 'ticket.png');
        final fakePdf = FakeComprobantePdfService(mockPdfPath: 'ticket.pdf');

        final container = ProviderContainer(
          overrides: [
            ventaRepositoryProvider.overrideWithValue(ventaRepo),
            comprobanteShareServiceProvider.overrideWithValue(spyShare),
            comprobanteImageServiceProvider.overrideWithValue(fakeImage),
            comprobantePdfServiceProvider.overrideWithValue(fakePdf),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrap(container, ComprobantePreviewScreen(venta: venta)),
        );
        await tester.pumpAndSettle();

        // 1. Enviar como Imagen pasando el número del cliente
        await tester.tap(find.text('Enviar por WhatsApp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enviar como Imagen'));
        await tester.pumpAndSettle();

        expect(fakeImage.generateCallCount, equals(1));
        expect(spyShare.compartirImagenCalls, equals(1));
        expect(spyShare.lastImagePhone, equals('987654321'));
        expect(spyShare.lastImagePath, equals('ticket.png'));

        // 2. Cambiar número y Enviar como PDF con el número nuevo
        await tester.tap(find.text('Enviar por WhatsApp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cambiar número'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '999111222');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enviar como PDF'));
        await tester.pumpAndSettle();

        expect(spyShare.compartirPdfCalls, equals(1));
        expect(spyShare.lastPdfPhone, equals('999111222'));

        // 3. Fallback sin WhatsApp: tocar "Compartir de otra forma" en SnackBar NO falla
        await tester.tap(find.text('Enviar por WhatsApp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enviar a 987654321'));
        await tester.pumpAndSettle();

        expect(
          find.text('No encontramos WhatsApp en este teléfono'),
          findsOneWidget,
        );
        final snackbarAction = find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Compartir de otra forma'),
        );
        await tester.tap(snackbarAction);
        await tester.pumpAndSettle();

        expect(spyShare.compartirSistemaCalls, equals(1));
      },
    );

    testWidgets('P18 ReporteVentasScreen usa comprobanteShareServiceProvider real',
        (tester) async {
      final spyShare = _SpyShareService();
      final container = ProviderContainer(
        overrides: [
          comprobanteShareServiceProvider.overrideWithValue(spyShare),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrap(container, const ReporteVentasScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Compartir resumen'));
      await tester.pumpAndSettle();

      expect(spyShare.compartirSistemaCalls, equals(1));
    });
  });
}
