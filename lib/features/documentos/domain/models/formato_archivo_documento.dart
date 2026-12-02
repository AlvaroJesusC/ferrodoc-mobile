import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Formato físico soportado para hojas y archivos adjuntos de documentos (F01–F06).
enum FormatoArchivoDocumento {
  imagen('Imagen', Icons.image_outlined),
  pdf('PDF', Icons.picture_as_pdf_outlined),
  excel('Excel', Icons.table_chart_outlined),
  word('Word', Icons.description_outlined),
  otro('Archivo', Icons.insert_drive_file_outlined);

  const FormatoArchivoDocumento(this.etiqueta, this.icono);

  /// Etiqueta corta legible en la interfaz (ej. "PDF", "Excel", "Word").
  final String etiqueta;

  /// Ícono representativo del formato de archivo.
  final IconData icono;

  /// Extensiones permitidas al importar archivos desde el dispositivo (sin punto).
  static const List<String> extensionesPermitidas = [
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'csv',
    'jpg',
    'jpeg',
    'png',
    'webp',
  ];

  static const Set<String> _extensionesImagen = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'bmp',
    'gif',
    'heic',
  };

  static const Set<String> _extensionesExcel = {'xls', 'xlsx', 'csv'};
  static const Set<String> _extensionesWord = {'doc', 'docx'};

  /// Extrae la extensión normalizada en minúsculas sin punto (ej. `"pdf"`, `"xlsx"`).
  static String extensionFromPath(String ruta) {
    final raw = p.extension(ruta).toLowerCase();
    if (raw.startsWith('.')) return raw.substring(1);
    return raw;
  }

  /// Determina el formato según la extensión normalizada (con o sin punto).
  static FormatoArchivoDocumento fromExtension(String ext) {
    final clean = ext.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (clean == 'pdf') return FormatoArchivoDocumento.pdf;
    if (_extensionesExcel.contains(clean)) return FormatoArchivoDocumento.excel;
    if (_extensionesWord.contains(clean)) return FormatoArchivoDocumento.word;
    if (clean.isEmpty || _extensionesImagen.contains(clean)) {
      return FormatoArchivoDocumento.imagen;
    }
    return FormatoArchivoDocumento.otro;
  }

  /// Determina el formato a partir de una ruta o nombre de archivo.
  static FormatoArchivoDocumento fromPath(String ruta) {
    return fromExtension(extensionFromPath(ruta));
  }

  /// Verifica si la extensión pertenece a los formatos habilitados para carga manual.
  static bool esExtensionPermitida(String ext) {
    final clean = ext.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    return extensionesPermitidas.contains(clean);
  }

  /// Devuelve el MIME type estándar correspondiente a una extensión de archivo.
  static String mimeTypeForExtension(String ext) {
    final clean = ext.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    return switch (clean) {
      'pdf' => 'application/pdf',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'xls' => 'application/vnd.ms-excel',
      'csv' => 'text/csv',
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'doc' => 'application/msword',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => 'application/octet-stream',
    };
  }
}
