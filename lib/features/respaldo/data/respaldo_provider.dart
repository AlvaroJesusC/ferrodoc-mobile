import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/core/time/clock_provider.dart';
import 'package:ferrodoc_app/data/repositories/drift_preferencias_repository.dart';
import 'package:ferrodoc_app/features/catalogo/data/repositories/producto_repository_provider.dart';
import 'package:ferrodoc_app/features/cierre_caja/data/cierre_caja_repository_provider.dart';
import 'package:ferrodoc_app/features/configuracion/data/configuracion_provider.dart';
import 'package:ferrodoc_app/features/documentos/data/repositories/documento_repository_provider.dart';
import 'package:ferrodoc_app/features/documentos/domain/services/document_storage_service.dart';
import 'package:ferrodoc_app/features/respaldo/data/respaldo_file_gateway.dart';
import 'package:ferrodoc_app/features/respaldo/data/respaldo_service.dart';
import 'package:ferrodoc_app/features/ventas/data/repositories/venta_repository_provider.dart';

/// Provider del servicio de respaldo cifrado.
final respaldoServiceProvider = Provider<RespaldoService>((ref) {
  return RespaldoService(
    productoRepository: ref.watch(productoRepositoryProvider),
    ventaRepository: ref.watch(ventaRepositoryProvider),
    documentoRepository: ref.watch(documentoRepositoryProvider),
    cierreCajaRepository: ref.watch(cierreCajaRepositoryProvider),
    documentStorageService: ref.watch(documentStorageServiceProvider),
  );
});

/// Estado de la pantalla y operaciones de respaldo (P22 / F19).
@immutable
class RespaldoUiState {
  const RespaldoUiState({
    this.ultimoRespaldo,
    this.estaProcesando = false,
    this.progreso = 0.0,
    this.ultimoArchivoGenerado,
    this.ultimoArchivoPath,
    this.mensajeError,
    this.respaldoListo = false,
  });

  final DateTime? ultimoRespaldo;
  final bool estaProcesando;
  final double progreso;
  final String? ultimoArchivoGenerado;
  final String? ultimoArchivoPath;
  final String? mensajeError;
  final bool respaldoListo;

  String get ultimoRespaldoTexto {
    if (ultimoRespaldo == null) {
      return 'Aún no has creado un respaldo';
    }
    final d = ultimoRespaldo!.day.toString().padLeft(2, '0');
    final m = ultimoRespaldo!.month.toString().padLeft(2, '0');
    final y = ultimoRespaldo!.year;
    final h = ultimoRespaldo!.hour.toString().padLeft(2, '0');
    final min = ultimoRespaldo!.minute.toString().padLeft(2, '0');
    return '$d/$m/$y · $h:$min';
  }

  RespaldoUiState copyWith({
    DateTime? Function()? ultimoRespaldo,
    bool? estaProcesando,
    double? progreso,
    String? Function()? ultimoArchivoGenerado,
    String? Function()? ultimoArchivoPath,
    String? Function()? mensajeError,
    bool? respaldoListo,
  }) {
    return RespaldoUiState(
      ultimoRespaldo:
          ultimoRespaldo != null ? ultimoRespaldo() : this.ultimoRespaldo,
      estaProcesando: estaProcesando ?? this.estaProcesando,
      progreso: progreso ?? this.progreso,
      ultimoArchivoGenerado: ultimoArchivoGenerado != null
          ? ultimoArchivoGenerado()
          : this.ultimoArchivoGenerado,
      ultimoArchivoPath: ultimoArchivoPath != null
          ? ultimoArchivoPath()
          : this.ultimoArchivoPath,
      mensajeError:
          mensajeError != null ? mensajeError() : this.mensajeError,
      respaldoListo: respaldoListo ?? this.respaldoListo,
    );
  }
}

/// Notifier que gestiona la creación, exportación física y restauración de respaldos (P22).
class RespaldoNotifier extends Notifier<RespaldoUiState> {
  bool _cancelado = false;
  int _revision = 0;
  bool _cargado = false;
  String? _archivoEnProgreso;
  Future<void>? _loadFuture;
  Future<void> _pendingSave = Future<void>.value();

  @override
  RespaldoUiState build() {
    _cancelado = false;
    _revision = 0;
    _cargado = false;
    _archivoEnProgreso = null;
    _loadFuture = null;
    _pendingSave = Future<void>.value();
    Future<void>.microtask(() {
      if (ref.mounted) {
        unawaited(cargar().catchError((_) {}));
      }
    });
    return const RespaldoUiState();
  }

  /// Carga la fecha del último respaldo exitoso persistida en SQLite.
  Future<void> cargar() {
    if (_cargado || _revision > 0 || !ref.mounted) {
      return Future<void>.value();
    }
    return _loadFuture ??= _ejecutarCarga();
  }

  Future<void> _ejecutarCarga() async {
    final revInicial = _revision;
    try {
      final repo = ref.read(driftPreferenciasRepositoryProvider);
      final prefs = await repo.getPreferencias();
      if (!ref.mounted || _revision != revInicial || _cargado) return;
      _cargado = true;
      state = state.copyWith(ultimoRespaldo: () => prefs.ultimoRespaldo);
    } catch (_) {
      _loadFuture = null;
      rethrow;
    }
  }

  void cancelarProceso() {
    _cancelado = true;
    final partialPath = _archivoEnProgreso;
    _archivoEnProgreso = null;
    if (partialPath != null) {
      unawaited(
        ref
            .read(respaldoFileGatewayProvider)
            .eliminarArchivoTemporal(partialPath),
      );
    }
    state = state.copyWith(
      estaProcesando: false,
      progreso: 0.0,
      mensajeError: () => 'Respaldo cancelado',
      respaldoListo: false,
    );
  }

  bool _esErrorEspacioInsuficiente(Object e) {
    if (e is FileSystemException) {
      final msg = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
      final code = e.osError?.errorCode;
      return code == 28 ||
          code == 112 ||
          msg.contains('no space') ||
          msg.contains('enospc') ||
          msg.contains('espacio');
    }
    return false;
  }

  Future<bool> crearRespaldo(String password) async {
    _cancelado = false;
    _archivoEnProgreso = null;
    state = state.copyWith(
      estaProcesando: true,
      progreso: 0.15,
      mensajeError: () => null,
      respaldoListo: false,
    );

    final service = ref.read(respaldoServiceProvider);
    final fileGateway = ref.read(respaldoFileGatewayProvider);
    final config = ref.read(configuracionProvider);

    try {
      if (_cancelado) return false;
      state = state.copyWith(progreso: 0.45);

      final jsonRespaldo = await service.exportarDatosCifrados(
        password,
        config,
        isCancelled: () => _cancelado,
      );
      if (_cancelado) return false;

      state = state.copyWith(progreso: 0.8);

      final now = ref.read(appClockProvider)();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final fileName = 'respaldo_ferreteria_aym_$stamp.ferrodoc';

      final savedPath = await fileGateway.escribirArchivoRespaldo(
        fileName: fileName,
        contenido: jsonRespaldo,
      );
      _archivoEnProgreso = savedPath;

      if (_cancelado) {
        await fileGateway.eliminarArchivoTemporal(savedPath);
        _archivoEnProgreso = null;
        return false;
      }

      _archivoEnProgreso = null;
      _revision++;
      state = state.copyWith(
        estaProcesando: false,
        progreso: 1.0,
        ultimoRespaldo: () => now,
        ultimoArchivoGenerado: () => jsonRespaldo,
        ultimoArchivoPath: () => savedPath,
        respaldoListo: true,
      );
      _persistirUltimoRespaldo(now);
      return true;
    } catch (e) {
      if (_cancelado) return false;
      final mensaje = _esErrorEspacioInsuficiente(e)
          ? 'No hay espacio suficiente para crear el respaldo'
          : 'No se pudo crear el respaldo';
      state = state.copyWith(
        estaProcesando: false,
        progreso: 0.0,
        mensajeError: () => mensaje,
        respaldoListo: false,
      );
      return false;
    }
  }

  /// Comparte el archivo físico `.ferrodoc` mediante el menú nativo del sistema.
  Future<bool> compartirUltimoRespaldo() async {
    final path = state.ultimoArchivoPath;
    if (path == null || path.isEmpty) return false;
    return ref.read(respaldoFileGatewayProvider).compartirArchivoRespaldo(path);
  }

  void _persistirUltimoRespaldo(DateTime fecha) {
    final repo = ref.read(driftPreferenciasRepositoryProvider);
    _pendingSave = _pendingSave
        .then((_) async {
          if (!ref.mounted) return;
          await repo.saveUltimoRespaldo(fecha);
        })
        .catchError((Object e) {
          if (ref.mounted) {
            debugPrint('Error guardando fecha de último respaldo: $e');
          }
        });
  }

  /// Espera a que finalice cualquier escritura pendiente en SQLite.
  Future<void> esperarGuardado() => _pendingSave;

  Future<bool> restaurarRespaldo(String password, String contenido) async {
    _cancelado = false;
    state = state.copyWith(
      estaProcesando: true,
      progreso: 0.25,
      mensajeError: () => null,
    );

    final service = ref.read(respaldoServiceProvider);

    try {
      if (_cancelado) return false;
      state = state.copyWith(progreso: 0.65);

      final nuevaConfig = await service.restaurarDatos(password, contenido);
      if (_cancelado) return false;

      ref
          .read(configuracionProvider.notifier)
          .actualizarConfiguracion(nuevaConfig);

      state = state.copyWith(
        estaProcesando: false,
        progreso: 1.0,
      );
      return true;
    } catch (_) {
      state = state.copyWith(
        estaProcesando: false,
        progreso: 0.0,
        mensajeError: () =>
            'No se pudo abrir el respaldo. Revisa la contraseña o el archivo',
      );
      return false;
    }
  }
}

final respaldoProvider =
    NotifierProvider<RespaldoNotifier, RespaldoUiState>(
  RespaldoNotifier.new,
);
