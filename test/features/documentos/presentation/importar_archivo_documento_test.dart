import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository_provider.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/formato_archivo_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/tipo_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_file_picker_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_storage_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/documento_pdf_service.dart';
import 'package:ferrodoc_app/features/documentos/presentation/controllers/scanner_controller.dart';
import 'package:ferrodoc_app/features/documentos/presentation/escaner_documentos_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/visor_documento_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/widgets/documento_list_card.dart';
import 'package:ferrodoc_app/theme/app_theme.dart';

Widget _buildApp({
  required ProviderContainer container,
  required Widget home,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: home,
    ),
  );
}

void main() {
  group('FormatoArchivoDocumento & Almacenamiento Multi-Formato', () {
    test('identifica PDF, Excel, Word, imágenes y MIME types correctamente', () {
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/factura.pdf'),
        FormatoArchivoDocumento.pdf,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/precios.xlsx'),
        FormatoArchivoDocumento.excel,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/stock.xls'),
        FormatoArchivoDocumento.excel,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/lista.csv'),
        FormatoArchivoDocumento.excel,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/contrato.docx'),
        FormatoArchivoDocumento.word,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/garantia.doc'),
        FormatoArchivoDocumento.word,
      );
      expect(
        FormatoArchivoDocumento.fromPath('/tmp/hoja.jpg'),
        FormatoArchivoDocumento.imagen,
      );

      expect(FormatoArchivoDocumento.esExtensionPermitida('pdf'), isTrue);
      expect(FormatoArchivoDocumento.esExtensionPermitida('xlsx'), isTrue);
      expect(FormatoArchivoDocumento.esExtensionPermitida('docx'), isTrue);
      expect(FormatoArchivoDocumento.esExtensionPermitida('exe'), isFalse);

      expect(
        FormatoArchivoDocumento.mimeTypeForExtension('pdf'),
        'application/pdf',
      );
      expect(
        FormatoArchivoDocumento.mimeTypeForExtension('xlsx'),
        contains('spreadsheetml'),
      );
      expect(
        FormatoArchivoDocumento.mimeTypeForExtension('docx'),
        contains('wordprocessingml'),
      );
    });

    test('IoDocumentStorageService preserva extensión y bytes reales para PDF, Excel y Word', () async {
      const storage = IoDocumentStorageService();
      final tempDir = await Directory.systemTemp.createTemp('ferrodoc_import_');
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final pdfSrc = File(p.join(tempDir.path, 'cotizacion.pdf'))
        ..writeAsBytesSync(const [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x37]);
      final xlsxSrc = File(p.join(tempDir.path, 'lista.xlsx'))
        ..writeAsBytesSync(const [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]);
      final docxSrc = File(p.join(tempDir.path, 'contrato.docx'))
        ..writeAsBytesSync(const [0x50, 0x4B, 0x03, 0x04, 0x0A, 0x00]);

      final pdfSaved = await storage.persistirHoja(
        documentoId: 'doc_imp_pdf',
        hojaIndex: 0,
        rutaOrigen: pdfSrc.path,
      );
      final xlsxSaved = await storage.persistirHoja(
        documentoId: 'doc_imp_xlsx',
        hojaIndex: 0,
        rutaOrigen: xlsxSrc.path,
      );
      final docxSaved = await storage.persistirHoja(
        documentoId: 'doc_imp_docx',
        hojaIndex: 0,
        rutaOrigen: docxSrc.path,
      );

      addTearDown(() async {
        await storage.eliminarArchivoFisico(pdfSaved);
        await storage.eliminarArchivoFisico(xlsxSaved);
        await storage.eliminarArchivoFisico(docxSaved);
      });

      expect(pdfSaved.endsWith('doc_imp_pdf_0.pdf'), isTrue);
      expect(xlsxSaved.endsWith('doc_imp_xlsx_0.xlsx'), isTrue);
      expect(docxSaved.endsWith('doc_imp_docx_0.docx'), isTrue);
      expect(File(pdfSaved).readAsBytesSync(), equals(pdfSrc.readAsBytesSync()));
      expect(File(xlsxSaved).readAsBytesSync(), equals(xlsxSrc.readAsBytesSync()));
      expect(File(docxSaved).readAsBytesSync(), equals(docxSrc.readAsBytesSync()));

      // DocumentoPdfService devuelve los bytes exactos de un PDF importado
      const pdfService = MultiPageDocumentoPdfService(storageService: storage);
      final now = DateTime(2026, 11, 1);
      final pdfDoc = Documento(
        id: 'doc_imp_pdf',
        titulo: 'Cotización Aceros',
        tipo: TipoDocumento.factura,
        hojas: [HojaDocumento(id: 'h0', ruta: pdfSaved)],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );
      final bytes = await pdfService.generarPdfBytes(pdfDoc);
      expect(bytes, equals(pdfSrc.readAsBytesSync()));
    });
  });

  group('P05 — Carga de archivos desde el Escáner', () {
    testWidgets('muestra botón Archivo junto al obturador y carga PDF directo a P06',
        (tester) async {
      final docRepo = LocalDocumentoRepository();
      addTearDown(docRepo.dispose);

      final fakePicker = FakeDocumentFilePickerService(
        nextResult: const DocumentPickSuccess(
          PickedDocumentFile(
            name: 'factura_aceros.pdf',
            path: '/tmp/factura_aceros.pdf',
            extension: 'pdf',
            sizeBytes: 24576,
          ),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          documentoRepositoryProvider.overrideWithValue(docRepo),
          documentFilePickerServiceProvider.overrideWithValue(fakePicker),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: const EscanerDocumentosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Botón Archivo visible junto al obturador
      expect(find.text('Archivo'), findsOneWidget);
      expect(find.byIcon(Icons.upload_file_outlined), findsOneWidget);

      await tester.tap(find.text('Archivo'));
      await tester.pumpAndSettle();

      expect(fakePicker.calls, equals(1));
      // Navegó directamente a P06 mostrando el archivo PDF seleccionado
      expect(find.text('Guardar documento'), findsOneWidget);
      expect(find.text('factura_aceros.pdf'), findsOneWidget);
      expect(find.text('PDF (.pdf)'), findsOneWidget);
    });

    testWidgets('carga archivo Excel (.xlsx) directo a P06 y lo guarda en el repositorio',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final docRepo = LocalDocumentoRepository();
      addTearDown(docRepo.dispose);

      final fakePicker = FakeDocumentFilePickerService(
        nextResult: const DocumentPickSuccess(
          PickedDocumentFile(
            name: 'lista_precios.xlsx',
            path: '/tmp/lista_precios.xlsx',
            extension: 'xlsx',
            sizeBytes: 12000,
          ),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          documentoRepositoryProvider.overrideWithValue(docRepo),
          documentFilePickerServiceProvider.overrideWithValue(fakePicker),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: const EscanerDocumentosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Archivo'));
      await tester.pumpAndSettle();

      expect(find.text('lista_precios.xlsx'), findsOneWidget);
      expect(find.text('Excel (.xlsx)'), findsOneWidget);

      await tester.ensureVisible(find.text('Guardar'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      final guardados = await docRepo.getDocumentos();
      expect(guardados.length, equals(1));
      expect(guardados.first.esArchivoAdjunto, isTrue);
      expect(guardados.first.formatoPrincipal, FormatoArchivoDocumento.excel);
      expect(guardados.first.hojas.first.ruta.endsWith('.xlsx'), isTrue);
    });

    testWidgets('carga una imagen desde Archivo entrando al flujo de ajuste de recorte',
        (tester) async {
      final fakePicker = FakeDocumentFilePickerService(
        nextResult: const DocumentPickSuccess(
          PickedDocumentFile(
            name: 'foto_guia.jpg',
            path: '/tmp/foto_guia.jpg',
            extension: 'jpg',
          ),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          documentFilePickerServiceProvider.overrideWithValue(fakePicker),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: const EscanerDocumentosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Archivo'));
      await tester.pumpAndSettle();

      expect(find.text('Ajustar recorte'), findsOneWidget);
      expect(find.text('Rotar'), findsOneWidget);
    });

    testWidgets('muestra aviso cuando el formato no es compatible', (tester) async {
      final fakePicker = FakeDocumentFilePickerService(
        nextResult: const DocumentPickUnsupportedFormat('zip'),
      );

      final container = ProviderContainer(
        overrides: [
          documentFilePickerServiceProvider.overrideWithValue(fakePicker),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: const EscanerDocumentosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Archivo'));
      await tester.pumpAndSettle();

      expect(
        find.text('Formato no compatible. Elige un archivo PDF, Word, Excel o imagen'),
        findsWidgets,
      );
    });

    testWidgets('permite subir archivo incluso sin permiso de cámara', (tester) async {
      final fakePicker = FakeDocumentFilePickerService(
        nextResult: const DocumentPickSuccess(
          PickedDocumentFile(
            name: 'contrato_obra.docx',
            path: '/tmp/contrato_obra.docx',
            extension: 'docx',
          ),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          documentFilePickerServiceProvider.overrideWithValue(fakePicker),
        ],
      );
      addTearDown(container.dispose);

      container.read(scannerNotifierProvider.notifier).setPermission(granted: false);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: const EscanerDocumentosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Subir archivo (PDF, Excel, Word)'), findsOneWidget);
      await tester.tap(find.text('Subir archivo (PDF, Excel, Word)'));
      await tester.pumpAndSettle();

      expect(find.text('Guardar documento'), findsOneWidget);
      expect(find.text('contrato_obra.docx'), findsOneWidget);
      expect(find.text('Word (.docx)'), findsOneWidget);
    });
  });

  group('P04 & P07 — Tarjeta y Visor para archivos PDF, Excel y Word', () {
    testWidgets('DocumentoListCard muestra insignia PDF/Excel/Word sin decodificar como imagen',
        (tester) async {
      final now = DateTime(2026, 11, 2);
      final docWord = Documento(
        id: 'doc_word_1',
        titulo: 'Contrato Maestro Obra',
        tipo: TipoDocumento.contrato,
        hojas: const [HojaDocumento(id: 'h1', ruta: '/tmp/contrato.docx')],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: DocumentoListCard(documento: docWord)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contrato Maestro Obra'), findsOneWidget);
      expect(find.text('Word'), findsOneWidget);
      expect(find.text('DOCX'), findsOneWidget);
    });

    testWidgets('VisorDocumentoScreen muestra tarjeta de archivo y oculta botón PDF para Excel',
        (tester) async {
      final docRepo = LocalDocumentoRepository();
      addTearDown(docRepo.dispose);

      final now = DateTime(2026, 11, 2);
      final docExcel = Documento(
        id: 'doc_excel_1',
        titulo: 'Cotización Fierros',
        tipo: TipoDocumento.otro,
        hojas: const [HojaDocumento(id: 'h1', ruta: '/tmp/cotizacion.xlsx')],
        fechaComprobante: now,
        creadoEn: now,
        actualizadoEn: now,
      );
      await docRepo.guardarDocumento(docExcel);

      final container = ProviderContainer(
        overrides: [
          documentoRepositoryProvider.overrideWithValue(docRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _buildApp(
          container: container,
          home: VisorDocumentoScreen(
            documentoId: docExcel.id,
            initialDocumento: docExcel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cotización Fierros'), findsWidgets);
      expect(find.text('Archivo Excel'), findsOneWidget);
      expect(find.text('Abrir o compartir archivo'), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf), findsNothing);
    });
  });
}
