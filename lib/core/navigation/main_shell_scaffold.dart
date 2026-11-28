import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ferrodoc_app/core/navigation/shell_tab_provider.dart';
import 'package:ferrodoc_app/core/time/clock_provider.dart';
import 'package:ferrodoc_app/features/actualizacion/presentation/controllers/actualizacion_controller.dart';
import 'package:ferrodoc_app/features/actualizacion/presentation/widgets/actualizacion_dialog.dart';
import 'package:ferrodoc_app/features/catalogo/presentation/catalogo_screen.dart';
import 'package:ferrodoc_app/features/documentos/presentation/lista_documentos_screen.dart';
import 'package:ferrodoc_app/features/inicio/presentation/inicio_screen.dart';
import 'package:ferrodoc_app/features/mas/presentation/mas_menu_screen.dart';
import 'package:ferrodoc_app/features/seguridad/data/seguridad_provider.dart';
import 'package:ferrodoc_app/features/seguridad/presentation/bloqueo_screen.dart';
import 'package:ferrodoc_app/features/ventas/presentation/controllers/carrito_controller.dart';
import 'package:ferrodoc_app/features/ventas/presentation/nueva_venta_screen.dart';
import 'package:ferrodoc_app/theme/app_colors.dart';

/// Contenedor raíz con las 5 pestañas de la barra inferior especificadas en P01-P24:
/// 1. Inicio (P02)
/// 2. Documentos (P04)
/// 3. Ventas (P11 / P14)
/// 4. Catálogo (P09)
/// 5. Más (P03)
///
/// Integra la pantalla de bloqueo P24 cuando la seguridad esté activa y bloqueada.
class MainShellScaffold extends ConsumerStatefulWidget {
  const MainShellScaffold({super.key});

  @override
  ConsumerState<MainShellScaffold> createState() => _MainShellScaffoldState();
}

class _MainShellScaffoldState extends ConsumerState<MainShellScaffold>
    with WidgetsBindingObserver {
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_verificarActualizacionSilenciosa());
    });
  }

  Future<void> _verificarActualizacionSilenciosa() async {
    final info = await ref
        .read(actualizacionNotifierProvider.notifier)
        .verificarSilencioso();
    if (!mounted || info == null) return;
    final seguridad = ref.read(seguridadProvider);
    if (seguridad.bloqueoActivo && !seguridad.estaAutenticado) return;
    await ActualizacionDialog.mostrar(context, info: info);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = ref.read(appClockProvider)();
    final seguridad = ref.read(seguridadProvider);

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (seguridad.bloqueoActivo && seguridad.estaAutenticado) {
        _backgroundedAt ??= now;
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final pausedAt = _backgroundedAt;
      _backgroundedAt = null;
      if (pausedAt == null) return;
      if (!seguridad.bloqueoActivo || !seguridad.estaAutenticado) return;

      final elapsed = now.difference(pausedAt);
      if (elapsed.inSeconds >= seguridad.tiempoBloqueo.segundos) {
        ref.read(seguridadProvider.notifier).bloquear();
      }
    }
  }

  void _onTabSelected(int index) {
    final current = ref.read(shellTabIndexProvider);
    if (current == index) return;
    ref.read(shellTabIndexProvider.notifier).setTab(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final seguridad = ref.watch(seguridadProvider);
    final currentIndex = ref.watch(shellTabIndexProvider);
    final carritoIsEmpty = ref.watch(
      carritoNotifierProvider.select((c) => c.isEmpty),
    );

    if (seguridad.bloqueoActivo && !seguridad.estaAutenticado) {
      return BloqueoScreen(
        onDesbloqueado: () =>
            ref.read(seguridadProvider.notifier).desbloquear(),
      );
    }

    final tabs = [
      InicioScreen(onNavigateToTab: _onTabSelected),
      const ListaDocumentosScreen(),
      NuevaVentaScreen(
        isActiveTab: currentIndex == 2,
        onVolverAInicio: () => _onTabSelected(0),
        onIrACatalogo: () => _onTabSelected(3),
      ),
      const CatalogoScreen(),
      const MasMenuScreen(),
    ];

    return PopScope(
      canPop: currentIndex == 0 && carritoIsEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (currentIndex == 2 && !carritoIsEmpty) {
          // NuevaVentaScreen's PopScope handles the confirmation dialog
          // and invokes onVolverAInicio if confirmed.
          return;
        }
        if (currentIndex != 0) {
          _onTabSelected(0);
        } else if (!carritoIsEmpty) {
          _onTabSelected(2);
        }
      },
      child: Scaffold(
        body: IndexedStack(index: currentIndex, children: tabs),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(
                color: colors.hairline,
                width: colors.hairlineWidth,
              ),
            ),
          ),
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: _onTabSelected,
            backgroundColor: colors.surface,
            indicatorColor: colors.primaryContainer,
            elevation: 0,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home, color: colors.primary),
                label: 'Inicio',
              ),
              NavigationDestination(
                icon: const Icon(Icons.description_outlined),
                selectedIcon: Icon(Icons.description, color: colors.primary),
                label: 'Documentos',
              ),
              NavigationDestination(
                icon: const Icon(Icons.point_of_sale_outlined),
                selectedIcon: Icon(Icons.point_of_sale, color: colors.primary),
                label: 'Ventas',
              ),
              NavigationDestination(
                icon: const Icon(Icons.inventory_2_outlined),
                selectedIcon: Icon(Icons.inventory_2, color: colors.primary),
                label: 'Catálogo',
              ),
              NavigationDestination(
                icon: const Icon(Icons.more_horiz_outlined),
                selectedIcon: Icon(Icons.more_horiz, color: colors.primary),
                label: 'Más',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
