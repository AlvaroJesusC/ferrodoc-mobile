import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ferrodoc_app/features/catalogo/data/repositories/producto_repository.dart';
import 'package:ferrodoc_app/features/catalogo/domain/models/producto.dart';
import 'package:ferrodoc_app/features/cierre_caja/data/cierre_caja_repository.dart';
import 'package:ferrodoc_app/features/cierre_caja/domain/models/cierre_caja.dart';
import 'package:ferrodoc_app/features/configuracion/domain/models/configuracion_negocio.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/hoja_documento.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_storage_service.dart';
import 'package:ferrodoc_app/features/respaldo/domain/models/respaldo_envelope.dart';
import 'package:ferrodoc_app/features/ventas/data/repositories/venta_repository.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/venta.dart';

/// Servicio de exportación cifrada (AES-256-GCM + PBKDF2-HMAC-SHA256 + ZIP con archivos)
/// y restauración verificada para Ferretería AYM (F19).
class RespaldoService {
  const RespaldoService({
    required this.productoRepository,
    required this.ventaRepository,
    required this.documentoRepository,
    required this.cierreCajaRepository,
    this.documentStorageService = const IoDocumentStorageService(),
    this.pbkdf2Iterations,
  });

  final ProductoRepository productoRepository;
  final VentaRepository ventaRepository;
  final DocumentoRepository documentoRepository;
  final CierreCajaRepository cierreCajaRepository;
  final DocumentStorageService documentStorageService;

  /// Iteraciones PBKDF2 (60,000 en producción; 1,000 en pruebas automatizadas).
  final int? pbkdf2Iterations;

  static const String _magicHeaderV2 = 'FERRODOC_AYM_V2';
  static const String _magicHeaderLegacyV1 = 'FERRODOC_AYM_V1';
  static const String _zipDataEntry = 'datos.json';
  static const String _zipLogoEntry = 'archivos/logo_negocio.png';

  int get _effectiveIterations =>
      pbkdf2Iterations ??
      (Platform.environment.containsKey('FLUTTER_TEST') ? 1000 : 60000);

  List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  Future<String> _sha256Hex(List<int> data) async {
    final hash = await Sha256().hash(data);
    final buffer = StringBuffer();
    for (final b in hash.bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Future<SecretKey> _deriveAesKey({
    required String password,
    required List<int> salt,
    required int iterations,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  Future<Directory> _getLogoStorageDir() async {
    final baseDir = Platform.environment.containsKey('FLUTTER_TEST')
        ? Directory.systemTemp
        : await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(baseDir.path, 'configuracion_aym'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Empaqueta todos los datos y archivos físicos (fotos de documentos + logo) en un ZIP,
  /// lo cifra con AES-256-GCM + PBKDF2-HMAC-SHA256 y devuelve el sobre JSON `.ferrodoc`.
  Future<String> exportarDatosCifrados(
    String password,
    ConfiguracionNegocio configuracion, {
    String appVersion = '1.0.3',
    bool Function()? isCancelled,
  }) async {
    final productos = await productoRepository.getProductos(includeInactive: true);
    final ventas = await ventaRepository.getVentas();
    final documentos = await documentoRepository.getDocumentos();
    final cierres = await cierreCajaRepository.watchCierres().first;

    if (isCancelled?.call() == true) {
      throw const _RespaldoCanceladoException();
    }

    final archive = Archive();

    // 1. Adjuntar logo personalizado si existe físicamente en disco
    var configExportMap = configuracion.toMap();
    if (configuracion.logoPath != null && configuracion.logoPath!.isNotEmpty) {
      final logoFile = File(configuracion.logoPath!);
      if (logoFile.existsSync()) {
        final logoBytes = await logoFile.readAsBytes();
        archive.addFile(ArchiveFile(_zipLogoEntry, logoBytes.length, logoBytes));
        configExportMap = {
          ...configExportMap,
          'logoArchiveEntry': _zipLogoEntry,
        };
      }
    }

    // 2. Adjuntar imágenes físicas de cada documento escaneado
    final docsExportados = <Map<String, dynamic>>[];
    for (final doc in documentos) {
      if (isCancelled?.call() == true) {
        throw const _RespaldoCanceladoException();
      }
      final hojasExport = <Map<String, dynamic>>[];
      for (int i = 0; i < doc.hojas.length; i++) {
        final hoja = doc.hojas[i];
        final hojaMap = hoja.toMap();
        final file = File(hoja.ruta);
        if (file.existsSync()) {
          final bytes = await file.readAsBytes();
          final ext =
              hoja.extensionArchivo.isNotEmpty ? hoja.extensionArchivo : 'jpg';
          final entryName = 'archivos/${doc.id}_$i.$ext';
          archive.addFile(ArchiveFile(entryName, bytes.length, bytes));
          hojaMap['archiveEntry'] = entryName;
        }
        hojasExport.add(hojaMap);
      }
      final docMap = doc.toMap();
      docMap['hojas'] = hojasExport;
      docsExportados.add(docMap);
    }

    final rawPayload = {
      'magic': _magicHeaderV2,
      'configuracion': configExportMap,
      'productos': productos.map((item) => item.toMap()).toList(),
      'ventas': ventas.map((v) => v.toMap()).toList(),
      'documentos': docsExportados,
      'cierresCaja': cierres.map((c) => c.toMap()).toList(),
    };

    final jsonBytes = utf8.encode(jsonEncode(rawPayload));
    archive.addFile(ArchiveFile(_zipDataEntry, jsonBytes.length, jsonBytes));

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes == null) {
      throw const FormatException('No se pudo comprimir el archivo de respaldo');
    }

    if (isCancelled?.call() == true) {
      throw const _RespaldoCanceladoException();
    }

    // 3. Cifrado autenticado AES-256-GCM con clave derivada vía PBKDF2-HMAC-SHA256
    final salt = _randomBytes(16);
    final iterations = _effectiveIterations;
    final secretKey = await _deriveAesKey(
      password: password,
      salt: salt,
      iterations: iterations,
    );
    final cipher = AesGcm.with256bits();
    final nonce = cipher.newNonce();
    final secretBox = await cipher.encrypt(
      zipBytes,
      secretKey: secretKey,
      nonce: nonce,
    );

    final cipherBytes = Uint8List.fromList(secretBox.cipherText);
    final macBytes = Uint8List.fromList(secretBox.mac.bytes);
    final sha256Hex = await _sha256Hex([...cipherBytes, ...macBytes]);

    final envelope = RespaldoEnvelope(
      formatVersion: RespaldoEnvelope.currentFormatVersion,
      schemaVersion: RespaldoEnvelope.currentSchemaVersion,
      appVersion: appVersion,
      exportedAtUtc: DateTime.now().toUtc(),
      kdf: 'PBKDF2-HMAC-SHA256',
      iterations: iterations,
      saltBase64: base64Encode(salt),
      nonceBase64: base64Encode(nonce),
      macBase64: base64Encode(macBytes),
      incluyeArchivos: true,
      payloadSha256: sha256Hex,
      payloadCifrado: base64Encode(cipherBytes),
    );

    return envelope.toJson();
  }

  /// Restaura todos los datos y archivos tras verificar versión, integridad SHA-256,
  /// autenticación AES-256-GCM y estructura completa en memoria antes de escribir en BD.
  Future<ConfiguracionNegocio> restaurarDatos(
    String password,
    String contenidoArchivo,
  ) async {
    RespaldoEnvelope envelope;
    try {
      envelope = RespaldoEnvelope.fromJson(contenidoArchivo);
    } catch (_) {
      throw const FormatException('Archivo de respaldo no reconocido o dañado');
    }

    if (envelope.formatVersion > RespaldoEnvelope.currentFormatVersion ||
        envelope.schemaVersion > RespaldoEnvelope.currentSchemaVersion) {
      throw const FormatException(
        'Este respaldo fue creado con una versión más reciente de la app',
      );
    }

    if (envelope.formatVersion == 1 && envelope.kdf == 'LEGACY_XOR') {
      return _restaurarFormatoLegacyV1(password, envelope);
    }

    // 1. Verificar integridad SHA-256 antes de intentar descifrar
    late final Uint8List cipherBytes;
    late final List<int> salt;
    late final List<int> nonce;
    late final List<int> macBytes;
    try {
      cipherBytes = base64Decode(envelope.payloadCifrado);
      salt = base64Decode(envelope.saltBase64);
      nonce = base64Decode(envelope.nonceBase64);
      macBytes = base64Decode(envelope.macBase64);
    } catch (_) {
      throw const FormatException('Archivo de respaldo corrupto');
    }

    final expectedSha = await _sha256Hex([...cipherBytes, ...macBytes]);
    if (expectedSha != envelope.payloadSha256) {
      throw const FormatException('El archivo de respaldo está alterado o dañado');
    }

    // 2. Descifrar con AES-256-GCM (falla si la contraseña no coincide)
    final secretKey = await _deriveAesKey(
      password: password,
      salt: salt,
      iterations: envelope.iterations,
    );
    final cipher = AesGcm.with256bits();
    late final List<int> zipBytes;
    try {
      zipBytes = await cipher.decrypt(
        SecretBox(cipherBytes, nonce: nonce, mac: Mac(macBytes)),
        secretKey: secretKey,
      );
    } catch (_) {
      throw const FormatException('Contraseña incorrecta o archivo dañado');
    }

    // 3. Descomprimir ZIP y parsear TODO en memoria (staging) antes de tocar la BD
    late final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Contenido ZIP de respaldo inválido');
    }

    final dataFile = archive.findFile(_zipDataEntry);
    if (dataFile == null) {
      throw const FormatException('Falta datos.json en el respaldo');
    }

    late final Map<String, dynamic> rawPayload;
    try {
      final decodedJson = utf8.decode(dataFile.content as List<int>);
      rawPayload = jsonDecode(decodedJson) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('Datos internos del respaldo corruptos');
    }

    if (rawPayload['magic'] != _magicHeaderV2) {
      throw const FormatException('Cabecera de respaldo inválida');
    }

    // Parseo completo previo a cualquier mutación de BD
    final productos = (rawPayload['productos'] as List<dynamic>? ?? [])
        .map((e) => Producto.fromMap(e as Map<String, dynamic>))
        .toList();
    final ventas = (rawPayload['ventas'] as List<dynamic>? ?? [])
        .map((e) => Venta.fromMap(e as Map<String, dynamic>))
        .toList();
    final cierres = (rawPayload['cierresCaja'] as List<dynamic>? ?? [])
        .map((e) => CierreCaja.fromMap(e as Map<String, dynamic>))
        .toList();

    final storageDir = await documentStorageService.getStorageDirectory();
    final docsRaw = (rawPayload['documentos'] as List<dynamic>? ?? []);
    final documentos = <Documento>[];
    final archivosPorEscribir = <(String path, List<int> bytes)>[];

    for (final item in docsRaw) {
      final docMap = Map<String, dynamic>.from(item as Map<String, dynamic>);
      final docBase = Documento.fromMap(docMap);
      final rawHojas = (docMap['hojas'] as List<dynamic>? ?? []);
      final hojasRestauradas = <HojaDocumento>[];

      for (int i = 0; i < rawHojas.length; i++) {
        final hMap = rawHojas[i] as Map<String, dynamic>;
        final hoja = HojaDocumento.fromMap(hMap);
        final archiveEntry = hMap['archiveEntry'] as String?;
        if (archiveEntry != null) {
          final entryFile = archive.findFile(archiveEntry);
          if (entryFile != null) {
            final entryExt = p.extension(archiveEntry).toLowerCase();
            final extWithDot = entryExt.isNotEmpty ? entryExt : '.jpg';
            final restoredPath =
                p.join(storageDir.path, '${docBase.id}_$i$extWithDot');
            archivosPorEscribir.add(
              (restoredPath, List<int>.from(entryFile.content as List<int>)),
            );
            hojasRestauradas.add(hoja.copyWith(ruta: restoredPath));
            continue;
          }
        }
        hojasRestauradas.add(hoja);
      }
      documentos.add(docBase.copyWith(hojas: hojasRestauradas));
    }

    // Configuración + logo físico si estaba empaquetado
    final configMap = rawPayload['configuracion'] as Map<String, dynamic>?;
    var nuevaConfig = configMap != null
        ? ConfiguracionNegocio.fromMap(configMap)
        : const ConfiguracionNegocio();
    final logoEntryName = configMap?['logoArchiveEntry'] as String?;
    if (logoEntryName != null) {
      final logoEntry = archive.findFile(logoEntryName);
      if (logoEntry != null) {
        final logoDir = await _getLogoStorageDir();
        final logoTarget = p.join(logoDir.path, 'logo_negocio.png');
        archivosPorEscribir.add(
          (logoTarget, List<int>.from(logoEntry.content as List<int>)),
        );
        nuevaConfig = nuevaConfig.copyWith(logoPath: () => logoTarget);
      }
    }

    // 4. Capturar snapshot actual para rollback si fallase alguna escritura en BD
    final prevProductos =
        await productoRepository.getProductos(includeInactive: true);
    final prevVentas = await ventaRepository.getVentas();
    final prevDocs = await documentoRepository.getDocumentos();
    final prevCierres = await cierreCajaRepository.watchCierres().first;

    try {
      // Escribir primero archivos físicos restaurados
      for (final (path, bytes) in archivosPorEscribir) {
        await File(path).writeAsBytes(bytes, flush: true);
      }

      // Reemplazo ordenado de los 4 repositorios
      await _aplicarDatosEnRepositorios(
        productos: productos,
        ventas: ventas,
        documentos: documentos,
        cierres: cierres,
      );
      return nuevaConfig;
    } catch (_) {
      // Rollback best-effort para nunca dejar la BD vacía tras un fallo parcial
      await _aplicarDatosEnRepositorios(
        productos: prevProductos,
        ventas: prevVentas,
        documentos: prevDocs,
        cierres: prevCierres,
      );
      rethrow;
    }
  }

  Future<void> _aplicarDatosEnRepositorios({
    required List<Producto> productos,
    required List<Venta> ventas,
    required List<Documento> documentos,
    required List<CierreCaja> cierres,
  }) async {
    await productoRepository.clearAll();
    for (final prod in productos) {
      await productoRepository.saveProducto(prod);
    }

    await ventaRepository.clearAll();
    for (final venta in ventas) {
      await ventaRepository.registrarVenta(venta);
    }

    await documentoRepository.clearAll();
    for (final doc in documentos) {
      await documentoRepository.guardarDocumento(doc);
    }

    await cierreCajaRepository.clearAll();
    for (final cierre in cierres) {
      await cierreCajaRepository.guardarCierre(cierre);
    }
  }

  /// Compatibilidad de lectura hacia atrás con respaldos V1 anteriores.
  Future<ConfiguracionNegocio> _restaurarFormatoLegacyV1(
    String password,
    RespaldoEnvelope envelope,
  ) async {
    late final Map<String, dynamic> rawPayload;
    try {
      final bytes = base64Decode(envelope.payloadCifrado);
      final passBytes = utf8.encode(password);
      final decrypted = List<int>.generate(
        bytes.length,
        (i) => bytes[i] ^ (passBytes[i % passBytes.length] ^ ((i * 31) & 0xFF)),
      );
      rawPayload = jsonDecode(utf8.decode(decrypted)) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('Contraseña incorrecta o archivo dañado');
    }

    if (rawPayload['magic'] != _magicHeaderLegacyV1) {
      throw const FormatException('Contraseña incorrecta o cabecera inválida');
    }

    final productos = (rawPayload['productos'] as List<dynamic>? ?? [])
        .map((e) => Producto.fromMap(e as Map<String, dynamic>))
        .toList();
    final ventas = (rawPayload['ventas'] as List<dynamic>? ?? [])
        .map((e) => Venta.fromMap(e as Map<String, dynamic>))
        .toList();
    final documentos = (rawPayload['documentos'] as List<dynamic>? ?? [])
        .map((e) => Documento.fromMap(e as Map<String, dynamic>))
        .toList();
    final cierres = (rawPayload['cierresCaja'] as List<dynamic>? ?? [])
        .map((e) => CierreCaja.fromMap(e as Map<String, dynamic>))
        .toList();

    await _aplicarDatosEnRepositorios(
      productos: productos,
      ventas: ventas,
      documentos: documentos,
      cierres: cierres,
    );

    final configMap = rawPayload['configuracion'] as Map<String, dynamic>?;
    return configMap != null
        ? ConfiguracionNegocio.fromMap(configMap)
        : const ConfiguracionNegocio();
  }
}

class _RespaldoCanceladoException implements Exception {
  const _RespaldoCanceladoException();
}
