import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/formato_archivo_documento.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Retorna los colores semánticos `(fondo, texto)` para un [FormatoArchivoDocumento].
(Color bg, Color fg) formatoArchivoColors(
  AppColors colors,
  FormatoArchivoDocumento formato,
) {
  return switch (formato) {
    FormatoArchivoDocumento.pdf => (colors.errorContainer, colors.error),
    FormatoArchivoDocumento.excel => (
      colors.successContainer,
      colors.onSuccessContainer,
    ),
    FormatoArchivoDocumento.word => (colors.docGuiaBg, colors.docGuiaText),
    FormatoArchivoDocumento.imagen || FormatoArchivoDocumento.otro => (
      colors.primaryContainer,
      colors.onPrimaryContainer,
    ),
  };
}

/// Formatea un tamaño en bytes a texto legible (`"120 KB"`, `"1.4 MB"`).
String? formatearTamanoArchivo(String ruta) {
  try {
    final file = File(ruta);
    if (!file.existsSync()) return null;
    final bytes = file.lengthSync();
    if (bytes <= 0) return null;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  } catch (_) {
    return null;
  }
}

/// Insignia compacta para distinguir el formato de un archivo adjunto (PDF, Excel, Word).
class ArchivoFormatoBadge extends StatelessWidget {
  const ArchivoFormatoBadge({
    required this.formato,
    this.extensionTexto,
    super.key,
  });

  final FormatoArchivoDocumento formato;
  final String? extensionTexto;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);
    final (bg, fg) = formatoArchivoColors(colors, formato);

    final label = (extensionTexto != null && extensionTexto!.isNotEmpty)
        ? '${formato.etiqueta} (.${extensionTexto!.toLowerCase()})'
        : formato.etiqueta;

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: shapes.spaceSmall,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: shapes.pillBorderRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(formato.icono, size: 12, color: fg),
          SizedBox(width: shapes.spaceXSmall),
          Text(
            label,
            style: typography.labelSubtle.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Visor de páginas PDF rasterizadas con `package:printing` (soporta pellizco y doble toque).
class PdfRasterPagesView extends StatefulWidget {
  const PdfRasterPagesView({
    required this.filePath,
    required this.fallbackTitle,
    this.onPageInfoChanged,
    this.onAbrirOCompartir,
    super.key,
  });

  final String filePath;
  final String fallbackTitle;
  final void Function(int currentPage, int totalPages)? onPageInfoChanged;
  final VoidCallback? onAbrirOCompartir;

  @override
  State<PdfRasterPagesView> createState() => _PdfRasterPagesViewState();
}

class _PdfRasterPagesViewState extends State<PdfRasterPagesView> {
  List<Uint8List>? _pages;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_rasterizePdf());
  }

  @override
  void didUpdateWidget(covariant PdfRasterPagesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_rasterizePdf());
    }
  }

  Future<void> _rasterizePdf() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }

    setState(() {
      _loading = true;
      _failed = false;
    });

    try {
      final file = File(widget.filePath);
      if (!file.existsSync()) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }

      final bytes = await file.readAsBytes();
      final rendered = <Uint8List>[];
      await for (final page in Printing.raster(bytes, dpi: 140)) {
        final png = await page.toPng();
        rendered.add(png);
        if (!mounted) return;
      }

      if (!mounted) return;
      if (rendered.isEmpty) {
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }

      setState(() {
        _pages = rendered;
        _loading = false;
      });
      widget.onPageInfoChanged?.call(0, rendered.length);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: colors.primary),
            SizedBox(height: shapes.spaceBase),
            Text(
              'Cargando páginas del PDF...',
              style: typography.bodyRegular.copyWith(color: Colors.white70),
            ),
          ],
        ),
      );
    }

    final pages = _pages;
    if (_failed || pages == null || pages.isEmpty) {
      return Center(
        child: ArchivoAdjuntoViewerCard(
          titulo: widget.fallbackTitle,
          rutaArchivo: widget.filePath,
          formato: FormatoArchivoDocumento.pdf,
          extensionArchivo: 'pdf',
          onAbrirOCompartir: widget.onAbrirOCompartir,
        ),
      );
    }

    return PageView.builder(
      itemCount: pages.length,
      onPageChanged: (index) {
        widget.onPageInfoChanged?.call(index, pages.length);
      },
      itemBuilder: (context, index) {
        return InteractiveViewer(
          minScale: 0.8,
          maxScale: 5.0,
          child: Center(
            child: Padding(
              padding: EdgeInsetsDirectional.all(shapes.spaceSmall),
              child: Image.memory(
                pages[index],
                fit: BoxFit.contain,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tarjeta central de visor para archivos adjuntos (Excel, Word, CSV o fallback PDF).
class ArchivoAdjuntoViewerCard extends StatelessWidget {
  const ArchivoAdjuntoViewerCard({
    required this.titulo,
    required this.rutaArchivo,
    required this.formato,
    required this.extensionArchivo,
    this.onAbrirOCompartir,
    super.key,
  });

  final String titulo;
  final String rutaArchivo;
  final FormatoArchivoDocumento formato;
  final String extensionArchivo;
  final VoidCallback? onAbrirOCompartir;

  List<String> _leerVistaPreviaCsv() {
    if (extensionArchivo.toLowerCase() != 'csv') return const [];
    try {
      final file = File(rutaArchivo);
      if (!file.existsSync()) return const [];
      final lines = file.readAsLinesSync();
      return lines.where((l) => l.trim().isNotEmpty).take(6).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);
    final (badgeBg, badgeFg) = formatoArchivoColors(colors, formato);
    final tamano = formatearTamanoArchivo(rutaArchivo);
    final csvLines = _leerVistaPreviaCsv();

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        shapes.spaceBase,
        shapes.spaceBase,
        shapes.spaceBase,
        140,
      ),
      child: Container(
        padding: EdgeInsetsDirectional.all(shapes.spaceLarge),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: shapes.cardBorderRadius,
          border: Border.all(color: colors.hairline, width: colors.hairlineWidth),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: shapes.cardBorderRadius,
              ),
              child: Icon(formato.icono, size: 40, color: badgeFg),
            ),
            SizedBox(height: shapes.spaceBase),
            ArchivoFormatoBadge(
              formato: formato,
              extensionTexto: extensionArchivo,
            ),
            SizedBox(height: shapes.spaceMedium),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: typography.titleSection.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (tamano != null) ...[
              SizedBox(height: shapes.spaceXSmall),
              Text(
                'Archivo local · $tamano',
                style: typography.labelSubtle.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ],
            if (csvLines.isNotEmpty) ...[
              SizedBox(height: shapes.spaceBase),
              Container(
                width: double.infinity,
                padding: EdgeInsetsDirectional.all(shapes.spaceMedium),
                decoration: BoxDecoration(
                  color: colors.scaffoldBackground,
                  borderRadius: shapes.smallBorderRadius,
                  border: Border.all(
                    color: colors.hairline,
                    width: colors.hairlineWidth,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Vista previa rápida',
                      style: typography.labelUppercase.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                    SizedBox(height: shapes.spaceXSmall),
                    ...csvLines.map(
                      (line) => Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: typography.labelSubtle.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              SizedBox(height: shapes.spaceSmall),
              Text(
                'Guardado de forma segura en tu teléfono. Puedes abrirlo con una app compatible o compartirlo.',
                textAlign: TextAlign.center,
                style: typography.bodyRegular.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ],
            if (onAbrirOCompartir != null) ...[
              SizedBox(height: shapes.spaceLarge),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onAbrirOCompartir,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Abrir o compartir archivo'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    shape: shapes.mediumShape(),
                    padding: EdgeInsetsDirectional.symmetric(
                      vertical: shapes.spaceMedium,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
