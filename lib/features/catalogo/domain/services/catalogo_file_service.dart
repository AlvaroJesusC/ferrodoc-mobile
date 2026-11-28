import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Archivo CSV seleccionado por el usuario desde el almacenamiento local.
class CsvPickedFile {
  const CsvPickedFile({
    required this.fileName,
    required this.content,
  });

  final String fileName;
  final String content;
}

/// Contrato desacoplado para seleccionar un archivo CSV de catálogo (F07 / P09).
abstract interface class CatalogoFileService {
  Future<CsvPickedFile?> seleccionarArchivoCsv();
}

/// Implementación real conectada a `file_picker` con soporte UTF-8 y Latin-1 (Excel).
class DeviceCatalogoFileService implements CatalogoFileService {
  const DeviceCatalogoFileService();

  @override
  Future<CsvPickedFile?> seleccionarArchivoCsv() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }

    try {
      // FileType.any evita restricciones de MIME en Android con archivos .csv exportados de Excel
      final result = await FilePicker.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return null;

      final file = result.files.first;
      List<int>? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return null;

      String decoded;
      try {
        decoded = utf8.decode(bytes);
      } catch (_) {
        // Fallback para archivos CSV guardados en Windows-1252 / ISO-8859-1 desde Excel
        decoded = latin1.decode(bytes);
      }

      // Quitar BOM UTF-8 si viene de Excel
      if (decoded.startsWith('\uFEFF')) {
        decoded = decoded.substring(1);
      }

      return CsvPickedFile(fileName: file.name, content: decoded);
    } catch (_) {
      return null;
    }
  }
}

/// Fake determinista para pruebas unitarias y de widgets.
class FakeCatalogoFileService implements CatalogoFileService {
  FakeCatalogoFileService({this.mockFile});

  CsvPickedFile? mockFile;
  int pickCalls = 0;

  @override
  Future<CsvPickedFile?> seleccionarArchivoCsv() async {
    pickCalls++;
    return mockFile;
  }
}

final catalogoFileServiceProvider = Provider<CatalogoFileService>((ref) {
  return const DeviceCatalogoFileService();
});
