import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/carrito_state.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Barra inferior fija del carrito de compras para P11 Nueva venta.
///
/// Cumple con las directrices de ferrodoc-spec-and-screens:
/// - Estado inicial vacío: muestra "Toca un producto para agregarlo" y botón Cobrar desactivado.
/// - Con productos: resumen ("3 productos · 5 unidades"), total, acceso rápido
///   para editar cantidades manualmente y botón "Cobrar S/ XX.XX".
class CarritoBottomBar extends StatelessWidget {
  const CarritoBottomBar({
    required this.carrito,
    required this.onOpenDetalle,
    required this.onCobrar,
    this.onEditarCantidad,
    super.key,
  });

  final CarritoState carrito;
  final VoidCallback onOpenDetalle;
  final VoidCallback onCobrar;
  final VoidCallback? onEditarCantidad;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final isEmpty = carrito.isEmpty;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(
            color: colors.hairline,
            width: colors.hairlineWidth,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            offset: const Offset(0, -2),
            blurRadius: 8,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: shapes.spaceBase,
            vertical: shapes.spaceMedium,
          ),
          child: isEmpty
              ? Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Toca un producto para agregarlo',
                        style: typography.bodyRegular.copyWith(
                          color: colors.onSurfaceMuted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    SizedBox(width: shapes.spaceMedium),
                    FilledButton(
                      onPressed: null,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        disabledBackgroundColor: colors.hairline,
                        disabledForegroundColor: colors.onSurfaceSubtle,
                        shape: shapes.mediumShape(),
                        padding: EdgeInsetsDirectional.symmetric(
                          horizontal: shapes.spaceLarge,
                          vertical: shapes.spaceMedium,
                        ),
                      ),
                      child: Text(
                        'Cobrar',
                        style: typography.buttonLabel.copyWith(
                          color: colors.onSurfaceSubtle,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Fila superior: resumen/total del carrito + acceso directo a editar cantidad
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: onOpenDetalle,
                            borderRadius: shapes.mediumBorderRadius,
                            child: Padding(
                              padding: EdgeInsetsDirectional.symmetric(
                                vertical: shapes.spaceXSmall,
                                horizontal: shapes.spaceXSmall,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          carrito.resumenTexto,
                                          style: typography.labelSubtle
                                              .copyWith(
                                                color: colors.onSurfaceMuted,
                                                fontSize: 12,
                                              ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_up,
                                        size: 16,
                                        color: colors.primary,
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: shapes.spaceXSmall * 0.5),
                                  Text(
                                    carrito.subtotalFormateado,
                                    style: typography.titleSection.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 18,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (onEditarCantidad != null) ...[
                          SizedBox(width: shapes.spaceSmall),
                          _EditarCantidadBarButton(
                            esProductoUnico: carrito.cantidadProductos == 1,
                            onTap: onEditarCantidad!,
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: shapes.spaceSmall),
                    // Fila inferior: botón principal Cobrar de ancho completo
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: onCobrar,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          shape: shapes.mediumShape(),
                        ),
                        child: Text(
                          'Cobrar ${carrito.subtotalFormateado}',
                          style: typography.buttonLabel.copyWith(
                            color: colors.onPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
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

/// Botón táctil compacto en la barra del carrito para editar cantidades manualmente.
class _EditarCantidadBarButton extends StatelessWidget {
  const _EditarCantidadBarButton({
    required this.esProductoUnico,
    required this.onTap,
  });

  final bool esProductoUnico;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);

    final tooltipText = esProductoUnico
        ? 'Editar cantidad del producto'
        : 'Editar cantidades del carrito';

    return Semantics(
      button: true,
      label: tooltipText,
      child: Tooltip(
        message: tooltipText,
        child: Material(
          color: colors.primaryContainer,
          shape: shapes.mediumShape(
            side: BorderSide(
              color: colors.primary.withValues(alpha: 0.4),
              width: colors.hairlineWidth,
            ),
          ),
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            borderRadius: shapes.mediumBorderRadius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: EdgeInsetsDirectional.symmetric(
                  horizontal: shapes.spaceMedium,
                  vertical: shapes.spaceSmall,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.edit_rounded,
                      size: 16,
                      color: colors.onPrimaryContainer,
                    ),
                    SizedBox(width: shapes.spaceXSmall + 2),
                    Text(
                      esProductoUnico ? 'Editar cant.' : 'Cantidades',
                      style: typography.badgeLabel.copyWith(
                        color: colors.onPrimaryContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
