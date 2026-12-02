import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/camera_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_file_picker_service.dart';
import 'package:ferrodoc_app/features/documentos/presentation/controllers/scanner_controller.dart';
import 'package:ferrodoc_app/features/documentos/presentation/guardar_documento_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/widgets/scanner_overlay_cropper.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';
import 'package:ferrodoc_app/theme/primitives.dart';

/// Pantalla P05: Escáner de documentos con cámara, recorte interactivo y multipágina (F01).
class EscanerDocumentosScreen extends ConsumerStatefulWidget {
  const EscanerDocumentosScreen({super.key});

  @override
  ConsumerState<EscanerDocumentosScreen> createState() =>
      _EscanerDocumentosScreenState();
}

class _EscanerDocumentosScreenState
    extends ConsumerState<EscanerDocumentosScreen>
    with WidgetsBindingObserver {
  CameraService? _cameraService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraService = ref.read(cameraServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(scannerNotifierProvider.notifier).inicializarCamara());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_cameraService?.dispose());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        ref
            .read(scannerNotifierProvider.notifier)
            .recheckPermissionAfterResume(),
      );
    }
  }

  Future<bool> _confirmarDescarte() async {
    final state = ref.read(scannerNotifierProvider);
    final tieneHojas =
        state.hojasCapturadas.isNotEmpty || state.isReviewingCrop;

    if (!tieneHojas) return true;

    final resultado = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = AppColors.of(context);
        final shapes = AppShapes.of(context);
        final typography = AppTypography.of(context);

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: shapes.cardBorderRadius),
          backgroundColor: colors.surface,
          title: Text(
            '¿Descartar el escaneo?',
            style: typography.titleSection.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Se perderán las hojas capturadas',
            style: typography.bodyRegular.copyWith(
              color: colors.onSurfaceMuted,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                'Seguir escaneando',
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onErrorContainer,
              ),
              child: const Text('Descartar'),
            ),
          ],
        );
      },
    );

    return resultado ?? false;
  }

  void _onContinuar(
    List<HojaDocumento> hojas, {
    String? nombreArchivoOriginal,
  }) {
    if (hojas.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => GuardarDocumentoScreen(
          hojas: hojas,
          nombreArchivoOriginal: nombreArchivoOriginal,
        ),
      ),
    );
  }

  Future<void> _onImportarArchivo() async {
    final notifier = ref.read(scannerNotifierProvider.notifier);
    final result = await notifier.seleccionarArchivo();
    if (!mounted) return;

    switch (result) {
      case DocumentPickSuccess(:final file) when !file.esImagen:
        final hojaArchivo = HojaDocumento(
          id: 'archivo_${DateTime.now().microsecondsSinceEpoch}',
          ruta: file.path,
        );
        _onContinuar(
          [hojaArchivo],
          nombreArchivoOriginal: file.name,
        );
      case DocumentPickSuccess():
      case DocumentPickCancelled():
        break;
      case DocumentPickUnsupportedFormat():
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Formato no compatible. Elige un archivo PDF, Word, Excel o imagen',
            ),
          ),
        );
      case DocumentPickFailure(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final scannerState = ref.watch(scannerNotifierProvider);
    final notifier = ref.read(scannerNotifierProvider.notifier);

    // 1. Estado sin permiso de cámara
    if (scannerState.isPermissionDenied) {
      return Scaffold(
        backgroundColor: colors.scaffoldBackground,
        appBar: AppBar(
          title: const Text('Escáner de documentos'),
          backgroundColor: colors.surface,
        ),
        body: Center(
          child: Padding(
            padding: EdgeInsetsDirectional.all(shapes.spaceLarge),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.no_photography_outlined,
                  size: 64,
                  color: colors.error,
                ),
                SizedBox(height: shapes.spaceBase),
                Text(
                  'Necesitamos la cámara para escanear',
                  textAlign: TextAlign.center,
                  style: typography.titleCard.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: shapes.spaceLarge),
                FilledButton(
                  onPressed: () async {
                    await notifier.abrirAjustes();
                    if (!context.mounted) return;
                    await notifier.recheckPermissionAfterResume();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  ),
                  child: const Text('Abrir ajustes'),
                ),
                SizedBox(height: shapes.spaceSmall),
                OutlinedButton.icon(
                  onPressed: scannerState.isImportingFile
                      ? null
                      : () => unawaited(_onImportarArchivo()),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Subir archivo (PDF, Excel, Word)'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.primary,
                    side: BorderSide(
                      color: colors.primary,
                      width: colors.hairlineWidth,
                    ),
                  ),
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final descartar = await _confirmarDescarte();
        if (descartar && context.mounted) {
          notifier.reiniciar();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () async {
              final descartar = await _confirmarDescarte();
              if (descartar && context.mounted) {
                notifier.reiniciar();
                Navigator.of(context).pop();
              }
            },
          ),
          title: Text(
            scannerState.isReviewingCrop
                ? 'Ajustar recorte'
                : 'Hoja ${scannerState.numeroHojas + 1}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          actions: [
            if (scannerState.isReviewingCrop &&
                !scannerState.cropActual.isFullFrame)
              TextButton(
                onPressed: notifier.restablecerCrop,
                child: const Text(
                  'Sin recorte',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            IconButton(
              icon: Icon(
                scannerState.flashActive ? Icons.flash_on : Icons.flash_off,
                color: scannerState.flashActive ? Colors.amber : Colors.white,
              ),
              onPressed: notifier.toggleFlash,
            ),
          ],
        ),
        body: Column(
          children: [
            // Sugerencia de poca luz si está activa
            if (scannerState.isLowLight &&
                !scannerState.flashActive &&
                !scannerState.isReviewingCrop)
              Container(
                width: double.infinity,
                padding: EdgeInsetsDirectional.symmetric(
                  vertical: shapes.spaceSmall,
                  horizontal: shapes.spaceBase,
                ),
                color: colors.backupButton,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lightbulb_outline,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(width: shapes.spaceSmall),
                    Flexible(
                      child: Text(
                        'Hay poca luz. Prueba con el flash',
                        style: typography.labelSubtle.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Aviso de error de captura / cámara (sin fallback silencioso)
            if (scannerState.errorMensaje != null)
              Container(
                width: double.infinity,
                padding: EdgeInsetsDirectional.symmetric(
                  vertical: shapes.spaceSmall,
                  horizontal: shapes.spaceBase,
                ),
                color: colors.error,
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(width: shapes.spaceSmall),
                    Expanded(
                      child: Text(
                        scannerState.errorMensaje!,
                        style: typography.labelSubtle.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        notifier.limpiarError();
                        unawaited(notifier.inicializarCamara());
                      },
                      child: const Text(
                        'Reintentar',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Visor central
            Expanded(
              child: Center(
                child: scannerState.isReviewingCrop
                    ? ScannerOverlayCropper(
                        rotacionGrados: scannerState.rotacionActual,
                        imagenRuta: scannerState.hojaEnEdicionRuta,
                        cropQuad: scannerState.cropActual,
                        onCropChanged: notifier.actualizarCrop,
                      )
                    : _CameraViewfinder(
                        numeroHoja: scannerState.numeroHojas + 1,
                      ),
              ),
            ),

            // Panel inferior de controles
            Container(
              padding: EdgeInsetsDirectional.all(shapes.spaceBase),
              decoration: BoxDecoration(
                color: Primitives.neutral800,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(shapes.radiusLarge),
                ),
              ),
              child: SafeArea(
                top: false,
                child: scannerState.isReviewingCrop
                    ? _ReviewControls(
                        onRotar: notifier.rotar,
                        onAgregarOtraHoja: notifier.agregarOtraHoja,
                        onContinuar: () {
                          final hojas = notifier.finalizarCaptura();
                          _onContinuar(hojas);
                        },
                      )
                    : _CaptureControls(
                        hojasCapturadas: scannerState.numeroHojas,
                        isCapturing: scannerState.isCapturing,
                        isImportingFile: scannerState.isImportingFile,
                        onCapturar: () => notifier.capturarFoto(),
                        onImportarArchivo: () =>
                            unawaited(_onImportarArchivo()),
                        onContinuarSiHayHojas: scannerState.numeroHojas > 0
                            ? () {
                                final hojas = notifier.finalizarCaptura();
                                _onContinuar(hojas);
                              }
                            : null,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraViewfinder extends ConsumerWidget {
  const _CameraViewfinder({required this.numeroHoja});

  final int numeroHoja;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shapes = AppShapes.of(context);
    final isInitialized = ref.watch(
      scannerNotifierProvider.select((s) => s.isCameraInitialized),
    );
    final cameraService = ref.watch(cameraServiceProvider);
    final hasLiveCamera = isInitialized &&
        cameraService.isAvailable &&
        cameraService.isInitialized &&
        cameraService.controller != null &&
        cameraService.controller!.value.isInitialized;

    final double portraitRatio;
    if (hasLiveCamera) {
      final raw = cameraService.controller!.value.aspectRatio;
      portraitRatio = raw > 1.0 ? (1.0 / raw) : raw;
    } else {
      portraitRatio = 3 / 4;
    }

    return AspectRatio(
      aspectRatio: portraitRatio,
      child: Container(
        margin: EdgeInsetsDirectional.all(shapes.spaceBase),
        decoration: BoxDecoration(
          color: Primitives.neutral900,
          borderRadius: shapes.cardBorderRadius,
          border: Border.all(color: Colors.white24, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            if (hasLiveCamera) ...[
              CameraPreview(cameraService.controller!),
              const _ScannerFramingOverlay(),
              Positioned(
                top: shapes.spaceBase,
                child: Container(
                  padding: EdgeInsetsDirectional.symmetric(
                    horizontal: shapes.spaceMedium,
                    vertical: shapes.spaceXSmall,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: shapes.pillBorderRadius,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.document_scanner,
                        size: 16,
                        color: Colors.white,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Apunta al documento dentro del recuadro',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.crop_free,
                      size: 72,
                      color: Colors.white38,
                    ),
                    SizedBox(height: shapes.spaceMedium),
                    const Text(
                      'Apunta al documento dentro del recuadro',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: shapes.spaceXSmall),
                    Text(
                      'El recorte se ajustará automáticamente',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.4),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ScannerFramingOverlay extends StatelessWidget {
  const _ScannerFramingOverlay();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Padding(
        padding: EdgeInsets.all(24.0),
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: _CornerBracket(isTop: true, isLeft: true),
            ),
            Align(
              alignment: Alignment.topRight,
              child: _CornerBracket(isTop: true, isLeft: false),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: _CornerBracket(isTop: false, isLeft: true),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: _CornerBracket(isTop: false, isLeft: false),
            ),
          ],
        ),
      ),
    );
  }
}

class _CornerBracket extends StatelessWidget {
  const _CornerBracket({required this.isTop, required this.isLeft});

  final bool isTop;
  final bool isLeft;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    const length = 28.0;
    const thickness = 3.5;

    return SizedBox(
      width: length,
      height: length,
      child: Stack(
        children: [
          Positioned(
            top: isTop ? 0 : null,
            bottom: isTop ? null : 0,
            left: isLeft ? 0 : null,
            right: isLeft ? null : 0,
            child: Container(
              width: length,
              height: thickness,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Positioned(
            top: isTop ? 0 : null,
            bottom: isTop ? null : 0,
            left: isLeft ? 0 : null,
            right: isLeft ? null : 0,
            child: Container(
              width: thickness,
              height: length,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CaptureControls extends StatelessWidget {
  const _CaptureControls({
    required this.hojasCapturadas,
    required this.isCapturing,
    required this.isImportingFile,
    required this.onCapturar,
    required this.onImportarArchivo,
    this.onContinuarSiHayHojas,
  });

  final int hojasCapturadas;
  final bool isCapturing;
  final bool isImportingFile;
  final VoidCallback onCapturar;
  final VoidCallback onImportarArchivo;
  final VoidCallback? onContinuarSiHayHojas;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);
    final busy = isCapturing || isImportingFile;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hojasCapturadas > 0) ...[
          Container(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: shapes.spaceMedium,
              vertical: shapes.spaceXSmall,
            ),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: shapes.pillBorderRadius,
            ),
            child: Text(
              '$hojasCapturadas ${hojasCapturadas == 1 ? "hoja capturada" : "hojas capturadas"}',
              style: typography.labelSubtle.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(height: shapes.spaceMedium),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // Botón para cargar archivo (PDF, Excel, Word o imagen) al lado del obturador
            SizedBox(
              width: 88,
              child: Semantics(
                button: true,
                label: 'Cargar archivo PDF, Excel, Word o imagen',
                child: Tooltip(
                  message: 'Subir PDF, Excel, Word o imagen',
                  child: InkWell(
                    onTap: busy ? null : onImportarArchivo,
                    borderRadius: shapes.mediumBorderRadius,
                    child: Padding(
                      padding: EdgeInsetsDirectional.symmetric(
                        vertical: shapes.spaceXSmall,
                        horizontal: shapes.spaceSmall,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white30,
                                width: 1.5,
                              ),
                            ),
                            child: isImportingFile
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.upload_file_outlined,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                          ),
                          SizedBox(height: shapes.spaceXSmall),
                          Text(
                            'Archivo',
                            style: typography.labelSubtle.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Botón principal obturador
            Semantics(
              button: true,
              label: 'Capturar hoja',
              child: GestureDetector(
                onTap: busy ? null : onCapturar,
                child: Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                  ),
                  child: isCapturing
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        )
                      : const DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                ),
              ),
            ),

            // Extremo derecho: Continuar si ya hay hojas o espacio balanceado
            SizedBox(
              width: 88,
              child: onContinuarSiHayHojas != null
                  ? TextButton(
                      onPressed: busy ? null : onContinuarSiHayHojas,
                      child: Text(
                        'Continuar',
                        style: typography.buttonLabel.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReviewControls extends StatelessWidget {
  const _ReviewControls({
    required this.onRotar,
    required this.onAgregarOtraHoja,
    required this.onContinuar,
  });

  final VoidCallback onRotar;
  final VoidCallback onAgregarOtraHoja;
  final VoidCallback onContinuar;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            OutlinedButton.icon(
              onPressed: onRotar,
              icon: const Icon(Icons.rotate_right, color: Colors.white),
              label: const Text(
                'Rotar',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.white24),
              ),
            ),
            OutlinedButton.icon(
              onPressed: onAgregarOtraHoja,
              icon: const Icon(
                Icons.add_photo_alternate_outlined,
                color: Colors.white,
              ),
              label: const Text(
                'Agregar otra hoja',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.white24),
              ),
            ),
          ],
        ),
        SizedBox(height: shapes.spaceMedium),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: onContinuar,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: shapes.smallBorderRadius,
              ),
            ),
            child: const Text(
              'Continuar',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }
}
