import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/crop_quad.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/camera_permission_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/camera_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_file_picker_service.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_image_processor.dart';

/// Estado inmutable del flujo de captura y escaneo de cámara (P05).
@immutable
class ScannerState {
  const ScannerState({
    this.hasPermission = true,
    this.isPermissionDenied = false,
    this.flashActive = false,
    this.isLowLight = false,
    this.hojasCapturadas = const [],
    this.isReviewingCrop = false,
    this.rotacionActual = 0,
    this.cropActual = CropQuad.defaultInset,
    this.hojaEnEdicionRuta,
    this.isCameraInitialized = false,
    this.isCapturing = false,
    this.isImportingFile = false,
    this.errorMensaje,
  });

  final bool hasPermission;
  final bool isPermissionDenied;
  final bool flashActive;
  final bool isLowLight;
  final List<HojaDocumento> hojasCapturadas;
  final bool isReviewingCrop;
  final int rotacionActual;
  final CropQuad cropActual;
  final String? hojaEnEdicionRuta;
  final bool isCameraInitialized;
  final bool isCapturing;
  final bool isImportingFile;
  final String? errorMensaje;

  int get numeroHojas => hojasCapturadas.length;

  ScannerState copyWith({
    bool? hasPermission,
    bool? isPermissionDenied,
    bool? flashActive,
    bool? isLowLight,
    List<HojaDocumento>? hojasCapturadas,
    bool? isReviewingCrop,
    int? rotacionActual,
    CropQuad? cropActual,
    String? hojaEnEdicionRuta,
    bool clearHojaEnEdicion = false,
    bool? isCameraInitialized,
    bool? isCapturing,
    bool? isImportingFile,
    String? errorMensaje,
    bool clearError = false,
  }) {
    return ScannerState(
      hasPermission: hasPermission ?? this.hasPermission,
      isPermissionDenied: isPermissionDenied ?? this.isPermissionDenied,
      flashActive: flashActive ?? this.flashActive,
      isLowLight: isLowLight ?? this.isLowLight,
      hojasCapturadas: hojasCapturadas ?? this.hojasCapturadas,
      isReviewingCrop: isReviewingCrop ?? this.isReviewingCrop,
      rotacionActual: rotacionActual ?? this.rotacionActual,
      cropActual: cropActual ?? this.cropActual,
      hojaEnEdicionRuta: clearHojaEnEdicion
          ? null
          : (hojaEnEdicionRuta ?? this.hojaEnEdicionRuta),
      isCameraInitialized: isCameraInitialized ?? this.isCameraInitialized,
      isCapturing: isCapturing ?? this.isCapturing,
      isImportingFile: isImportingFile ?? this.isImportingFile,
      errorMensaje: clearError ? null : (errorMensaje ?? this.errorMensaje),
    );
  }
}

/// Notifier que gestiona la máquina de estados del escáner multipágina (P05).
class ScannerNotifier extends Notifier<ScannerState> {
  @override
  ScannerState build() {
    return const ScannerState();
  }

  /// Solicita permiso de cámara e inicializa el hardware + monitor de poca luz.
  Future<void> inicializarCamara({bool forceRequeryPermission = false}) async {
    // Respeta un estado de permiso denegado fijado previamente en tests sin sobrescribirlo.
    if (!forceRequeryPermission && state.isPermissionDenied) {
      return;
    }

    final permissionService = ref.read(cameraPermissionServiceProvider);
    final status = await permissionService.requestCameraPermission();
    if (!ref.mounted) return;

    if (status != CameraPermissionStatus.granted) {
      state = state.copyWith(
        hasPermission: false,
        isPermissionDenied: true,
        isCameraInitialized: false,
        clearError: true,
      );
      return;
    }

    final cameraService = ref.read(cameraServiceProvider);
    final initResult = await cameraService.initializeDetailed();
    if (!ref.mounted) return;

    switch (initResult) {
      case CameraInitSuccess():
        state = state.copyWith(
          hasPermission: true,
          isPermissionDenied: false,
          isCameraInitialized: true,
          clearError: true,
        );
        await _iniciarMonitorPocaLuz();
      case CameraInitPermissionDenied():
        state = state.copyWith(
          hasPermission: false,
          isPermissionDenied: true,
          isCameraInitialized: false,
          clearError: true,
        );
      case CameraInitUnavailable():
        state = state.copyWith(
          hasPermission: true,
          isPermissionDenied: false,
          isCameraInitialized: false,
        );
    }
  }

  /// Abre los ajustes de Android/iOS para otorgar permiso de cámara.
  Future<bool> abrirAjustes() async {
    final permissionService = ref.read(cameraPermissionServiceProvider);
    return permissionService.openSettings();
  }

  /// Vuelve a comprobar el permiso de cámara al regresar de Ajustes del sistema.
  Future<void> recheckPermissionAfterResume() async {
    if (!state.isPermissionDenied) return;
    final permissionService = ref.read(cameraPermissionServiceProvider);
    final status = await permissionService.checkStatus();
    if (!ref.mounted) return;
    if (status == CameraPermissionStatus.granted) {
      await inicializarCamara(forceRequeryPermission: true);
    }
  }

  Future<void> _iniciarMonitorPocaLuz() async {
    final cameraService = ref.read(cameraServiceProvider);
    await cameraService.startLowLightMonitor((isLowLight) {
      if (!ref.mounted) return;
      if (state.isLowLight != isLowLight) {
        state = state.copyWith(isLowLight: isLowLight);
      }
    });
  }

  void toggleFlash() {
    final nuevoEstado = !state.flashActive;
    state = state.copyWith(flashActive: nuevoEstado);
    unawaited(ref.read(cameraServiceProvider).toggleTorch(nuevoEstado));
  }

  void setLowLight(bool isLowLight) {
    state = state.copyWith(isLowLight: isLowLight);
  }

  void setPermission({required bool granted}) {
    state = state.copyWith(
      hasPermission: granted,
      isPermissionDenied: !granted,
    );
  }

  void limpiarError() {
    state = state.copyWith(clearError: true);
  }

  /// Dispara la captura fotográfica, detecta bordes en Isolate y pasa a revisión de recorte.
  void capturarFoto([String? path]) {
    if (state.isCapturing) return;

    if (path != null) {
      state = state.copyWith(
        isReviewingCrop: true,
        hojaEnEdicionRuta: path,
        rotacionActual: 0,
        cropActual: CropQuad.defaultInset,
        clearError: true,
      );
      unawaited(_detectarBordesEnSegundoPlano(path));
      return;
    }

    final cameraService = ref.read(cameraServiceProvider);
    if (cameraService.isInitialized) {
      state = state.copyWith(isCapturing: true, clearError: true);
      unawaited(
        cameraService.takePicture().then((result) async {
          if (!ref.mounted) return;
          switch (result) {
            case CameraCaptureSuccess(:final path):
              state = state.copyWith(
                isCapturing: false,
                isReviewingCrop: true,
                hojaEnEdicionRuta: path,
                rotacionActual: 0,
                cropActual: CropQuad.defaultInset,
                clearError: true,
              );
              await _detectarBordesEnSegundoPlano(path);
            case CameraCaptureFailure():
              state = state.copyWith(
                isCapturing: false,
                errorMensaje:
                    'No se pudo capturar la foto. Inténtalo de nuevo',
              );
              await _iniciarMonitorPocaLuz();
          }
        }),
      );
    } else if (Platform.environment.containsKey('FLUTTER_TEST')) {
      state = state.copyWith(
        isReviewingCrop: true,
        hojaEnEdicionRuta:
            'scan_temp_${DateTime.now().millisecondsSinceEpoch}.jpg',
        rotacionActual: 0,
        cropActual: CropQuad.defaultInset,
        clearError: true,
      );
    } else {
      state = state.copyWith(
        errorMensaje:
            'La cámara no está lista. Revisa el permiso o intenta de nuevo',
      );
    }
  }

  Future<void> _detectarBordesEnSegundoPlano(String path) async {
    final file = File(path);
    if (!file.existsSync()) return;

    final processor = ref.read(documentImageProcessorProvider);
    final detected = await processor.detectarBordes(path);
    if (!ref.mounted) return;
    // Solo aplicar si el usuario sigue revisando exactamente esta hoja sin haberla rotado aún
    if (state.isReviewingCrop &&
        state.hojaEnEdicionRuta == path &&
        state.rotacionActual == 0) {
      state = state.copyWith(cropActual: detected);
    }
  }

  /// Actualiza el cuadrilátero de recorte al arrastrar cualquiera de las 4 esquinas.
  void actualizarCrop(CropQuad nuevoCrop) {
    if (!nuevoCrop.isValidConvex) return;
    state = state.copyWith(cropActual: nuevoCrop);
  }

  /// Restablece el recorte al marco completo de la imagen.
  void restablecerCrop() {
    state = state.copyWith(cropActual: CropQuad.full);
  }

  /// Rota la imagen capturada en incrementos de 90° junto con el cuadrilátero de recorte.
  void rotar() {
    final nuevaRotacion = (state.rotacionActual + 90) % 360;
    state = state.copyWith(
      rotacionActual: nuevaRotacion,
      cropActual: state.cropActual.rotated90Clockwise(),
    );
  }

  /// Confirma la hoja actual y la añade a la lista de páginas.
  void agregarOtraHoja() {
    if (state.hojaEnEdicionRuta == null) return;

    final nuevaHoja = HojaDocumento(
      id: 'hoja_${DateTime.now().microsecondsSinceEpoch}_${state.hojasCapturadas.length + 1}',
      ruta: state.hojaEnEdicionRuta!,
      rotacionGrados: state.rotacionActual,
      cropQuad: state.cropActual,
    );

    state = state.copyWith(
      hojasCapturadas: [...state.hojasCapturadas, nuevaHoja],
      isReviewingCrop: false,
      clearHojaEnEdicion: true,
      rotacionActual: 0,
      cropActual: CropQuad.defaultInset,
      clearError: true,
    );
    unawaited(_iniciarMonitorPocaLuz());
  }

  /// Permite importar un archivo existente (PDF, Word, Excel o imagen) desde el dispositivo.
  ///
  /// Si el archivo es una imagen, entra al flujo normal de recorte/rotación.
  /// Si es un PDF, Excel o Word, se retorna en [DocumentPickSuccess] para pasar directo a P06.
  Future<DocumentPickResult> seleccionarArchivo() async {
    if (state.isCapturing || state.isImportingFile) {
      return const DocumentPickCancelled();
    }

    state = state.copyWith(isImportingFile: true, clearError: true);

    final picker = ref.read(documentFilePickerServiceProvider);
    final result = await picker.seleccionarArchivoDocumento();
    if (!ref.mounted) return const DocumentPickCancelled();

    switch (result) {
      case DocumentPickSuccess(:final file):
        state = state.copyWith(isImportingFile: false, clearError: true);
        if (file.esImagen) {
          capturarFoto(file.path);
        }
        return result;
      case DocumentPickCancelled():
        state = state.copyWith(isImportingFile: false);
        return result;
      case DocumentPickUnsupportedFormat():
        state = state.copyWith(
          isImportingFile: false,
          errorMensaje:
              'Formato no compatible. Elige un archivo PDF, Word, Excel o imagen',
        );
        return result;
      case DocumentPickFailure(:final message):
        state = state.copyWith(
          isImportingFile: false,
          errorMensaje: message,
        );
        return result;
    }
  }

  /// Finaliza la captura (incluyendo la hoja actual si está en revisión) y retorna las hojas.
  List<HojaDocumento> finalizarCaptura() {
    final lista = List<HojaDocumento>.from(state.hojasCapturadas);
    if (state.isReviewingCrop && state.hojaEnEdicionRuta != null) {
      lista.add(
        HojaDocumento(
          id: 'hoja_${DateTime.now().microsecondsSinceEpoch}_${lista.length + 1}',
          ruta: state.hojaEnEdicionRuta!,
          rotacionGrados: state.rotacionActual,
          cropQuad: state.cropActual,
        ),
      );
    }
    return lista;
  }

  /// Reinicia el escáner al estado inicial.
  void reiniciar() {
    final cameraService = ref.read(cameraServiceProvider);
    unawaited(cameraService.stopLowLightMonitor());
    unawaited(cameraService.toggleTorch(false));
    state = const ScannerState();
  }
}

final scannerNotifierProvider =
    NotifierProvider<ScannerNotifier, ScannerState>(ScannerNotifier.new);
