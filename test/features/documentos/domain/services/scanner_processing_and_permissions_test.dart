import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:ferrodoc_app/data/database/app_database.dart';
import 'package:ferrodoc_app/data/repositories/drift_documento_repository.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository_provider.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/crop_quad.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/tipo_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/camera_permission_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/camera_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_image_processor.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_storage_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/documento_pdf_service.dart';
import 'package:ferrodoc_app/features/documentos/presentation/controllers/scanner_controller.dart';
import 'package:ferrodoc_app/features/documentos/presentation/escaner_documentos_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/visor_documento_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/widgets/scanner_overlay_cropper.dart';
import 'package:ferrodoc_app/theme/app_theme.dart';

File _crearImagenPruebaConDocumento({
  required Directory dir,
  required String name,
  int width = 200,
  int height = 300,
}) {
  final image = img.Image(width: width, height: height);
  // Fondo oscuro simulando mesa
  img.fill(image, color: img.ColorRgb8(25, 25, 30));
  // Hoja blanca interior ocupando [20%..80%] en X y [15%..85%] en Y
  img.fillRect(
    image,
    x1: (width * 0.20).round(),
    y1: (height * 0.15).round(),
    x2: (width * 0.80).round(),
    y2: (height * 0.85).round(),
    color: img.ColorRgb8(245, 245, 245),
  );
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodeJpg(image, quality: 92), flush: true);
  return file;
}

Widget _wrapApp(ProviderContainer container, Widget home) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: home,
    ),
  );
}

void main() {
  group('CropQuad — Geometría y rotación', () {
    test('rotated90Clockwise rota esquinas preservando convexidad', () {
      const quad = CropQuad(
        topLeft: CropPoint(0.1, 0.2),
        topRight: CropPoint(0.8, 0.2),
        bottomRight: CropPoint(0.8, 0.9),
        bottomLeft: CropPoint(0.1, 0.9),
      );
      expect(quad.isValidConvex, isTrue);

      final rotated = quad.rotated90Clockwise();
      expect(rotated.isValidConvex, isTrue);
      // Tras 4 rotaciones de 90° debe volver al mismo cuadrilátero
      final fullCircle = rotated
          .rotated90Clockwise()
          .rotated90Clockwise()
          .rotated90Clockwise();
      expect(fullCircle, equals(quad));
    });

    test('isValidConvex rechaza polígonos colapsados o cruzados', () {
      const crossed = CropQuad(
        topLeft: CropPoint(0.1, 0.1),
        topRight: CropPoint(0.9, 0.9),
        bottomRight: CropPoint(0.9, 0.1),
        bottomLeft: CropPoint(0.1, 0.9),
      );
      expect(crossed.isValidConvex, isFalse);

      const tiny = CropQuad(
        topLeft: CropPoint(0.45, 0.45),
        topRight: CropPoint(0.50, 0.45),
        bottomRight: CropPoint(0.50, 0.50),
        bottomLeft: CropPoint(0.45, 0.50),
      );
      expect(tiny.isValidConvex, isFalse);
    });
  });

  group('IsolateDocumentImageProcessor — Recorte, perspectiva y rotación real', () {
    late Directory tempDir;
    late IsolateDocumentImageProcessor processor;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('ferrodoc_scan_test_');
      processor = const IsolateDocumentImageProcessor();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('detectarBordes detecta el documento blanco contrastado sobre fondo oscuro',
        () async {
      final imgFile = _crearImagenPruebaConDocumento(
        dir: tempDir,
        name: 'doc_bordes.jpg',
      );

      final detected = await processor.detectarBordes(imgFile.path);
      expect(detected.isValidConvex, isTrue);
      expect(detected.topLeft.x, closeTo(0.20, 0.08));
      expect(detected.topLeft.y, closeTo(0.15, 0.08));
      expect(detected.bottomRight.x, closeTo(0.80, 0.08));
      expect(detected.bottomRight.y, closeTo(0.85, 0.08));
    });

    test('procesarHoja aplica rotación real de 90° en píxeles (200x300 -> 300x200)',
        () async {
      final src = _crearImagenPruebaConDocumento(
        dir: tempDir,
        name: 'src_rot.jpg',
        width: 200,
        height: 300,
      );
      final dstPath = p.join(tempDir.path, 'dst_rot.jpg');

      await processor.procesarHoja(
        rutaOrigen: src.path,
        rutaDestino: dstPath,
        rotacionGrados: 90,
        cropQuad: CropQuad.full,
      );

      final decoded = img.decodeImage(File(dstPath).readAsBytesSync());
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(300));
      expect(decoded.height, equals(200));
    });

    test('procesarHoja aplica recorte proyectivo real eliminando el fondo oscuro',
        () async {
      final src = _crearImagenPruebaConDocumento(
        dir: tempDir,
        name: 'src_crop.jpg',
        width: 200,
        height: 300,
      );
      final dstPath = p.join(tempDir.path, 'dst_crop.jpg');

      const quad = CropQuad(
        topLeft: CropPoint(0.22, 0.17),
        topRight: CropPoint(0.78, 0.17),
        bottomRight: CropPoint(0.78, 0.83),
        bottomLeft: CropPoint(0.22, 0.83),
      );

      await processor.procesarHoja(
        rutaOrigen: src.path,
        rutaDestino: dstPath,
        rotacionGrados: 0,
        cropQuad: quad,
      );

      final decoded = img.decodeImage(File(dstPath).readAsBytesSync());
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThan(150));
      expect(decoded.height, lessThan(230));
      // El píxel central y una esquina recortada deben pertenecer a la hoja blanca
      final center = decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      expect(center.r, greaterThan(200));
      expect(center.g, greaterThan(200));
      expect(center.b, greaterThan(200));
    });

    test('IoDocumentStorageService.eliminarPdfDocumento borra PDF huérfano',
        () async {
      const storage = IoDocumentStorageService();
      const pdfService = MultiPageDocumentoPdfService(storageService: storage);
      final now = DateTime(2026, 11, 20);
      final doc = Documento(
        id: 'doc_pdf_cleanup_test',
        titulo: 'Factura Limpieza',
        tipo: TipoDocumento.factura,
        hojas: const [],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );

      final pdfPath = await pdfService.generarYGuardarPdf(doc);
      expect(File(pdfPath).existsSync(), isTrue);

      final deleted = await storage.eliminarPdfDocumento(doc.id);
      expect(deleted, isTrue);
      expect(File(pdfPath).existsSync(), isFalse);
    });

    test('DriftDocumentoRepository permite guardar múltiples documentos multipágina sin colisión de hoja_1/hoja_2',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      final repo = DriftDocumentoRepository(db);
      addTearDown(() async {
        repo.dispose();
        await db.close();
      });

      final now = DateTime(2026, 11, 27);
      final doc1 = Documento(
        id: 'doc_1',
        titulo: 'Factura 1',
        tipo: TipoDocumento.factura,
        hojas: const [HojaDocumento(id: 'hoja_1', ruta: 'a.jpg')],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );
      final doc2 = Documento(
        id: 'doc_2',
        titulo: 'Factura 2 hojas',
        tipo: TipoDocumento.factura,
        hojas: const [
          HojaDocumento(id: 'hoja_1', ruta: 'b1.jpg'),
          HojaDocumento(id: 'hoja_2', ruta: 'b2.jpg'),
        ],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );

      await repo.guardarDocumento(doc1);
      await repo.guardarDocumento(doc2);

      final todos = await repo.getDocumentos();
      expect(todos.length, equals(2));
      final guardado2 = await repo.getDocumentoById('doc_2');
      expect(guardado2, isNotNull);
      expect(guardado2!.hojas.length, equals(2));
    });
  });

  group('ScannerNotifier — Permisos reales, poca luz y error de captura', () {
    test('permiso denegado activa isPermissionDenied y re-chequea al volver',
        () async {
      final fakePerm = FakeCameraPermissionService(
        status: CameraPermissionStatus.permanentlyDenied,
      );
      final fakeCam = FakeCameraService();
      final container = ProviderContainer(
        overrides: [
          cameraPermissionServiceProvider.overrideWithValue(fakePerm),
          cameraServiceProvider.overrideWithValue(fakeCam),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(scannerNotifierProvider.notifier);
      await notifier.inicializarCamara();

      expect(container.read(scannerNotifierProvider).isPermissionDenied, isTrue);
      expect(container.read(scannerNotifierProvider).isCameraInitialized, isFalse);

      await notifier.abrirAjustes();
      expect(fakePerm.openSettingsCalls, equals(1));

      // Usuario habilita el permiso en ajustes de Android y vuelve a la app
      fakePerm.status = CameraPermissionStatus.granted;
      await notifier.recheckPermissionAfterResume();

      final recovered = container.read(scannerNotifierProvider);
      expect(recovered.isPermissionDenied, isFalse);
      expect(recovered.isCameraInitialized, isTrue);
      expect(fakeCam.isMonitoringLowLight, isTrue);
    });

    test('monitor de poca luz actualiza isLowLight y fallo de captura reporta error',
        () async {
      final fakePerm = FakeCameraPermissionService();
      final fakeCam = FakeCameraService(
        mockCaptureFailure: 'Error de hardware',
      );
      final container = ProviderContainer(
        overrides: [
          cameraPermissionServiceProvider.overrideWithValue(fakePerm),
          cameraServiceProvider.overrideWithValue(fakeCam),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(scannerNotifierProvider.notifier);
      await notifier.inicializarCamara();

      fakeCam.emitLowLight(true);
      expect(container.read(scannerNotifierProvider).isLowLight, isTrue);

      notifier.capturarFoto();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final afterFail = container.read(scannerNotifierProvider);
      expect(afterFail.isReviewingCrop, isFalse);
      expect(afterFail.errorMensaje, isNotNull);
    });
  });

  group('Widgets P05 y P07 — Recorte arrastrable, ajustes, archivo faltante y doble toque',
      () {
    testWidgets('ScannerOverlayCropper permite arrastrar una esquina y actualiza CropQuad',
        (tester) async {
      CropQuad? updatedQuad;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 400,
                child: ScannerOverlayCropper(
                  rotacionGrados: 0,
                  cropQuad: CropQuad.defaultInset,
                  onCropChanged: (q) => updatedQuad = q,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final handle = find.byKey(const ValueKey('crop_handle_tl'));
      expect(handle, findsOneWidget);

      await tester.drag(handle, const Offset(30, 30));
      await tester.pumpAndSettle();

      expect(updatedQuad, isNotNull);
      expect(updatedQuad!.topLeft.x, greaterThan(CropQuad.defaultInset.topLeft.x));
      expect(updatedQuad!.topLeft.y, greaterThan(CropQuad.defaultInset.topLeft.y));
    });

    testWidgets('P05 llama a openSettings real y muestra banner de poca luz',
        (tester) async {
      final fakePerm = FakeCameraPermissionService(
        status: CameraPermissionStatus.denied,
      );
      final fakeCam = FakeCameraService();
      final container = ProviderContainer(
        overrides: [
          cameraPermissionServiceProvider.overrideWithValue(fakePerm),
          cameraServiceProvider.overrideWithValue(fakeCam),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapApp(container, const EscanerDocumentosScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Necesitamos la cámara para escanear'), findsOneWidget);
      await tester.tap(find.text('Abrir ajustes'));
      await tester.pumpAndSettle();
      expect(fakePerm.openSettingsCalls, equals(1));

      // Concede permiso y emite poca luz
      fakePerm.status = CameraPermissionStatus.granted;
      await container
          .read(scannerNotifierProvider.notifier)
          .recheckPermissionAfterResume();
      await tester.pumpAndSettle();

      fakeCam.emitLowLight(true);
      await tester.pumpAndSettle();

      expect(find.text('Hay poca luz. Prueba con el flash'), findsOneWidget);
    });

    testWidgets('P07 detecta archivo faltante real en disco y soporta zoom por doble toque',
        (tester) async {
      final repo = LocalDocumentoRepository();
      addTearDown(repo.dispose);

      final now = DateTime(2026, 11, 20);
      final docMissing = Documento(
        id: 'doc_missing_real',
        titulo: 'Factura Borrada',
        tipo: TipoDocumento.factura,
        hojas: const [
          HojaDocumento(id: 'h1', ruta: '/ruta/que/no/existe/archivo.jpg'),
        ],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );
      await repo.guardarDocumento(docMissing);

      final container = ProviderContainer(
        overrides: [
          documentoRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      // Con verificarArchivosEnDisco: true debe detectar que el archivo real no existe
      await tester.pumpWidget(
        _wrapApp(
          container,
          VisorDocumentoScreen(
            documentoId: docMissing.id,
            initialDocumento: docMissing,
            verificarArchivosEnDisco: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No encontramos el archivo de este documento'),
        findsOneWidget,
      );
      expect(find.text('Eliminar registro'), findsOneWidget);

      // Verificar doble toque zoom sobre el InteractiveViewer cuando no se bloquea por archivo faltante
      await tester.pumpWidget(
        _wrapApp(
          container,
          VisorDocumentoScreen(
            documentoId: docMissing.id,
            initialDocumento: docMissing,
            verificarArchivosEnDisco: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewerFinder = find.byType(InteractiveViewer);
      expect(viewerFinder, findsOneWidget);
      final viewer = tester.widget<InteractiveViewer>(viewerFinder);
      expect(viewer.transformationController!.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));

      // Doble toque acerca a 2.5x
      final center = tester.getCenter(viewerFinder);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(2.0),
      );

      // Segundo doble toque restablece a 1.0x
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        closeTo(1.0, 0.01),
      );
    });
  });
}
