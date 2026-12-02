import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/carrito_state.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/linea_venta.dart';
import 'package:ferrodoc_app/features/ventas/presentation/controllers/carrito_controller.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Hoja inferior modal con el desglose detallado de las líneas del carrito (P11).
class CarritoDetalleSheet extends ConsumerWidget {
  const CarritoDetalleSheet({
    required this.onIncrementar,
    required this.onDecrementar,
    required this.onQuitar,
    required this.onVaciar,
    this.onCambiarCantidad,
    this.onCobrar,
    this.carrito,
    super.key,
  });

  final CarritoState? carrito;
  final ValueChanged<String> onIncrementar;
  final ValueChanged<String> onDecrementar;
  final ValueChanged<LineaVenta> onQuitar;
  final ValueChanged<LineaVenta>? onCambiarCantidad;
  final VoidCallback onVaciar;
  final VoidCallback? onCobrar;

  static Future<void> show(
    BuildContext context, {
    CarritoState? carrito,
    required ValueChanged<String> onIncrementar,
    required ValueChanged<String> onDecrementar,
    required ValueChanged<LineaVenta> onQuitar,
    ValueChanged<LineaVenta>? onCambiarCantidad,
    required VoidCallback onVaciar,
    VoidCallback? onCobrar,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CarritoDetalleSheet(
        carrito: carrito,
        onIncrementar: onIncrementar,
        onDecrementar: onDecrementar,
        onQuitar: onQuitar,
        onCambiarCantidad: onCambiarCantidad,
        onVaciar: onVaciar,
        onCobrar: onCobrar,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final liveCarrito = ref.watch(carritoNotifierProvider);
    final activeCarrito = carrito ?? liveCarrito;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(shapes.radiusLarge),
        ),
      ),
      padding: EdgeInsetsDirectional.only(
        top: shapes.spaceMedium,
        bottom: shapes.spaceLarge,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Asa de arrastre visual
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

            // Encabezado de la hoja
            Padding(
              padding:
                  EdgeInsetsDirectional.symmetric(horizontal: shapes.spaceBase),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Detalle del carrito',
                      style: typography.titleSection.copyWith(
                        color: colors.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (activeCarrito.isNotEmpty)
                    TextButton(
                      onPressed: onVaciar,
                      child: Text(
                        'Vaciar carrito',
                        style: typography.buttonLabel.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            Divider(color: colors.hairline, height: shapes.spaceLarge),

            // Lista de líneas del carrito
            if (activeCarrito.isEmpty)
              Padding(
                padding: EdgeInsetsDirectional.all(shapes.spaceXXLarge),
                child: Center(
                  child: Text(
                    'El carrito está vacío',
                    style: typography.bodyMedium.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsetsDirectional.symmetric(
                    horizontal: shapes.spaceBase,
                  ),
                  itemCount: activeCarrito.lineas.length,
                  separatorBuilder: (_, index) =>
                      Divider(color: colors.hairline, height: shapes.spaceMedium),
                  itemBuilder: (context, index) {
                    final linea = activeCarrito.lineas[index];
                    return _LineaItemRow(
                      linea: linea,
                      onIncrementar: () => onIncrementar(linea.id),
                      onDecrementar: () {
                        onDecrementar(linea.id);
                        if (carrito == null &&
                            ref.read(carritoNotifierProvider).isEmpty &&
                            context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                      onCambiarCantidad: onCambiarCantidad != null
                          ? () => onCambiarCantidad!(linea)
                          : null,
                      onQuitar: () {
                        onQuitar(linea);
                        if (carrito == null &&
                            ref.read(carritoNotifierProvider).isEmpty &&
                            context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                    );
                  },
                ),
              ),

            SizedBox(height: shapes.spaceMedium),

            // Resumen de total y botón de cobro
            Padding(
              padding:
                  EdgeInsetsDirectional.symmetric(horizontal: shapes.spaceBase),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Subtotal',
                    style: typography.bodyMedium.copyWith(
                      color: colors.onSurfaceMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    activeCarrito.subtotalFormateado,
                    style: typography.titleSection.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),

            if (activeCarrito.isNotEmpty && onCobrar != null) ...[
              SizedBox(height: shapes.spaceBase),
              Padding(
                padding: EdgeInsetsDirectional.symmetric(
                  horizontal: shapes.spaceBase,
                ),
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onCobrar!();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: shapes.cardBorderRadius,
                      ),
                    ),
                    child: Text(
                      'Cobrar ${activeCarrito.subtotalFormateado}',
                      style: typography.buttonLabel.copyWith(
                        color: colors.onPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LineaItemRow extends StatelessWidget {
  const _LineaItemRow({
    required this.linea,
    required this.onIncrementar,
    required this.onDecrementar,
    required this.onQuitar,
    this.onCambiarCantidad,
  });

  final LineaVenta linea;
  final VoidCallback onIncrementar;
  final VoidCallback onDecrementar;
  final VoidCallback onQuitar;
  final VoidCallback? onCambiarCantidad;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Fila superior: Nombre del producto + botón Quitar
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    linea.nombre,
                    style: typography.bodyMedium.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: shapes.spaceXSmall * 0.5),
                  Row(
                    children: [
                      Text(
                        '${linea.precioUnitarioFormateado} c/u',
                        style: typography.labelSubtle.copyWith(
                          color: colors.onSurfaceMuted,
                          fontSize: 12,
                        ),
                      ),
                      if (linea.esProductoLibre) ...[
                        SizedBox(width: shapes.spaceSmall),
                        Container(
                          padding: EdgeInsetsDirectional.symmetric(
                            horizontal: shapes.spaceSmall * 0.75,
                            vertical: shapes.spaceXSmall * 0.25,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: shapes.pillBorderRadius,
                          ),
                          child: Text(
                            'Libre',
                            style: typography.badgeLabel.copyWith(
                              color: colors.primary,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, size: 20, color: colors.error),
              onPressed: onQuitar,
              tooltip: 'Quitar',
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
            ),
          ],
        ),

        SizedBox(height: shapes.spaceSmall),

        // Fila inferior: Control de cantidad (con edición manual táctil) y subtotal amplio
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.scaffoldBackground,
                borderRadius: shapes.pillBorderRadius,
                border: Border.all(
                  color: colors.hairline,
                  width: colors.hairlineWidth,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove, size: 16),
                    color: colors.onSurface,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onDecrementar,
                  ),
                  Tooltip(
                    message: 'Tocar para editar cantidad',
                    child: InkWell(
                      onTap: onCambiarCantidad,
                      borderRadius: shapes.smallBorderRadius,
                      child: Padding(
                        padding: EdgeInsetsDirectional.symmetric(
                          horizontal: shapes.spaceMedium,
                          vertical: shapes.spaceXSmall,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${linea.cantidad}',
                              style: typography.buttonLabel.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (onCambiarCantidad != null) ...[
                              SizedBox(width: shapes.spaceXSmall),
                              Icon(
                                Icons.edit_outlined,
                                size: 13,
                                color: colors.primary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add, size: 16),
                    color: colors.primary,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onIncrementar,
                  ),
                ],
              ),
            ),
            SizedBox(width: shapes.spaceMedium),
            Flexible(
              child: Text(
                linea.subtotalFormateado,
                style: typography.titleCard.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
