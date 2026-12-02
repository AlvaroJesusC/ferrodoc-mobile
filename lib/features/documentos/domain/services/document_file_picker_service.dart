import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/formato_archivo_documento.dart';

/// Archivo seleccionado por el usuario desde el almacenamiento del dispositivo (P05).
@immutable
class PickedDocumentFile {
  const PickedDocumentFile({
    required this.name,
    required this.path,
    required this.extension,
    this.sizeBytes,
  });

  final String name;
  final String path;
  final String extension;
  final int? sizeBytes;

  FormatoArchivoDocumento get formato =>
      FormatoArchivoDocumento.fromExtension(extension);

  bool get esImagen => formato == FormatoArchivoDocumento.imagen;

  /// Tamaño formateado para mostrar en vistas previas (ej. "245 KB", "1.4 MB").
  String? get tamanoFormateado {
    final bytes = sizeBytes;
    if (bytes == null || bytes <= 0) return null;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Resultado tipado de la selección de un archivo documental.
sealed class DocumentPickResult {
  const DocumentPickResult();
}

/// Archivo válido seleccionado correctamente.
final class DocumentPickSuccess extends DocumentPickResult {
  const DocumentPickSuccess(this.file);
  final PickedDocumentFile file;
}

/// El usuario cerró el selector sin elegir ningún archivo.
final class DocumentPickCancelled extends DocumentPickResult {
  const DocumentPickCancelled();
}

/// El archivo elegido tiene un formato fuera de los admitidos.
final class DocumentPickUnsupportedFormat extends DocumentPickResult {
  const DocumentPickUnsupportedFormat(this.extension);
  final String? extension;
}

/// Error técnico al leer o copiar el archivo desde el dispositivo.
final class DocumentPickFailure extends DocumentPickResult {
  const DocumentPickFailure(this.message);
  final String message;
}

/// Puerto inyectable para seleccionar archivos (PDF, Word, Excel o imagen) desde el dispositivo.
abstract interface class DocumentFilePickerService {
  Future<DocumentPickResult> seleccionarArchivoDocumento();
}

/// Implementación conectada al selector nativo de archivos (`file_picker`).
class DeviceDocumentFilePickerService implements DocumentFilePickerService {
  const DeviceDocumentFilePickerService();

  @override
  Future<DocumentPickResult> seleccionarArchivoDocumento() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return const DocumentPickCancelled();
    }

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: FormatoArchivoDocumento.extensionesPermitidas,
        allowMultiple: false,
        withData: false,
      );

      if (result == null || result.files.isEmpty) {
        return const DocumentPickCancelled();
      }

      final picked = result.files.first;
      final ext = (picked.extension ?? FormatoArchivoDocumento.extensionFromPath(picked.name))
          .trim()
          .toLowerCase();

      if (!FormatoArchivoDocumento.esExtensionPermitida(ext)) {
        return DocumentPickUnsupportedFormat(ext.isEmpty ? null : ext);
      }

      var resolvedPath = picked.path;
      if ((resolvedPath == null || resolvedPath.isEmpty) &&
          picked.bytes != null) {
        final tempDir = await getTemporaryDirectory();
        final safeName =
            'import_${DateTime.now().millisecondsSinceEpoch}.$ext';
        final tempFile = File(p.join(tempDir.path, safeName));
        await tempFile.writeAsBytes(picked.bytes!, flush: true);
        resolvedPath = tempFile.path;
      }

      if (resolvedPath == null || resolvedPath.isEmpty) {
        return const DocumentPickFailure(
          'No se pudo acceder al archivo seleccionado',
        );
      }

      final file = File(resolvedPath);
      final sizeBytes =
          picked.size > 0 ? picked.size : (file.existsSync() ? file.lengthSync() : null);

      return DocumentPickSuccess(
        PickedDocumentFile(
          name: picked.name,
          path: resolvedPath,
          extension: ext,
          sizeBytes: sizeBytes,
        ),
      );
    } catch (e) {
      debugPrint('Error al seleccionar archivo de documento: $e');
      return const DocumentPickFailure(
        'No se pudo abrir el selector de archivos. Inténtalo de nuevo',
      );
    }
  }
}

/// Implementación determinista para pruebas unitarias y de widgets.
class FakeDocumentFilePickerService implements DocumentFilePickerService {
  FakeDocumentFilePickerService({
    this.nextResult = const DocumentPickCancelled(),
  });

  DocumentPickResult nextResult;
  int calls = 0;

  @override
  Future<DocumentPickResult> seleccionarArchivoDocumento() async {
    calls++;
    return nextResult;
  }
}

/// Provider del servicio de carga de archivos para P05.
final documentFilePickerServiceProvider = Provider<DocumentFilePickerService>(
  (ref) => const DeviceDocumentFilePickerService(),
);
