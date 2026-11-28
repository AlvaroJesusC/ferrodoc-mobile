import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Archivo seleccionado desde el dispositivo para restaurar un respaldo.
class RespaldoPickedFile {
  const RespaldoPickedFile({
    required this.name,
    required this.content,
    this.path,
  });

  final String name;
  final String content;
  final String? path;
}

/// Puerto desacoplado de E/S, selector de archivos y share sheet para respaldos (F19 / P22).
abstract interface class RespaldoFileGateway {
  /// Escribe atómicamente (`.tmp` -> rename) el archivo `.ferrodoc` en disco.
  Future<String> escribirArchivoRespaldo({
    required String fileName,
    required String contenido,
  });

  /// Elimina un archivo parcial o temporal si el respaldo se canceló.
  Future<void> eliminarArchivoTemporal(String path);

  /// Comparte el archivo físico `.ferrodoc` mediante el menú nativo del sistema (`share_plus`).
  Future<bool> compartirArchivoRespaldo(String filePath);

  /// Abre el selector de archivos del teléfono (`file_picker`) para elegir un `.ferrodoc`.
  Future<RespaldoPickedFile?> seleccionarArchivoRespaldo();
}

/// Implementación conectada a disco, `file_picker` y `share_plus`.
class DeviceRespaldoFileGateway implements RespaldoFileGateway {
  const DeviceRespaldoFileGateway();

  Future<Directory> _getRespaldosDir() async {
    final baseDir = Platform.environment.containsKey('FLUTTER_TEST')
        ? Directory.systemTemp
        : await getTemporaryDirectory();
    final dir = Directory(p.join(baseDir.path, 'respaldos_aym'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  @override
  Future<String> escribirArchivoRespaldo({
    required String fileName,
    required String contenido,
  }) async {
    final dir = await _getRespaldosDir();
    final targetPath = p.join(dir.path, fileName);
    final tmpFile = File('$targetPath.tmp');
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        tmpFile.writeAsStringSync(contenido, flush: true);
        final renamed = tmpFile.renameSync(targetPath);
        return renamed.path;
      }
      await tmpFile.writeAsString(contenido, flush: true);
      final renamed = await tmpFile.rename(targetPath);
      return renamed.path;
    } catch (_) {
      if (tmpFile.existsSync()) {
        try {
          tmpFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> eliminarArchivoTemporal(String path) async {
    try {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
      final tmp = File('$path.tmp');
      if (tmp.existsSync()) {
        tmp.deleteSync();
      }
    } catch (_) {}
  }

  @override
  Future<bool> compartirArchivoRespaldo(String filePath) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return File(filePath).existsSync();
    }

    try {
      final file = File(filePath);
      if (!file.existsSync()) return false;
      final fileName = p.basename(filePath);
      final result = await Share.shareXFiles(
        [
          XFile(
            filePath,
            mimeType: 'application/octet-stream',
            name: fileName,
          ),
        ],
        subject: 'Respaldo cifrado Ferretería AYM',
        text: 'Respaldo cifrado de datos y documentos de Ferrodoc ($fileName)',
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<RespaldoPickedFile?> seleccionarArchivoRespaldo() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return null;

      final picked = result.files.first;
      String? content;
      if (picked.bytes != null) {
        content = utf8.decode(picked.bytes!, allowMalformed: false);
      } else if (picked.path != null) {
        content = await File(picked.path!).readAsString();
      }
      if (content == null || content.trim().isEmpty) return null;

      return RespaldoPickedFile(
        name: picked.name,
        content: content,
        path: picked.path,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fake determinista para pruebas unitarias y de widgets.
class FakeRespaldoFileGateway implements RespaldoFileGateway {
  FakeRespaldoFileGateway({
    this.pickedFile,
    this.simulateNoSpace = false,
  });

  RespaldoPickedFile? pickedFile;
  bool simulateNoSpace;
  final Map<String, String> writtenFiles = {};
  int shareCalls = 0;
  int pickCalls = 0;
  String? lastSharedPath;

  @override
  Future<String> escribirArchivoRespaldo({
    required String fileName,
    required String contenido,
  }) async {
    if (simulateNoSpace) {
      throw const FileSystemException(
        'No space left on device',
        'respaldo.ferrodoc',
        OSError('No space left on device', 28),
      );
    }
    final path = '/fake/respaldos/$fileName';
    writtenFiles[path] = contenido;
    return path;
  }

  @override
  Future<void> eliminarArchivoTemporal(String path) async {
    writtenFiles.remove(path);
  }

  @override
  Future<bool> compartirArchivoRespaldo(String filePath) async {
    shareCalls++;
    lastSharedPath = filePath;
    return true;
  }

  @override
  Future<RespaldoPickedFile?> seleccionarArchivoRespaldo() async {
    pickCalls++;
    return pickedFile;
  }
}

final respaldoFileGatewayProvider = Provider<RespaldoFileGateway>((ref) {
  return const DeviceRespaldoFileGateway();
});
