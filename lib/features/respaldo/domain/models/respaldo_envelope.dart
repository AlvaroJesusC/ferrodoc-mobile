import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Sobre versionado canónico de respaldo cifrado (F19 / data-export-and-restore).
///
/// Versión 2 utiliza derivación de clave PBKDF2-HMAC-SHA256 + cifrado autenticado
/// AES-256-GCM sobre un paquete ZIP con datos SQLite e imágenes físicas.
@immutable
class RespaldoEnvelope {
  const RespaldoEnvelope({
    this.formatVersion = currentFormatVersion,
    this.schemaVersion = currentSchemaVersion,
    this.appVersion = '1.0.3',
    required this.exportedAtUtc,
    required this.payloadSha256,
    required this.payloadCifrado,
    this.kdf = 'PBKDF2-HMAC-SHA256',
    this.iterations = 60000,
    this.saltBase64 = '',
    this.nonceBase64 = '',
    this.macBase64 = '',
    this.incluyeArchivos = true,
  });

  static const int currentFormatVersion = 2;
  static const int currentSchemaVersion = 2;

  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final DateTime exportedAtUtc;
  final String payloadSha256;
  final String payloadCifrado;
  final String kdf;
  final int iterations;
  final String saltBase64;
  final String nonceBase64;
  final String macBase64;
  final bool incluyeArchivos;

  Map<String, dynamic> toMap() {
    return {
      'formatVersion': formatVersion,
      'schemaVersion': schemaVersion,
      'appVersion': appVersion,
      'exportedAtUtc': exportedAtUtc.toIso8601String(),
      'kdf': kdf,
      'iterations': iterations,
      'saltBase64': saltBase64,
      'nonceBase64': nonceBase64,
      'macBase64': macBase64,
      'incluyeArchivos': incluyeArchivos,
      'payloadSha256': payloadSha256,
      'payloadCifrado': payloadCifrado,
    };
  }

  String toJson() => jsonEncode(toMap());

  factory RespaldoEnvelope.fromMap(Map<String, dynamic> map) {
    return RespaldoEnvelope(
      formatVersion: (map['formatVersion'] as num?)?.toInt() ?? 1,
      schemaVersion: (map['schemaVersion'] as num?)?.toInt() ?? 1,
      appVersion: map['appVersion'] as String? ?? '1.0.0',
      exportedAtUtc: DateTime.parse(map['exportedAtUtc'] as String),
      payloadSha256: map['payloadSha256'] as String,
      payloadCifrado: map['payloadCifrado'] as String,
      kdf: map['kdf'] as String? ?? 'LEGACY_XOR',
      iterations: (map['iterations'] as num?)?.toInt() ?? 60000,
      saltBase64: map['saltBase64'] as String? ?? '',
      nonceBase64: map['nonceBase64'] as String? ?? '',
      macBase64: map['macBase64'] as String? ?? '',
      incluyeArchivos: map['incluyeArchivos'] as bool? ?? false,
    );
  }

  factory RespaldoEnvelope.fromJson(String jsonStr) {
    return RespaldoEnvelope.fromMap(
      jsonDecode(jsonStr) as Map<String, dynamic>,
    );
  }
}
