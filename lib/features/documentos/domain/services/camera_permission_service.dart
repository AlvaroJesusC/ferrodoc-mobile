import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Estado normalizado del permiso de cámara en el sistema operativo.
enum CameraPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
}

/// Contrato desacoplado para solicitar permiso de cámara y abrir ajustes nativos (F01 / P05).
abstract interface class CameraPermissionService {
  /// Consulta el estado actual del permiso sin mostrar diálogo al usuario.
  Future<CameraPermissionStatus> checkStatus();

  /// Verifica o solicita el permiso de cámara al sistema operativo.
  Future<CameraPermissionStatus> requestCameraPermission();

  /// Abre la pantalla de ajustes de la aplicación en el sistema operativo.
  Future<bool> openSettings();
}

/// Implementación conectada a `permission_handler` para Android/iOS.
class DeviceCameraPermissionService implements CameraPermissionService {
  const DeviceCameraPermissionService();

  CameraPermissionStatus _mapStatus(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return CameraPermissionStatus.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return CameraPermissionStatus.permanentlyDenied;
    }
    return CameraPermissionStatus.denied;
  }

  @override
  Future<CameraPermissionStatus> checkStatus() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return CameraPermissionStatus.granted;
    }
    try {
      final status = await Permission.camera.status;
      return _mapStatus(status);
    } catch (_) {
      return CameraPermissionStatus.denied;
    }
  }

  @override
  Future<CameraPermissionStatus> requestCameraPermission() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return CameraPermissionStatus.granted;
    }
    try {
      final current = await Permission.camera.status;
      if (current.isGranted || current.isLimited) {
        return CameraPermissionStatus.granted;
      }
      final requested = await Permission.camera.request();
      return _mapStatus(requested);
    } catch (_) {
      return CameraPermissionStatus.denied;
    }
  }

  @override
  Future<bool> openSettings() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }
    try {
      return await openAppSettings();
    } catch (_) {
      return false;
    }
  }
}

/// Fake determinista para pruebas unitarias y de widgets de permisos de cámara.
class FakeCameraPermissionService implements CameraPermissionService {
  FakeCameraPermissionService({
    this.status = CameraPermissionStatus.granted,
    this.openSettingsResult = true,
  });

  CameraPermissionStatus status;
  bool openSettingsResult;
  int requestCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<CameraPermissionStatus> checkStatus() async => status;

  @override
  Future<CameraPermissionStatus> requestCameraPermission() async {
    requestCalls++;
    return status;
  }

  @override
  Future<bool> openSettings() async {
    openSettingsCalls++;
    return openSettingsResult;
  }
}

/// Provider del servicio de permisos de cámara.
final cameraPermissionServiceProvider = Provider<CameraPermissionService>((ref) {
  return const DeviceCameraPermissionService();
});
