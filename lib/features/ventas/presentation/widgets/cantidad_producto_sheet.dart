import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Hoja inferior modal para ingresar manualmente cantidades al por mayor
/// o seleccionar cantidades recomendadas de ferretería (P11).
class CantidadProductoSheet extends StatefulWidget {
  const CantidadProductoSheet({
    required this.nombreProducto,
    required this.precioUnitario,
    required this.cantidadInicial,
    required this.estaEnCarrito,
    super.key,
  });

  /// Cantidades frecuentes de mostrador y venta al por mayor en ferretería
  /// (docena, cuarto de ciento, medio ciento, ciento y lotes grandes).
  static const List<int> cantidadesRecomendadas = [
    10,
    12,
    25,
    50,
    100,
    200,
    500,
  ];

  final String nombreProducto;
  final double precioUnitario;
  final int cantidadInicial;
  final bool estaEnCarrito;

  /// Abre la hoja modal y retorna la nueva cantidad elegida (`>= 1`), o `null` si se cancela.
  static Future<int?> show(
    BuildContext context, {
    required String nombreProducto,
    required double precioUnitario,
    int cantidadInicial = 1,
    bool estaEnCarrito = false,
  }) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CantidadProductoSheet(
        nombreProducto: nombreProducto,
        precioUnitario: precioUnitario,
        cantidadInicial: cantidadInicial > 0 ? cantidadInicial : 1,
        estaEnCarrito: estaEnCarrito,
      ),
    );
  }

  @override
  State<CantidadProductoSheet> createState() => _CantidadProductoSheetState();
}

class _CantidadProductoSheetState extends State<CantidadProductoSheet> {
  static const int _maxCantidad = 999999;

  late final TextEditingController _cantidadController;
  late final FocusNode _cantidadFocus;
  String? _errorMensaje;

  int? get _cantidadActual => int.tryParse(_cantidadController.text.trim());

  bool get _esValida {
    final val = _cantidadActual;
    return val != null && val >= 1 && val <= _maxCantidad;
  }

  @override
  void initState() {
    super.initState();
    _cantidadController = TextEditingController(
      text: '${widget.cantidadInicial}',
    );
    _cantidadFocus = FocusNode();
  }

  @override
  void dispose() {
    _cantidadController.dispose();
    _cantidadFocus.dispose();
    super.dispose();
  }

  void _fijarCantidad(int nuevaCantidad) {
    final clamped = nuevaCantidad.clamp(1, _maxCantidad);
    HapticFeedback.selectionClick();
    _cantidadController.value = TextEditingValue(
      text: '$clamped',
      selection: TextSelection.collapsed(offset: '$clamped'.length),
    );
    setState(() {
      _errorMensaje = null;
    });
  }

  void _incrementar(int delta) {
    final actual = _cantidadActual ?? 0;
    final siguiente = (actual + delta).clamp(1, _maxCantidad);
    _fijarCantidad(siguiente);
  }

  void _confirmar() {
    final val = _cantidadActual;
    if (val == null || val <= 0) {
      setState(() {
        _errorMensaje = 'Ingresa una cantidad mayor que cero';
      });
      return;
    }
    if (val > _maxCantidad) {
      setState(() {
        _errorMensaje = 'La cantidad máxima es $_maxCantidad unidades';
      });
      return;
    }

    HapticFeedback.lightImpact();
    Navigator.of(context).pop(val);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final cantidadValida = _esValida ? _cantidadActual! : 0;
    final subtotal = cantidadValida * widget.precioUnitario;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(shapes.radiusLarge),
        ),
      ),
      padding: EdgeInsetsDirectional.only(
        top: shapes.spaceMedium,
        start: shapes.spaceBase,
        end: shapes.spaceBase,
        bottom: MediaQuery.viewInsetsOf(context).bottom + shapes.spaceLarge,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Asa visual
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairline,
                    borderRadius: shapes.pillBorderRadius,
                  ),
                ),
              ),
              SizedBox(height: shapes.spaceMedium),

              // Encabezado del producto
              Text(
                widget.estaEnCarrito
                    ? 'Cantidad en carrito'
                    : 'Cantidad al por mayor',
                style: typography.labelUppercase.copyWith(
                  color: colors.primary,
                ),
              ),
              SizedBox(height: shapes.spaceXSmall),
              Text(
                widget.nombreProducto,
                style: typography.titleSection.copyWith(
                  color: colors.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              SizedBox(height: shapes.spaceXSmall),
              Text(
                'Precio unitario: S/ ${widget.precioUnitario.toStringAsFixed(2)}',
                style: typography.bodyRegular.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              SizedBox(height: shapes.spaceLarge),

              // Control manual numérico con botones - y +
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _CantidadStepButton(
                    icon: Icons.remove,
                    tooltip: 'Restar 1',
                    onPressed: cantidadValida > 1 ? () => _incrementar(-1) : null,
                  ),
                  SizedBox(width: shapes.spaceSmall),
                  Expanded(
                    child: TextField(
                      controller: _cantidadController,
                      focusNode: _cantidadFocus,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      style: typography.titleHeader.copyWith(
                        color: colors.onSurface,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Cantidad manual',
                        hintText: 'Ej. 50',
                        errorText: _errorMensaje,
                        filled: true,
                        fillColor: colors.scaffoldBackground,
                        contentPadding: EdgeInsetsDirectional.symmetric(
                          horizontal: shapes.spaceBase,
                          vertical: shapes.spaceMedium,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: shapes.mediumBorderRadius,
                          borderSide: BorderSide(
                            color: colors.hairline,
                            width: colors.hairlineWidth,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: shapes.mediumBorderRadius,
                          borderSide: BorderSide(
                            color: colors.hairline,
                            width: colors.hairlineWidth,
                          ),
                        ),
                      ),
                      onTap: () {
                        _cantidadController.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _cantidadController.text.length,
                        );
                      },
                      onChanged: (_) {
                        setState(() {
                          _errorMensaje = null;
                        });
                      },
                      onSubmitted: (_) => _confirmar(),
                    ),
                  ),
                  SizedBox(width: shapes.spaceSmall),
                  _CantidadStepButton(
                    icon: Icons.add,
                    tooltip: 'Sumar 1',
                    isPrimary: true,
                    onPressed: () => _incrementar(1),
                  ),
                ],
              ),
              SizedBox(height: shapes.spaceLarge),

              // Atajos recomendados para venta al por mayor
              Text(
                'Cantidades recomendadas (al por mayor)',
                style: typography.bodyMedium.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: shapes.spaceSmall),
              Wrap(
                spacing: shapes.spaceSmall,
                runSpacing: shapes.spaceSmall,
                children: CantidadProductoSheet.cantidadesRecomendadas.map((
                  preset,
                ) {
                  final isSelected = _cantidadActual == preset;
                  final label = preset == 12 ? '12 (doc.)' : '$preset';
                  return ChoiceChip(
                    label: Text(label),
                    selected: isSelected,
                    selectedColor: colors.primaryContainer,
                    backgroundColor: colors.scaffoldBackground,
                    side: BorderSide(
                      color: isSelected ? colors.primary : colors.hairline,
                      width: isSelected ? 1.5 : colors.hairlineWidth,
                    ),
                    labelStyle: typography.buttonLabel.copyWith(
                      color: isSelected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => _fijarCantidad(preset),
                  );
                }).toList(),
              ),
              SizedBox(height: shapes.spaceLarge),

              // Resumen de subtotal en vivo
              Container(
                padding: EdgeInsetsDirectional.symmetric(
                  horizontal: shapes.spaceBase,
                  vertical: shapes.spaceMedium,
                ),
                decoration: BoxDecoration(
                  color: colors.scaffoldBackground,
                  borderRadius: shapes.mediumBorderRadius,
                  border: Border.all(
                    color: colors.hairline,
                    width: colors.hairlineWidth,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        cantidadValida > 0
                            ? '$cantidadValida u. × S/ ${widget.precioUnitario.toStringAsFixed(2)}'
                            : 'Subtotal estimado',
                        style: typography.bodyRegular.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(width: shapes.spaceSmall),
                    Text(
                      'S/ ${subtotal.toStringAsFixed(2)}',
                      style: typography.titleSection.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: shapes.spaceLarge),

              // Botón confirmar
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _esValida ? _confirmar : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    disabledBackgroundColor: colors.hairline,
                    disabledForegroundColor: colors.onSurfaceSubtle,
                    shape: shapes.mediumShape(),
                  ),
                  child: Text(
                    _esValida
                        ? (widget.estaEnCarrito
                            ? 'Actualizar a $cantidadValida u.'
                            : 'Agregar $cantidadValida u. al carrito')
                        : 'Confirmar cantidad',
                    style: typography.buttonLabel.copyWith(
                      color:
                          _esValida ? colors.onPrimary : colors.onSurfaceSubtle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CantidadStepButton extends StatelessWidget {
  const _CantidadStepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isPrimary = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);

    return SizedBox(
      width: 52,
      height: 52,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          foregroundColor: isPrimary ? colors.primary : colors.onSurface,
          backgroundColor: colors.scaffoldBackground,
          side: BorderSide(
            color: isPrimary ? colors.primary : colors.hairline,
            width: colors.hairlineWidth,
          ),
          shape: shapes.mediumShape(),
        ),
        child: Tooltip(
          message: tooltip,
          child: Icon(icon, size: 22),
        ),
      ),
    );
  }
}
