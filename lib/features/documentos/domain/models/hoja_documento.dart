import 'package:flutter/foundation.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/crop_quad.dart';

/// Hoja o página escaneada que forma parte de un documento digital (F01, F05).
@immutable
class HojaDocumento {
  const HojaDocumento({
    required this.id,
    required this.ruta,
    this.rotacionGrados = 0,
    this.cropQuad,
  });

  final String id;
  final String ruta;
  final int rotacionGrados;
  final CropQuad? cropQuad;

  HojaDocumento copyWith({
    String? id,
    String? ruta,
    int? rotacionGrados,
    CropQuad? cropQuad,
    bool clearCropQuad = false,
  }) {
    return HojaDocumento(
      id: id ?? this.id,
      ruta: ruta ?? this.ruta,
      rotacionGrados: rotacionGrados ?? this.rotacionGrados,
      cropQuad: clearCropQuad ? null : (cropQuad ?? this.cropQuad),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'ruta': ruta,
      'rotacionGrados': rotacionGrados,
      if (cropQuad != null) 'cropQuad': cropQuad!.toMap(),
    };
  }

  factory HojaDocumento.fromMap(Map<String, dynamic> map) {
    return HojaDocumento(
      id: map['id'] as String,
      ruta: map['ruta'] as String,
      rotacionGrados: (map['rotacionGrados'] as num?)?.toInt() ?? 0,
      cropQuad: map['cropQuad'] is Map<String, dynamic>
          ? CropQuad.fromMap(map['cropQuad'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HojaDocumento &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          ruta == other.ruta &&
          rotacionGrados == other.rotacionGrados &&
          cropQuad == other.cropQuad;

  @override
  int get hashCode => Object.hash(id, ruta, rotacionGrados, cropQuad);
}
