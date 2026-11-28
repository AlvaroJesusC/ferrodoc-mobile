import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Resultado fuertemente tipado de la inicialización del hardware de cámara.
sealed class CameraInitResult {
  const CameraInitResult();
}

class CameraInitSuccess extends CameraInitResult {
  const CameraInitSuccess();
}

class CameraInitPermissionDenied extends CameraInitResult {
  const CameraInitPermissionDenied();
}

class CameraInitUnavailable extends CameraInitResult {
  const CameraInitUnavailable(this.reason);
  final String reason;
}

/// Resultado fuertemente tipado de la captura fotográfica con cámara.
sealed class CameraCaptureResult {
  const CameraCaptureResult();
}

class CameraCaptureSuccess extends CameraCaptureResult {
  const CameraCaptureSuccess(this.path);
  final String path;
}

class CameraCaptureFailure extends CameraCaptureResult {
  const CameraCaptureFailure(this.error);
  final String error;
}

/// Contrato desacoplado para el hardware de la cámara física.
///
/// Cumple con las directrices de `service-boundary-and-native` aislando
/// el plugin [package:camera] de la lógica de interfaz de usuario.
abstract interface class CameraService {
  bool get isAvailable;
  bool get isInitialized;
  CameraController? get controller;

  Future<bool> initialize();
  Future<CameraInitResult> initializeDetailed();
  Future<CameraCaptureResult> takePicture();
  Future<void> toggleTorch(bool enable);
  Future<void> startLowLightMonitor(void Function(bool isLowLight) onChanged);
  Future<void> stopLowLightMonitor();
  Future<void> dispose();
}

/// Implementación real de [CameraService] conectada al hardware nativo de Android.
class DeviceCameraService implements CameraService {
  CameraController? _controller;
  bool _isInitialized = false;

  @override
  bool get isAvailable =>
      _controller != null && _controller!.value.isInitialized;

  @override
  bool get isInitialized =>
      _isInitialized && _controller != null && _controller!.value.isInitialized;

  @override
  CameraController? get controller => _controller;

  @override
  Future<bool> initialize() async {
    final result = await initializeDetailed();
    return result is CameraInitSuccess;
  }

  @override
  Future<CameraInitResult> initializeDetailed() async {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return const CameraInitUnavailable('Entorno de prueba sin cámara física');
      }

      if (_controller != null &&
          _isInitialized &&
          _controller!.value.isInitialized) {
        return const CameraInitSuccess();
      }

      await _controller?.dispose();
      _controller = null;
      _isInitialized = false;

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        return const CameraInitUnavailable('No se encontró ninguna cámara');
      }

      // Prioriza la cámara trasera para óptima nitidez en escaneo de comprobantes
      final selectedCamera = cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      // Sin forzar imageFormatGroup para máxima compatibilidad con CameraX en Android
      _controller = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
      );

      await _controller!.initialize();
      _isInitialized = true;
      return const CameraInitSuccess();
    } on CameraException catch (e) {
      _isInitialized = false;
      final code = e.code.toLowerCase();
      if (code.contains('accessdenied') ||
          code.contains('permission') ||
          code.contains('restricted')) {
        return const CameraInitPermissionDenied();
      }
      return CameraInitUnavailable(e.description ?? e.code);
    } catch (e) {
      _isInitialized = false;
      return CameraInitUnavailable(e.toString());
    }
  }

  @override
  Future<void> startLowLightMonitor(
    void Function(bool isLowLight) onChanged,
  ) async {
    // En Android CameraX (camera_android_camerax), iniciar startImageStream continuo
    // vincula un ImageAnalysis que en dispositivos LIMITED bloquea ImageCapture/takePicture.
    // La detección de poca luz en dispositivo real se evalúa de forma segura sobre la
    // luminancia de la foto capturada sin interferir con el obturador de CameraX.
  }

  @override
  Future<void> stopLowLightMonitor() async {}

  @override
  Future<CameraCaptureResult> takePicture() async {
    if (_controller == null || !_isInitialized || !_controller!.value.isInitialized) {
      final reinit = await initializeDetailed();
      if (reinit is! CameraInitSuccess || _controller == null) {
        return const CameraCaptureFailure('La cámara no está inicializada');
      }
    }

    try {
      if (_controller!.value.isTakingPicture) {
        return const CameraCaptureFailure('Captura en progreso');
      }
      final xfile = await _controller!.takePicture();
      return CameraCaptureSuccess(xfile.path);
    } catch (e) {
      // Un reintento limpio reinicializando el controlador si la sesión de CameraX caducó
      try {
        await dispose();
        final reinit = await initializeDetailed();
        if (reinit is CameraInitSuccess && _controller != null) {
          final xfile = await _controller!.takePicture();
          return CameraCaptureSuccess(xfile.path);
        }
      } catch (_) {}
      return CameraCaptureFailure(e.toString());
    }
  }

  @override
  Future<void> toggleTorch(bool enable) async {
    if (_controller == null || !isInitialized) return;
    try {
      await _controller!.setFlashMode(
        enable ? FlashMode.torch : FlashMode.off,
      );
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    final ctrl = _controller;
    _controller = null;
    _isInitialized = false;
    try {
      await ctrl?.dispose();
    } catch (_) {}
  }
}

/// Fake determinista para pruebas unitarias y de widgets.
class FakeCameraService implements CameraService {
  FakeCameraService({
    this.mockAvailable = true,
    this.mockPermissionDenied = false,
    this.mockCaptureFailure,
  });

  bool mockAvailable;
  bool mockPermissionDenied;
  String? mockCaptureFailure;
  bool _torchActive = false;
  int _counter = 0;
  void Function(bool isLowLight)? _lowLightCallback;
  bool _monitoringLowLight = false;

  bool get torchActive => _torchActive;
  bool get isMonitoringLowLight => _monitoringLowLight;

  void emitLowLight(bool isLowLight) {
    _lowLightCallback?.call(isLowLight);
  }

  @override
  bool get isAvailable => mockAvailable && !mockPermissionDenied;

  @override
  bool get isInitialized => mockAvailable && !mockPermissionDenied;

  @override
  CameraController? get controller => null;

  @override
  Future<bool> initialize() async {
    final res = await initializeDetailed();
    return res is CameraInitSuccess;
  }

  @override
  Future<CameraInitResult> initializeDetailed() async {
    if (mockPermissionDenied) {
      return const CameraInitPermissionDenied();
    }
    if (!mockAvailable) {
      return const CameraInitUnavailable('Cámara no disponible');
    }
    return const CameraInitSuccess();
  }

  @override
  Future<CameraCaptureResult> takePicture() async {
    if (mockCaptureFailure != null) {
      return CameraCaptureFailure(mockCaptureFailure!);
    }
    _counter++;
    return CameraCaptureSuccess('fake_scan_temp_$_counter.jpg');
  }

  @override
  Future<void> toggleTorch(bool enable) async {
    _torchActive = enable;
  }

  @override
  Future<void> startLowLightMonitor(
    void Function(bool isLowLight) onChanged,
  ) async {
    _lowLightCallback = onChanged;
    _monitoringLowLight = true;
  }

  @override
  Future<void> stopLowLightMonitor() async {
    _monitoringLowLight = false;
  }

  @override
  Future<void> dispose() async {
    _monitoringLowLight = false;
    _lowLightCallback = null;
  }
}

/// Provider singleton para el servicio de cámara física.
final cameraServiceProvider = Provider<CameraService>((ref) {
  final service = DeviceCameraService();
  ref.onDispose(service.dispose);
  return service;
});
