import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository_provider.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/tipo_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_storage_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/documento_pdf_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/documento_share_service.dart';
import 'package:ferrodoc_app/features/documentos/presentation/widgets/archivo_formato_badge.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Pantalla P07: Visor interactivo con zoom (pellizco y doble toque), swipe de páginas y detalle (F05, F06).
class VisorDocumentoScreen extends ConsumerStatefulWidget {
  const VisorDocumentoScreen({
    required this.documentoId,
    this.initialDocumento,
    this.simularArchivoInexistente = false,
    this.verificarArchivosEnDisco,
    super.key,
  });

  final String documentoId;
  final Documento? initialDocumento;
  final bool simularArchivoInexistente;

  /// Permite forzar la verificación física de archivos en disco en pruebas.
  /// Por defecto es `true` en producción y `false` bajo `FLUTTER_TEST`.
  final bool? verificarArchivosEnDisco;

  @override
  ConsumerState<VisorDocumentoScreen> createState() =>
      _VisorDocumentoScreenState();
}

class _VisorDocumentoScreenState extends ConsumerState<VisorDocumentoScreen> {
  int _paginaActual = 0;
  int? _pdfTotalPaginas;
  bool _panelDetalleExpandido = true;

  bool get _debeVerificarArchivosEnDisco =>
      widget.verificarArchivosEnDisco ??
      !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> _abrirDialogoEliminar(Documento doc) async {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: shapes.cardBorderRadius),
          backgroundColor: colors.surface,
          title: Text(
            '¿Eliminar este documento?',
            style: typography.titleSection.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Esta acción no se puede deshacer',
            style: typography.bodyRegular.copyWith(
              color: colors.onSurfaceMuted,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                'Cancelar',
                style: TextStyle(color: colors.onSurfaceMuted),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onErrorContainer,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmar == true && mounted) {
      final storageService = ref.read(documentStorageServiceProvider);
      for (final hoja in doc.hojas) {
        await storageService.eliminarArchivoFisico(hoja.ruta);
      }
      // Eliminar también el archivo PDF consolidado para no dejar huérfanos en disco
      await storageService.eliminarPdfDocumento(doc.id);

      final repo = ref.read(documentoRepositoryProvider);
      await repo.eliminarDocumento(doc.id);

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Documento eliminado')));
      }
    }
  }

  Future<void> _abrirDialogoEditar(Documento doc) async {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final tituloCtrl = TextEditingController(text: doc.titulo);
    final proveedorCtrl = TextEditingController(text: doc.proveedor ?? '');
    final numeroCtrl = TextEditingController(text: doc.numeroComprobante ?? '');
    final montoCtrl = TextEditingController(
      text: doc.monto != null ? doc.monto!.toStringAsFixed(2) : '',
    );
    final notaCtrl = TextEditingController(text: doc.nota ?? '');
    TipoDocumento tipoSel = doc.tipo;
    DateTime fechaSel = doc.fechaComprobante;

    final guardado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(shapes.radiusCard),
        ),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsetsDirectional.only(
                start: shapes.spaceBase,
                end: shapes.spaceBase,
                top: shapes.spaceBase,
                bottom:
                    MediaQuery.viewInsetsOf(context).bottom + shapes.spaceBase,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Editar datos del documento',
                      style: typography.titleSection.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: shapes.spaceBase),
                    Text(
                      'Tipo de documento',
                      style: typography.bodyMedium.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: shapes.spaceXSmall),
                    Wrap(
                      spacing: shapes.spaceSmall,
                      runSpacing: shapes.spaceXSmall,
                      children: TipoDocumento.values.map((tipo) {
                        final isSelected = tipoSel == tipo;
                        return ChoiceChip(
                          label: Text(tipo.etiqueta),
                          selected: isSelected,
                          onSelected: (selected) {
                            if (selected) {
                              setSheetState(() {
                                tipoSel = tipo;
                              });
                            }
                          },
                        );
                      }).toList(),
                    ),
                    SizedBox(height: shapes.spaceBase),
                    TextField(
                      controller: tituloCtrl,
                      decoration: const InputDecoration(labelText: 'Título'),
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    TextField(
                      controller: proveedorCtrl,
                      decoration: const InputDecoration(labelText: 'Proveedor'),
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    TextField(
                      controller: numeroCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Número de comprobante',
                      ),
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: fechaSel,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setSheetState(() {
                            fechaSel = picked;
                          });
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Fecha del comprobante',
                          suffixIcon: Icon(Icons.calendar_today_outlined),
                        ),
                        child: Text(
                          '${fechaSel.day.toString().padLeft(2, '0')}/${fechaSel.month.toString().padLeft(2, '0')}/${fechaSel.year}',
                          style: typography.bodyRegular.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    TextField(
                      controller: montoCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Monto total',
                        prefixText: 'S/ ',
                      ),
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    TextField(
                      controller: notaCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Nota interna',
                      ),
                    ),
                    SizedBox(height: shapes.spaceLarge),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                      ),
                      child: const Text('Guardar cambios'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (guardado == true && mounted) {
      final repo = ref.read(documentoRepositoryProvider);
      final proveedorText = proveedorCtrl.text.trim();
      final numeroText = numeroCtrl.text.trim();
      final montoText = montoCtrl.text.trim();
      final monto = double.tryParse(montoText);
      final notaText = notaCtrl.text.trim();

      final updated = doc.copyWith(
        tipo: tipoSel,
        titulo: tituloCtrl.text.trim().isNotEmpty
            ? tituloCtrl.text.trim()
            : doc.titulo,
        proveedor: proveedorText.isNotEmpty ? proveedorText : null,
        clearProveedor: proveedorText.isEmpty,
        numeroComprobante: numeroText.isNotEmpty ? numeroText : null,
        clearNumeroComprobante: numeroText.isEmpty,
        fechaComprobante: fechaSel,
        monto: monto != null && monto > 0 ? monto : null,
        clearMonto: montoText.isEmpty || monto == null || monto <= 0,
        nota: notaText.isNotEmpty ? notaText : null,
        clearNota: notaText.isEmpty,
        actualizadoEn: DateTime.now(),
      );

      await repo.actualizarDocumento(updated);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Cambios guardados')));
      }
    }

    tituloCtrl.dispose();
    proveedorCtrl.dispose();
    numeroCtrl.dispose();
    montoCtrl.dispose();
    notaCtrl.dispose();
  }

  Future<void> _compartir(Documento doc) async {
    final shareService = ref.read(documentoShareServiceProvider);
    await shareService.compartirDocumento(doc);
  }

  Future<void> _abrirOpcionesPdf(Documento doc) async {
    try {
      final pdfService = ref.read(documentoPdfServiceProvider);
      await Printing.layoutPdf(
        onLayout: (format) async => await pdfService.generarPdfBytes(doc),
        name: '${doc.titulo}.pdf',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir el visor de impresión'),
          ),
        );
      }
    }
  }

  Widget _buildArchivoInexistenteScaffold(BuildContext context, String docId) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      appBar: AppBar(
        title: const Text('Visor de documento'),
        backgroundColor: colors.surface,
      ),
      body: Center(
        child: Padding(
          padding: EdgeInsetsDirectional.all(shapes.spaceLarge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, size: 64, color: colors.error),
              SizedBox(height: shapes.spaceBase),
              Text(
                'No encontramos el archivo de este documento',
                textAlign: TextAlign.center,
                style: typography.titleCard.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: shapes.spaceLarge),
              FilledButton(
                onPressed: () async {
                  final storage = ref.read(documentStorageServiceProvider);
                  await storage.eliminarPdfDocumento(docId);
                  await ref
                      .read(documentoRepositoryProvider)
                      .eliminarDocumento(docId);
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onErrorContainer,
                ),
                child: const Text('Eliminar registro'),
              ),
              SizedBox(height: shapes.spaceSmall),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Volver',
                  style: TextStyle(color: colors.onSurfaceMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    // Caso forzado de archivo inexistente (tests o simulación)
    if (widget.simularArchivoInexistente) {
      return _buildArchivoInexistenteScaffold(context, widget.documentoId);
    }

    final repo = ref.watch(documentoRepositoryProvider);

    return StreamBuilder<List<Documento>>(
      stream: repo.watchDocumentos(),
      builder: (context, snapshot) {
        Documento? doc = widget.initialDocumento;

        if (snapshot.hasData) {
          final found = snapshot.data!.cast<Documento?>().firstWhere(
            (d) => d?.id == widget.documentoId,
            orElse: () => widget.initialDocumento,
          );
          if (found != null) {
            doc = found;
          }
        }

        if (doc == null) {
          return Scaffold(
            backgroundColor: colors.scaffoldBackground,
            appBar: AppBar(title: const Text('Visor de documento')),
            body: Center(
              child: Text(
                'Documento no encontrado',
                style: typography.bodyMedium.copyWith(color: colors.error),
              ),
            ),
          );
        }

        // Detección real de archivo físico faltante en el teléfono
        final faltanArchivosFisicos =
            _debeVerificarArchivosEnDisco &&
            doc.hojas.isNotEmpty &&
            doc.hojas.every((h) => !File(h.ruta).existsSync());
        if (faltanArchivosFisicos) {
          return _buildArchivoInexistenteScaffold(context, doc.id);
        }

        final currentDoc = doc;
        final esPdfImportado = currentDoc.esPdfImportado;
        final esArchivoNoPdf = currentDoc.esArchivoAdjunto && !esPdfImportado;
        final totalHojas = esPdfImportado
            ? (_pdfTotalPaginas ?? 1)
            : (currentDoc.hojas.isNotEmpty ? currentDoc.hojas.length : 1);

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black.withValues(alpha: 0.8),
            elevation: 0,
            iconTheme: const IconThemeData(color: Colors.white),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentDoc.titulo,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (totalHojas > 1)
                  Text(
                    '${_paginaActual + 1}/$totalHojas',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  )
                else if (currentDoc.esArchivoAdjunto)
                  Text(
                    'Archivo ${currentDoc.formatoPrincipal.etiqueta}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
            actions: [
              if (!esArchivoNoPdf)
                IconButton(
                  icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
                  tooltip: 'Ver / Imprimir PDF',
                  onPressed: () => _abrirOpcionesPdf(currentDoc),
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (value) {
                  switch (value) {
                    case 'editar':
                      _abrirDialogoEditar(currentDoc);
                    case 'compartir':
                      _compartir(currentDoc);
                    case 'eliminar':
                      _abrirDialogoEliminar(currentDoc);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'editar',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 20),
                        SizedBox(width: 12),
                        Text('Editar datos'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'compartir',
                    child: Row(
                      children: [
                        Icon(Icons.share_outlined, size: 20),
                        SizedBox(width: 12),
                        Text('Compartir'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'eliminar',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 20, color: Colors.red),
                        SizedBox(width: 12),
                        Text('Eliminar', style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Stack(
            children: [
              // Visor según el tipo físico del archivo: PDF importado, archivo Office o fotos escaneadas
              if (esPdfImportado)
                PdfRasterPagesView(
                  filePath: currentDoc.hojas.first.ruta,
                  fallbackTitle: currentDoc.titulo,
                  onAbrirOCompartir: () => _compartir(currentDoc),
                  onPageInfoChanged: (current, total) {
                    if (!mounted) return;
                    if (_paginaActual != current || _pdfTotalPaginas != total) {
                      setState(() {
                        _paginaActual = current;
                        _pdfTotalPaginas = total;
                      });
                    }
                  },
                )
              else if (esArchivoNoPdf)
                Center(
                  child: ArchivoAdjuntoViewerCard(
                    titulo: currentDoc.titulo,
                    rutaArchivo: currentDoc.hojas.first.ruta,
                    formato: currentDoc.hojas.first.formatoArchivo,
                    extensionArchivo: currentDoc.hojas.first.extensionArchivo,
                    onAbrirOCompartir: () => _compartir(currentDoc),
                  ),
                )
              else
                PageView.builder(
                  itemCount: totalHojas,
                  onPageChanged: (index) {
                    setState(() {
                      _paginaActual = index;
                    });
                  },
                  itemBuilder: (context, index) {
                    final hoja =
                        currentDoc.hojas.isNotEmpty &&
                            index < currentDoc.hojas.length
                        ? currentDoc.hojas[index]
                        : null;

                    return _ZoomableDocumentPage(
                      documento: currentDoc,
                      hoja: hoja,
                      index: index,
                      totalHojas: totalHojas,
                    );
                  },
                ),

              // Panel inferior desplegable con datos del documento
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      _panelDetalleExpandido = !_panelDetalleExpandido;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    padding: EdgeInsetsDirectional.all(shapes.spaceBase),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(shapes.radiusLarge),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.shadow.withValues(alpha: 0.2),
                          blurRadius: 12,
                          offset: const Offset(0, -4),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: colors.hairline,
                                borderRadius: shapes.pillBorderRadius,
                              ),
                            ),
                          ),
                          SizedBox(height: shapes.spaceSmall),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Datos del documento',
                                style: typography.titleSection.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Icon(
                                _panelDetalleExpandido
                                    ? Icons.keyboard_arrow_down
                                    : Icons.keyboard_arrow_up,
                                color: colors.onSurfaceMuted,
                              ),
                            ],
                          ),
                          if (_panelDetalleExpandido) ...[
                            SizedBox(height: shapes.spaceBase),
                            _DatoFila(
                              etiqueta: 'Tipo',
                              valor: currentDoc.tipo.etiqueta,
                            ),
                            if (currentDoc.proveedor != null)
                              _DatoFila(
                                etiqueta: 'Proveedor',
                                valor: currentDoc.proveedor!,
                              ),
                            if (currentDoc.numeroComprobante != null)
                              _DatoFila(
                                etiqueta: 'N° Comprobante',
                                valor: currentDoc.numeroComprobante!,
                              ),
                            _DatoFila(
                              etiqueta: 'Fecha',
                              valor: currentDoc.fechaFormateada,
                            ),
                            if (currentDoc.hasMonto)
                              _DatoFila(
                                etiqueta: 'Monto',
                                valor: currentDoc.montoFormateado!,
                                isPrimary: true,
                              ),
                            if (currentDoc.nota != null &&
                                currentDoc.nota!.isNotEmpty)
                              _DatoFila(
                                etiqueta: 'Nota',
                                valor: currentDoc.nota!,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Página interactiva de visor con soporte para zoom por pellizco y por doble toque (F05).
class _ZoomableDocumentPage extends StatefulWidget {
  const _ZoomableDocumentPage({
    required this.documento,
    required this.hoja,
    required this.index,
    required this.totalHojas,
  });

  final Documento documento;
  final HojaDocumento? hoja;
  final int index;
  final int totalHojas;

  @override
  State<_ZoomableDocumentPage> createState() => _ZoomableDocumentPageState();
}

class _ZoomableDocumentPageState extends State<_ZoomableDocumentPage> {
  final TransformationController _transformationController =
      TransformationController();
  Offset _doubleTapLocalPosition = Offset.zero;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final currentScale = _transformationController.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _transformationController.value = Matrix4.identity();
      return;
    }

    const targetScale = 2.5;
    final dx = -_doubleTapLocalPosition.dx * (targetScale - 1.0);
    final dy = -_doubleTapLocalPosition.dy * (targetScale - 1.0);
    _transformationController.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final hoja = widget.hoja;
    final file = hoja != null ? File(hoja.ruta) : null;
    final tieneImagenReal = file != null && file.existsSync();

    return GestureDetector(
      onDoubleTapDown: (details) {
        _doubleTapLocalPosition = details.localPosition;
      },
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 0.8,
        maxScale: 5.0,
        child: Center(
          child: (tieneImagenReal && hoja != null)
              ? RotatedBox(
                  quarterTurns: hoja.rotacionGrados ~/ 90,
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          _FallbackDocumentCard(
                            documento: widget.documento,
                            index: widget.index,
                            totalHojas: widget.totalHojas,
                          ),
                    ),
                  ),
                )
              : _FallbackDocumentCard(
                  documento: widget.documento,
                  index: widget.index,
                  totalHojas: widget.totalHojas,
                ),
        ),
      ),
    );
  }
}

class _FallbackDocumentCard extends StatelessWidget {
  const _FallbackDocumentCard({
    required this.documento,
    required this.index,
    required this.totalHojas,
  });

  final Documento documento;
  final int index;
  final int totalHojas;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    return Container(
      margin: EdgeInsetsDirectional.all(shapes.spaceBase),
      padding: EdgeInsetsDirectional.all(shapes.spaceLarge),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: shapes.cardBorderRadius,
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(documento.tipo.icono, size: 72, color: colors.onSurface),
          SizedBox(height: shapes.spaceBase),
          Text(
            documento.titulo,
            textAlign: TextAlign.center,
            style: typography.titleSection.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: shapes.spaceSmall),
          Text(
            'Página ${index + 1} de $totalHojas',
            style: typography.bodyRegular.copyWith(
              color: colors.onSurfaceMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _DatoFila extends StatelessWidget {
  const _DatoFila({
    required this.etiqueta,
    required this.valor,
    this.isPrimary = false,
  });

  final String etiqueta;
  final String valor;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: shapes.spaceXSmall),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            etiqueta,
            style: typography.bodyRegular.copyWith(
              color: colors.onSurfaceMuted,
            ),
          ),
          Flexible(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: isPrimary
                  ? typography.bodyMedium.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w800,
                    )
                  : typography.bodyMedium.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
