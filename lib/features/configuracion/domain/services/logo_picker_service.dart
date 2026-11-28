import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Origen de la imagen seleccionada para el logo del negocio (P23).
enum LogoSource {
  camera,
  gallery,
}

/// Contrato desacoplado para capturar/seleccionar, recortar y persistir el logo (F20 / P23).
abstract interface class LogoPickerService {
  /// Abre cámara o galería, recorta en cuadrado (<= 512px) en Isolate y guarda en disco.
  /// Retorna la ruta absoluta del archivo persistente o `null` si el usuario canceló.
  Future<String?> seleccionarYGuardarLogo(LogoSource source);

  /// Elimina el archivo físico del logo si existe.
  Future<void> eliminarLogoFisico(String? logoPath);
}

/// Implementación conectada a `image_picker` + procesamiento en `Isolate.run`.
class DeviceLogoPickerService implements LogoPickerService {
  const DeviceLogoPickerService();

  Future<Directory> _getConfigDir() async {
    final baseDir = Platform.environment.containsKey('FLUTTER_TEST')
        ? Directory.systemTemp
        : await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(baseDir.path, 'configuracion_aym'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  @override
  Future<String?> seleccionarYGuardarLogo(LogoSource source) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }

    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source == LogoSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 92,
      );
      if (xfile == null) return null;

      final rawBytes = await xfile.readAsBytes();
      if (rawBytes.isEmpty) return null;

      final pngBytes = await Isolate.run(() => _processLogoSquarePng(rawBytes));
      final dir = await _getConfigDir();
      final fileName =
          'logo_negocio_${DateTime.now().millisecondsSinceEpoch}.png';
      final targetPath = p.join(dir.path, fileName);
      await File(targetPath).writeAsBytes(pngBytes, flush: true);
      return targetPath;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> eliminarLogoFisico(String? logoPath) async {
    if (logoPath == null || logoPath.isEmpty) return;
    try {
      final file = File(logoPath);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }
}

Uint8List _processLogoSquarePng(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return rawBytes;
  final oriented = img.bakeOrientation(decoded);
  final squared = img.copyResizeCropSquare(
    oriented,
    size: oriented.width < 512 && oriented.height < 512
        ? (oriented.width < oriented.height ? oriented.width : oriented.height)
        : 512,
  );
  return Uint8List.fromList(img.encodePng(squared));
}

/// Fake determinista para pruebas unitarias y de widgets de selección de logo.
class FakeLogoPickerService implements LogoPickerService {
  FakeLogoPickerService({this.mockResultPath});

  String? mockResultPath;
  LogoSource? lastSource;
  int pickCalls = 0;

  @override
  Future<String?> seleccionarYGuardarLogo(LogoSource source) async {
    pickCalls++;
    lastSource = source;
    return mockResultPath;
  }

  @override
  Future<void> eliminarLogoFisico(String? logoPath) async {}
}

final logoPickerServiceProvider = Provider<LogoPickerService>((ref) {
  return const DeviceLogoPickerService();
});
