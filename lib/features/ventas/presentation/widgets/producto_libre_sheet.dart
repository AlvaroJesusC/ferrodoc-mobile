import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Hoja inferior modal para registrar un producto libre sin catálogo (P11).
class ProductoLibreSheet extends StatefulWidget {
  const ProductoLibreSheet({
    this.initialNombre,
    required this.onAgregar,
    super.key,
  });

  static const List<int> cantidadesRapidas = [1, 12, 25, 50, 100, 200];

  final String? initialNombre;
  final void Function(String nombre, double precio, int cantidad) onAgregar;

  static Future<void> show(
    BuildContext context, {
    String? initialNombre,
    required void Function(String nombre, double precio, int cantidad) onAgregar,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProductoLibreSheet(
        initialNombre: initialNombre,
        onAgregar: onAgregar,
      ),
    );
  }

  @override
  State<ProductoLibreSheet> createState() => _ProductoLibreSheetState();
}

class _ProductoLibreSheetState extends State<ProductoLibreSheet> {
  static const int _maxCantidad = 999999;

  late final TextEditingController _nombreController;
  late final TextEditingController _precioController;
  late final TextEditingController _cantidadController;
  late final FocusNode _precioFocus;
  late final FocusNode _cantidadFocus;

  String? _precioError;
  String? _cantidadError;

  @override
  void initState() {
    super.initState();
    _nombreController = TextEditingController(text: widget.initialNombre ?? '');
    _precioController = TextEditingController();
    _cantidadController = TextEditingController(text: '1');
    _precioFocus = FocusNode();
    _cantidadFocus = FocusNode();
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _precioController.dispose();
    _cantidadController.dispose();
    _precioFocus.dispose();
    _cantidadFocus.dispose();
    super.dispose();
  }

  double? _parsePrecio() {
    final precioStr = _precioController.text
        .trim()
        .replaceAll('S/', '')
        .replaceAll('s/', '')
        .replaceAll(r'$', '')
        .replaceAll(',', '.')
        .trim();
    return double.tryParse(precioStr);
  }

  int? _parseCantidad() => int.tryParse(_cantidadController.text.trim());

  void _fijarCantidad(int cantidad) {
    HapticFeedback.selectionClick();
    final clamped = cantidad.clamp(1, _maxCantidad);
    _cantidadController.value = TextEditingValue(
      text: '$clamped',
      selection: TextSelection.collapsed(offset: '$clamped'.length),
    );
    setState(() {
      _cantidadError = null;
    });
  }

  void _validarYAceptar() {
    final nombre = _nombreController.text.trim();
    final precio = _parsePrecio();
    final cantidad = _parseCantidad();

    if (nombre.isEmpty) return;

    var hasError = false;
    String? nextPrecioError;
    String? nextCantidadError;

    if (precio == null || precio <= 0) {
      nextPrecioError = 'El precio debe ser mayor que cero';
      hasError = true;
    }

    if (cantidad == null || cantidad <= 0 || cantidad > _maxCantidad) {
      nextCantidadError = 'Ingresa una cantidad mayor que cero';
      hasError = true;
    }

    if (hasError) {
      setState(() {
        _precioError = nextPrecioError;
        _cantidadError = nextCantidadError;
      });
      return;
    }

    widget.onAgregar(nombre, precio!, cantidad!);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final precioActual = _parsePrecio();
    final cantidadActual = _parseCantidad();
    final canSubmit = _nombreController.text.trim().isNotEmpty &&
        _precioController.text.trim().isNotEmpty &&
        _cantidadController.text.trim().isNotEmpty;
    final subtotal = (precioActual != null &&
            precioActual > 0 &&
            cantidadActual != null &&
            cantidadActual > 0)
        ? precioActual * cantidadActual
        : null;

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

              Text(
                '+ Producto libre',
                style: typography.titleSection.copyWith(color: colors.onSurface),
              ),
              SizedBox(height: shapes.spaceXSmall),
              Text(
                'Agrega un producto temporal al carrito sin registrarlo en el catálogo.',
                style: typography.bodyRegular.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),

              SizedBox(height: shapes.spaceLarge),

              // Campo Nombre
              Text(
                'Descripción o nombre *',
                style: typography.bodyMedium.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: shapes.spaceSmall),
              TextField(
                controller: _nombreController,
                autofocus: widget.initialNombre == null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                style: typography.bodyMedium.copyWith(color: colors.onSurface),
                decoration: InputDecoration(
                  hintText: 'Ej. Flete, Corte de tubo, Arena fina bolsa',
                  hintStyle: typography.bodyRegular.copyWith(
                    color: colors.onSurfaceSubtle,
                  ),
                  filled: true,
                  fillColor: colors.scaffoldBackground,
                  border: OutlineInputBorder(
                    borderRadius: shapes.mediumBorderRadius,
                    borderSide: BorderSide(
                      color: colors.hairline,
                      width: colors.hairlineWidth,
                    ),
                  ),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _precioFocus.requestFocus(),
              ),

              SizedBox(height: shapes.spaceMedium),

              // Campos Precio y Cantidad lado a lado
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Precio unitario (S/) *',
                          style: typography.bodyMedium.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: shapes.spaceSmall),
                        TextField(
                          controller: _precioController,
                          focusNode: _precioFocus,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.next,
                          style: typography.bodyMedium.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            prefixText: 'S/ ',
                            prefixStyle: typography.bodyMedium.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                            hintText: '0.00',
                            hintStyle: typography.bodyRegular.copyWith(
                              color: colors.onSurfaceSubtle,
                            ),
                            errorText: _precioError,
                            filled: true,
                            fillColor: colors.scaffoldBackground,
                            border: OutlineInputBorder(
                              borderRadius: shapes.mediumBorderRadius,
                              borderSide: BorderSide(
                                color: colors.hairline,
                                width: colors.hairlineWidth,
                              ),
                            ),
                          ),
                          onChanged: (_) {
                            setState(() => _precioError = null);
                          },
                          onSubmitted: (_) => _cantidadFocus.requestFocus(),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: shapes.spaceMedium),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cantidad *',
                          style: typography.bodyMedium.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: shapes.spaceSmall),
                        TextField(
                          controller: _cantidadController,
                          focusNode: _cantidadFocus,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          textAlign: TextAlign.center,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          style: typography.bodyMedium.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            hintText: '1',
                            hintStyle: typography.bodyRegular.copyWith(
                              color: colors.onSurfaceSubtle,
                            ),
                            errorText: _cantidadError,
                            filled: true,
                            fillColor: colors.scaffoldBackground,
                            border: OutlineInputBorder(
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
                            setState(() => _cantidadError = null);
                          },
                          onSubmitted: (_) => _validarYAceptar(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              SizedBox(height: shapes.spaceSmall),

              // Atajos de cantidad al por mayor
              Wrap(
                spacing: shapes.spaceSmall,
                runSpacing: shapes.spaceXSmall,
                children: ProductoLibreSheet.cantidadesRapidas.map((preset) {
                  final isSelected = cantidadActual == preset;
                  return ChoiceChip(
                    label: Text(preset == 12 ? '12 (doc.)' : '$preset'),
                    selected: isSelected,
                    selectedColor: colors.primaryContainer,
                    backgroundColor: colors.scaffoldBackground,
                    side: BorderSide(
                      color: isSelected ? colors.primary : colors.hairline,
                      width: isSelected ? 1.5 : colors.hairlineWidth,
                    ),
                    labelStyle: typography.labelSubtle.copyWith(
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

              // Botón Agregar
              FilledButton(
                onPressed: canSubmit ? _validarYAceptar : null,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  shape: shapes.mediumShape(),
                  padding: EdgeInsetsDirectional.symmetric(
                    vertical: shapes.spaceMedium,
                  ),
                ),
                child: Text(
                  subtotal != null
                      ? 'Agregar al carrito · S/ ${subtotal.toStringAsFixed(2)}'
                      : 'Agregar al carrito',
                  style: typography.buttonLabel.copyWith(
                    color: canSubmit ? colors.onPrimary : colors.onSurfaceSubtle,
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
