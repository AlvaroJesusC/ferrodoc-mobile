import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ferrodoc_app/features/documentos/domain/models/crop_quad.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';

/// Visor de recorte interactivo de 4 esquinas arrastrables para el documento escaneado (P05).
class ScannerOverlayCropper extends StatefulWidget {
  const ScannerOverlayCropper({
    required this.rotacionGrados,
    this.imagenRuta,
    this.cropQuad = CropQuad.defaultInset,
    this.onCropChanged,
    super.key,
  });

  final int rotacionGrados;
  final String? imagenRuta;
  final CropQuad cropQuad;
  final ValueChanged<CropQuad>? onCropChanged;

  @override
  State<ScannerOverlayCropper> createState() => _ScannerOverlayCropperState();
}

class _ScannerOverlayCropperState extends State<ScannerOverlayCropper> {
  Size? _rawImageSize;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  @override
  void initState() {
    super.initState();
    _resolveImageDimensions();
  }

  @override
  void didUpdateWidget(covariant ScannerOverlayCropper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagenRuta != widget.imagenRuta) {
      _resolveImageDimensions();
    }
  }

  @override
  void dispose() {
    _clearStreamListener();
    super.dispose();
  }

  void _clearStreamListener() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _resolveImageDimensions() {
    _clearStreamListener();
    _rawImageSize = null;

    final ruta = widget.imagenRuta;
    if (ruta == null) return;
    final file = File(ruta);
    if (!file.existsSync()) return;

    final provider = FileImage(file);
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        final size = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        if (mounted && _rawImageSize != size) {
          setState(() {
            _rawImageSize = size;
          });
        }
      },
      onError: (_, _) {},
    );
    _imageStream = stream;
    _imageStreamListener = listener;
    stream.addListener(listener);
  }

  /// Calcula el rectángulo exacto donde `Image.file(..., fit: BoxFit.contain)` se renderiza.
  Rect _computeDisplayedImageRect(Size boxSize) {
    final raw = _rawImageSize;
    if (raw == null || raw.width <= 0 || raw.height <= 0) {
      return Offset.zero & boxSize;
    }

    final rotated = (widget.rotacionGrados % 180) != 0;
    final imgW = rotated ? raw.height : raw.width;
    final imgH = rotated ? raw.width : raw.height;

    final scale = math.min(boxSize.width / imgW, boxSize.height / imgH);
    final displayW = imgW * scale;
    final displayH = imgH * scale;
    final left = (boxSize.width - displayW) * 0.5;
    final top = (boxSize.height - displayH) * 0.5;

    return Rect.fromLTWH(left, top, displayW, displayH);
  }

  void _onCornerDrag(CropCorner corner, Offset delta, Rect imageRect) {
    if (widget.onCropChanged == null ||
        imageRect.width <= 0 ||
        imageRect.height <= 0) {
      return;
    }

    final current = switch (corner) {
      CropCorner.topLeft => widget.cropQuad.topLeft,
      CropCorner.topRight => widget.cropQuad.topRight,
      CropCorner.bottomRight => widget.cropQuad.bottomRight,
      CropCorner.bottomLeft => widget.cropQuad.bottomLeft,
    };

    final nextPoint = CropPoint(
      current.x + (delta.dx / imageRect.width),
      current.y + (delta.dy / imageRect.height),
    ).clamped();

    final candidate = widget.cropQuad.withCorner(corner, nextPoint);
    if (candidate.isValidConvex) {
      widget.onCropChanged!(candidate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);

    final tieneImagenReal =
        widget.imagenRuta != null && File(widget.imagenRuta!).existsSync();

    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
        margin: EdgeInsetsDirectional.all(shapes.spaceBase),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: shapes.cardBorderRadius,
          border: Border.all(
            color: colors.primary,
            width: 2.0,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.15),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsetsDirectional.all(shapes.spaceSmall),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final boxSize = Size(constraints.maxWidth, constraints.maxHeight);
              final imageRect = _computeDisplayedImageRect(boxSize);

              Offset toCanvas(CropPoint p) => Offset(
                    imageRect.left + p.x * imageRect.width,
                    imageRect.top + p.y * imageRect.height,
                  );

              final tl = toCanvas(widget.cropQuad.topLeft);
              final tr = toCanvas(widget.cropQuad.topRight);
              final br = toCanvas(widget.cropQuad.bottomRight);
              final bl = toCanvas(widget.cropQuad.bottomLeft);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // Imagen real o vista placeholder en tests
                  if (tieneImagenReal)
                    Center(
                      child: RotatedBox(
                        quarterTurns: widget.rotacionGrados ~/ 90,
                        child: Image.file(
                          File(widget.imagenRuta!),
                          fit: BoxFit.contain,
                        ),
                      ),
                    )
                  else
                    RotatedBox(
                      quarterTurns: widget.rotacionGrados ~/ 90,
                      child: Center(
                        child: Padding(
                          padding: EdgeInsetsDirectional.all(shapes.spaceLarge),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.document_scanner,
                                size: 64,
                                color: colors.primary.withValues(alpha: 0.7),
                              ),
                              SizedBox(height: shapes.spaceBase),
                              Container(
                                width: 140,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: colors.hairline,
                                  borderRadius: shapes.pillBorderRadius,
                                ),
                              ),
                              SizedBox(height: shapes.spaceSmall),
                              Container(
                                width: 90,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: colors.hairline,
                                  borderRadius: shapes.pillBorderRadius,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Polígono de recorte + máscara exterior semitransparente
                  RepaintBoundary(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _CropQuadPainter(
                          topLeft: tl,
                          topRight: tr,
                          bottomRight: br,
                          bottomLeft: bl,
                          strokeColor: colors.primary,
                          scrimColor: Colors.black.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ),

                  // 4 manejadores arrastrables con área táctil >= 44px
                  _DraggableCornerHandle(
                    key: const ValueKey('crop_handle_tl'),
                    center: tl,
                    color: colors.primary,
                    semanticLabel: 'Esquina superior izquierda de recorte',
                    onDragDelta: (d) =>
                        _onCornerDrag(CropCorner.topLeft, d, imageRect),
                  ),
                  _DraggableCornerHandle(
                    key: const ValueKey('crop_handle_tr'),
                    center: tr,
                    color: colors.primary,
                    semanticLabel: 'Esquina superior derecha de recorte',
                    onDragDelta: (d) =>
                        _onCornerDrag(CropCorner.topRight, d, imageRect),
                  ),
                  _DraggableCornerHandle(
                    key: const ValueKey('crop_handle_br'),
                    center: br,
                    color: colors.primary,
                    semanticLabel: 'Esquina inferior derecha de recorte',
                    onDragDelta: (d) =>
                        _onCornerDrag(CropCorner.bottomRight, d, imageRect),
                  ),
                  _DraggableCornerHandle(
                    key: const ValueKey('crop_handle_bl'),
                    center: bl,
                    color: colors.primary,
                    semanticLabel: 'Esquina inferior izquierda de recorte',
                    onDragDelta: (d) =>
                        _onCornerDrag(CropCorner.bottomLeft, d, imageRect),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CropQuadPainter extends CustomPainter {
  const _CropQuadPainter({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
    required this.strokeColor,
    required this.scrimColor,
  });

  final Offset topLeft;
  final Offset topRight;
  final Offset bottomRight;
  final Offset bottomLeft;
  final Color strokeColor;
  final Color scrimColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()..addRect(Offset.zero & size);
    final quadPath = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..lineTo(bottomLeft.dx, bottomLeft.dy)
      ..close();

    // Oscurecer la zona descartada fuera del documento
    final outsidePath = Path.combine(
      PathOperation.difference,
      fullPath,
      quadPath,
    );
    canvas.drawPath(outsidePath, Paint()..color = scrimColor);

    // Guías sutiles de tercios dentro del polígono
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    for (final t in const [1 / 3, 2 / 3]) {
      final top = Offset.lerp(topLeft, topRight, t)!;
      final bottom = Offset.lerp(bottomLeft, bottomRight, t)!;
      canvas.drawLine(top, bottom, gridPaint);

      final left = Offset.lerp(topLeft, bottomLeft, t)!;
      final right = Offset.lerp(topRight, bottomRight, t)!;
      canvas.drawLine(left, right, gridPaint);
    }

    // Contorno principal del recorte
    final borderPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(quadPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CropQuadPainter oldDelegate) {
    return topLeft != oldDelegate.topLeft ||
        topRight != oldDelegate.topRight ||
        bottomRight != oldDelegate.bottomRight ||
        bottomLeft != oldDelegate.bottomLeft ||
        strokeColor != oldDelegate.strokeColor ||
        scrimColor != oldDelegate.scrimColor;
  }
}

class _DraggableCornerHandle extends StatelessWidget {
  const _DraggableCornerHandle({
    required this.center,
    required this.color,
    required this.semanticLabel,
    required this.onDragDelta,
    super.key,
  });

  static const double _hitSize = 44.0;
  static const double _visualSize = 24.0;

  final Offset center;
  final Color color;
  final String semanticLabel;
  final ValueChanged<Offset> onDragDelta;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: center.dx - _hitSize * 0.5,
      top: center.dy - _hitSize * 0.5,
      width: _hitSize,
      height: _hitSize,
      child: Semantics(
        label: semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => HapticFeedback.selectionClick(),
          onPanUpdate: (details) => onDragDelta(details.delta),
          child: Center(
            child: Container(
              width: _visualSize,
              height: _visualSize,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
