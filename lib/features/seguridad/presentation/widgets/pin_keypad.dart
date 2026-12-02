import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Teclado numérico táctil ergonómico para ingreso de PIN y biometría (P21, P24).
class PinKeypad extends StatelessWidget {
  const PinKeypad({
    required this.onKeyPressed,
    required this.onDelete,
    this.onClearAll,
    this.onBiometric,
    this.showBiometric = false,
    this.canDelete = true,
    this.enabled = true,
    super.key,
  });

  final ValueChanged<String> onKeyPressed;
  final VoidCallback onDelete;
  final VoidCallback? onClearAll;
  final VoidCallback? onBiometric;
  final bool showBiometric;
  final bool canDelete;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final keySize = shapes.spaceXXLarge + shapes.spaceBase;

    return Padding(
      padding: EdgeInsetsDirectional.symmetric(horizontal: shapes.spaceXLarge),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PinKeypadRow(
            digits: const ['1', '2', '3'],
            enabled: enabled,
            onKeyPressed: onKeyPressed,
          ),
          SizedBox(height: shapes.spaceMedium),
          _PinKeypadRow(
            digits: const ['4', '5', '6'],
            enabled: enabled,
            onKeyPressed: onKeyPressed,
          ),
          SizedBox(height: shapes.spaceMedium),
          _PinKeypadRow(
            digits: const ['7', '8', '9'],
            enabled: enabled,
            onKeyPressed: onKeyPressed,
          ),
          SizedBox(height: shapes.spaceMedium),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (showBiometric)
                _PinKeyButton(
                  enabled: enabled,
                  semanticsLabel: 'Usar huella digital',
                  onTap: onBiometric,
                  child: Icon(
                    Icons.fingerprint_rounded,
                    size: shapes.spaceLarge + shapes.spaceSmall,
                    color: enabled ? colors.primary : colors.onSurfaceMuted,
                  ),
                )
              else
                SizedBox(width: keySize, height: keySize),
              _PinDigitKey(
                digit: '0',
                enabled: enabled,
                onTap: () => onKeyPressed('0'),
              ),
              _PinDeleteKey(
                enabled: enabled,
                canDelete: canDelete,
                onDelete: onDelete,
                onClearAll: onClearAll,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PinKeypadRow extends StatelessWidget {
  const _PinKeypadRow({
    required this.digits,
    required this.enabled,
    required this.onKeyPressed,
  });

  final List<String> digits;
  final bool enabled;
  final ValueChanged<String> onKeyPressed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits
          .map(
            (digit) => _PinDigitKey(
              digit: digit,
              enabled: enabled,
              onTap: () => onKeyPressed(digit),
            ),
          )
          .toList(),
    );
  }
}

class _PinDigitKey extends StatelessWidget {
  const _PinDigitKey({
    required this.digit,
    required this.enabled,
    required this.onTap,
  });

  final String digit;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final typography = AppTypography.of(context);

    return _PinKeyButton(
      enabled: enabled,
      semanticsLabel: 'Dígito $digit',
      onTap: onTap,
      child: Text(
        digit,
        style: typography.titleSection.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: enabled ? colors.onSurface : colors.onSurfaceMuted,
        ),
      ),
    );
  }
}

class _PinKeyButton extends StatelessWidget {
  const _PinKeyButton({
    required this.enabled,
    required this.semanticsLabel,
    required this.child,
    this.onTap,
  });

  final bool enabled;
  final String semanticsLabel;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final keySize = shapes.spaceXXLarge + shapes.spaceBase;

    return Semantics(
      button: true,
      enabled: enabled && onTap != null,
      label: semanticsLabel,
      child: InkWell(
        onTap: enabled && onTap != null
            ? () {
                HapticFeedback.lightImpact();
                onTap!();
              }
            : null,
        customBorder: const CircleBorder(),
        child: Container(
          width: keySize,
          height: keySize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: enabled
                ? colors.scaffoldBackground
                : colors.hairline.withValues(alpha: 0.2),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Botón destructivo tonal rojo para borrar un dígito (toque) o limpiar todo el PIN (mantener presionado).
class _PinDeleteKey extends StatelessWidget {
  const _PinDeleteKey({
    required this.enabled,
    required this.canDelete,
    required this.onDelete,
    this.onClearAll,
  });

  final bool enabled;
  final bool canDelete;
  final VoidCallback onDelete;
  final VoidCallback? onClearAll;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final keySize = shapes.spaceXXLarge + shapes.spaceBase;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isActive = enabled && canDelete;

    final Color bgColor;
    final Color borderColor;
    final Color iconColor;

    if (!enabled) {
      bgColor = colors.hairline.withValues(alpha: 0.2);
      borderColor = Colors.transparent;
      iconColor = colors.onSurfaceMuted;
    } else if (isActive) {
      bgColor = colors.errorContainer;
      borderColor = colors.error.withValues(alpha: 0.55);
      iconColor = colors.onErrorContainer;
    } else {
      bgColor = colors.errorContainer.withValues(alpha: 0.45);
      borderColor = colors.error.withValues(alpha: 0.25);
      iconColor = colors.error.withValues(alpha: 0.7);
    }

    return Semantics(
      button: true,
      enabled: isActive,
      label: 'Borrar dígito',
      child: Tooltip(
        message: onClearAll != null
            ? 'Borrar dígito (mantén presionado para limpiar)'
            : 'Borrar dígito',
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: isActive
                ? () {
                    HapticFeedback.lightImpact();
                    onDelete();
                  }
                : null,
            onLongPress: isActive && onClearAll != null
                ? () {
                    HapticFeedback.mediumImpact();
                    onClearAll!();
                  }
                : null,
            customBorder: const CircleBorder(),
            splashColor: colors.error.withValues(alpha: 0.2),
            highlightColor: colors.error.withValues(alpha: 0.12),
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              width: keySize,
              height: keySize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: bgColor,
                border: Border.all(
                  color: borderColor,
                  width: isActive ? 1.5 : 1.0,
                ),
              ),
              child: Icon(
                Icons.backspace_rounded,
                size: shapes.spaceLarge,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
