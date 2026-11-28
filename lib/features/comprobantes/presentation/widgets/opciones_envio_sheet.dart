import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_image_service.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_pdf_service.dart';
import 'package:ferrodoc_app/features/comprobantes/domain/services/comprobante_share_service.dart';
import 'package:ferrodoc_app/features/configuracion/data/configuracion_provider.dart';
import 'package:ferrodoc_app/features/ventas/data/repositories/venta_repository_provider.dart';
import 'package:ferrodoc_app/features/ventas/domain/models/venta.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';
import 'package:ferrodoc_app/theme/app_shapes.dart';
import 'package:ferrodoc_app/theme/app_typography.dart';

/// Hoja inferior modal con opciones de envío del comprobante digital (P17 / F12).
class OpcionesEnvioSheet extends ConsumerStatefulWidget {
  const OpcionesEnvioSheet({
    required this.venta,
    super.key,
  });

  final Venta venta;

  static Future<void> show(
    BuildContext context, {
    required Venta venta,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => OpcionesEnvioSheet(venta: venta),
    );
  }

  @override
  ConsumerState<OpcionesEnvioSheet> createState() => _OpcionesEnvioSheetState();
}

class _OpcionesEnvioSheetState extends ConsumerState<OpcionesEnvioSheet> {
  late final TextEditingController _telefonoController;
  bool _mostrarInputTelefono = false;
  bool _isGeneratingFile = false;
  String? _telefonoError;

  @override
  void initState() {
    super.initState();
    _telefonoController =
        TextEditingController(text: widget.venta.cliente?.telefono ?? '');
    _mostrarInputTelefono = widget.venta.cliente?.telefono == null;
  }

  @override
  void dispose() {
    _telefonoController.dispose();
    super.dispose();
  }

  String? get _telefonoValidoActual {
    final tel = _telefonoController.text.trim();
    if (tel.length == 9 && RegExp(r'^\d{9}$').hasMatch(tel)) {
      return tel;
    }
    return null;
  }

  Future<void> _enviarWhatsApp() async {
    final telefono = _telefonoValidoActual;
    if (telefono == null) {
      setState(() {
        _mostrarInputTelefono = true;
        _telefonoError = 'Escribe un número de 9 dígitos';
      });
      return;
    }

    // Capturar referencias ANTES de cerrar la hoja para evitar uso de ref desmontado
    final shareService = ref.read(comprobanteShareServiceProvider);
    final ventaRepo = ref.read(ventaRepositoryProvider);
    final config = ref.read(configuracionProvider);
    final messenger = ScaffoldMessenger.of(context);
    final colors = AppColors.of(context);
    final venta = widget.venta;

    final mensaje = shareService.formatearMensajeWhatsApp(
      venta: venta,
      configuracion: config,
    );

    final exito = await shareService.enviarWhatsApp(
      telefono: telefono,
      mensaje: mensaje,
    );

    if (!mounted) return;

    if (exito) {
      await ventaRepo.marcarCompartido(venta.id);
      if (mounted) {
        Navigator.of(context).pop();
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Comprobante enviado a WhatsApp'),
          ),
        );
      }
    } else {
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'No encontramos WhatsApp en este teléfono',
          ),
          backgroundColor: colors.error,
          action: SnackBarAction(
            label: 'Compartir de otra forma',
            textColor: colors.onErrorContainer,
            onPressed: () async {
              await shareService.compartirSistema(
                titulo: 'Comprobante ${venta.numeroVenta}',
                contenido: mensaje,
              );
              await ventaRepo.marcarCompartido(venta.id);
            },
          ),
        ),
      );
    }
  }

  Future<void> _enviarComoPdf() async {
    if (_isGeneratingFile) return;
    setState(() => _isGeneratingFile = true);

    final pdfService = ref.read(comprobantePdfServiceProvider);
    final shareService = ref.read(comprobanteShareServiceProvider);
    final ventaRepo = ref.read(ventaRepositoryProvider);
    final config = ref.read(configuracionProvider);
    final telefono = _telefonoValidoActual;

    try {
      final path = await pdfService.generarYGuardarPdf(
        venta: widget.venta,
        configuracion: config,
      );

      await shareService.compartirArchivoPdf(
        pathPdf: path,
        titulo: 'Comprobante ${widget.venta.numeroVenta}',
        telefono: telefono,
      );

      await ventaRepo.marcarCompartido(widget.venta.id);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isGeneratingFile = false);
      }
      await _compartirArchivo();
    }
  }

  Future<void> _enviarComoImagen() async {
    if (_isGeneratingFile) return;
    setState(() => _isGeneratingFile = true);

    final imageService = ref.read(comprobanteImageServiceProvider);
    final shareService = ref.read(comprobanteShareServiceProvider);
    final ventaRepo = ref.read(ventaRepositoryProvider);
    final config = ref.read(configuracionProvider);
    final telefono = _telefonoValidoActual;

    try {
      final path = await imageService.generarYGuardarImagen(
        venta: widget.venta,
        configuracion: config,
      );

      await shareService.compartirArchivoImagen(
        pathImagen: path,
        titulo: 'Comprobante ${widget.venta.numeroVenta}',
        telefono: telefono,
      );

      await ventaRepo.marcarCompartido(widget.venta.id);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isGeneratingFile = false);
      }
      await _compartirArchivo();
    }
  }

  Future<void> _compartirArchivo() async {
    final shareService = ref.read(comprobanteShareServiceProvider);
    final ventaRepo = ref.read(ventaRepositoryProvider);
    final config = ref.read(configuracionProvider);
    final contenido = shareService.formatearMensajeWhatsApp(
      venta: widget.venta,
      configuracion: config,
    );

    await shareService.compartirSistema(
      titulo: 'Comprobante ${widget.venta.numeroVenta}',
      contenido: contenido,
    );

    await ventaRepo.marcarCompartido(widget.venta.id);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shapes = AppShapes.of(context);
    final typography = AppTypography.of(context);
    final telefonoValido = _telefonoValidoActual;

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
              SizedBox(height: shapes.spaceBase),

              Text(
                'Opciones de envío',
                style: typography.titleSection.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: shapes.spaceSmall),
              Text(
                'Comprobante ${widget.venta.numeroVenta} por ${widget.venta.totalFormateado}',
                style: typography.bodyRegular.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
              SizedBox(height: shapes.spaceLarge),

              // Opción 1: Mensaje rápido a WhatsApp (y número para envío directo de PDF/Imagen)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.scaffoldBackground,
                  borderRadius: shapes.cardBorderRadius,
                  border: Border.all(
                    color: colors.hairline,
                    width: colors.hairlineWidth,
                  ),
                ),
                child: Padding(
                  padding: EdgeInsetsDirectional.all(shapes.spaceBase),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.chat_outlined,
                            color: colors.success,
                            size: 24,
                          ),
                          SizedBox(width: shapes.spaceBase),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Mensaje rápido al cliente',
                                  style: typography.bodyMedium.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Abre WhatsApp directamente en el chat del número ingresado',
                                  style: typography.labelSubtle.copyWith(
                                    color: colors.onSurfaceMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_mostrarInputTelefono) ...[
                        SizedBox(height: shapes.spaceBase),
                        TextField(
                          controller: _telefonoController,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(9),
                          ],
                          onChanged: (_) {
                            setState(() {
                              _telefonoError = null;
                            });
                          },
                          decoration: InputDecoration(
                            labelText: 'Número del cliente',
                            hintText: '9 dígitos para WhatsApp',
                            prefixText: '+51 ',
                            errorText: _telefonoError,
                            filled: true,
                            fillColor: colors.surface,
                            border: OutlineInputBorder(
                              borderRadius: shapes.cardBorderRadius,
                              borderSide: BorderSide(
                                color: colors.hairline,
                                width: colors.hairlineWidth,
                              ),
                            ),
                          ),
                        ),
                      ] else if (widget.venta.cliente?.telefono != null) ...[
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton.icon(
                            onPressed: () {
                              setState(() {
                                _mostrarInputTelefono = true;
                              });
                            },
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Cambiar número'),
                          ),
                        ),
                      ],
                      SizedBox(height: shapes.spaceBase),
                      FilledButton.icon(
                        onPressed: _isGeneratingFile ? null : _enviarWhatsApp,
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: Text(
                          telefonoValido != null
                              ? 'Enviar a $telefonoValido'
                              : 'Enviar por WhatsApp',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: colors.onPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: shapes.cardBorderRadius,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: shapes.spaceBase),

              if (_isGeneratingFile) ...[
                LinearProgressIndicator(
                  color: colors.primary,
                  backgroundColor: colors.primaryContainer,
                ),
                SizedBox(height: shapes.spaceSmall),
              ],

              if (telefonoValido != null) ...[
                Text(
                  'También puedes adjuntar el archivo directo al WhatsApp de $telefonoValido:',
                  style: typography.labelSubtle.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
                SizedBox(height: shapes.spaceSmall),
              ],

              // Opción 2: Enviar archivo en formato PDF o Imagen PNG real (FIX-12)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isGeneratingFile ? null : _enviarComoPdf,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('Enviar como PDF'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.onSurface,
                        side: BorderSide(
                          color: colors.hairline,
                          width: colors.hairlineWidth,
                        ),
                        padding: EdgeInsetsDirectional.symmetric(
                          vertical: shapes.spaceMedium,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: shapes.cardBorderRadius,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: shapes.spaceSmall),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isGeneratingFile ? null : _enviarComoImagen,
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: const Text('Enviar como Imagen'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.onSurface,
                        side: BorderSide(
                          color: colors.hairline,
                          width: colors.hairlineWidth,
                        ),
                        padding: EdgeInsetsDirectional.symmetric(
                          vertical: shapes.spaceMedium,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: shapes.cardBorderRadius,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              SizedBox(height: shapes.spaceSmall),

              // Opción 3: Compartir mediante hoja del sistema
              OutlinedButton.icon(
                onPressed: _isGeneratingFile ? null : _compartirArchivo,
                icon: const Icon(Icons.share_outlined, size: 20),
                label: const Text('Enviar archivo o compartir de otra forma'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.onSurface,
                  side: BorderSide(
                    color: colors.hairline,
                    width: colors.hairlineWidth,
                  ),
                  padding: EdgeInsetsDirectional.symmetric(
                    vertical: shapes.spaceBase,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: shapes.cardBorderRadius,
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
