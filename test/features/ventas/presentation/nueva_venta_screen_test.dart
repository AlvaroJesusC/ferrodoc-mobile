import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ferrodoc_app/features/catalogo/data/repositories/producto_repository.dart';
import 'package:ferrodoc_app/features/catalogo/data/repositories/producto_repository_provider.dart';
import 'package:ferrodoc_app/features/catalogo/domain/models/producto.dart';
import 'package:ferrodoc_app/features/ventas/presentation/nueva_venta_screen.dart';
import 'package:ferrodoc_app/features/ventas/presentation/widgets/producto_grid_card.dart';
import 'package:ferrodoc_app/theme/app_theme.dart';

Widget _createVentaApp({
  LocalProductoRepository? prodRepo,
}) {
  final repository = prodRepo ?? LocalProductoRepository();

  return ProviderScope(
    overrides: [
      productoRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: const NuevaVentaScreen(),
    ),
  );
}

Producto _prod(String id, String nombre, double precio) {
  final now = DateTime(2026, 10, 1);
  return Producto(
    id: id,
    nombre: nombre,
    precio: precio,
    creadoEn: now,
    actualizadoEn: now,
  );
}

void main() {
  group('P11 — Nueva Venta / Carrito Widget Tests', () {
    late LocalProductoRepository prodRepo;

    setUp(() {
      prodRepo = LocalProductoRepository();
    });

    tearDown(() {
      prodRepo.dispose();
    });

    testWidgets(
        'estado inicial muestra texto oficial vacío y botón Cobrar desactivado',
        (tester) async {
      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      expect(find.text('Nueva venta'), findsOneWidget);
      expect(find.text('Producto libre'), findsOneWidget);
      expect(find.text('Ir al catálogo de productos'), findsOneWidget);
      expect(find.text('Toca un producto para agregarlo'), findsOneWidget);

      final cobrarButtonFinder = find.widgetWithText(FilledButton, 'Cobrar');
      expect(cobrarButtonFinder, findsOneWidget);

      final FilledButton cobrarButton = tester.widget(cobrarButtonFinder);
      expect(cobrarButton.onPressed, isNull);
    });

    testWidgets('agrega producto al carrito al tocar tarjeta y actualiza barra',
        (tester) async {
      await prodRepo.saveProducto(
        _prod('p1', 'Llana de metal', 18.00),
      );

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      expect(find.text('Llana de metal'), findsOneWidget);
      expect(find.text('S/ 18.00'), findsOneWidget);

      // Tocar la tarjeta del producto
      await tester.tap(find.byType(ProductoGridCard));
      await tester.pumpAndSettle();

      // La barra inferior debe actualizarse
      expect(find.text('1 producto · 1 unidad'), findsOneWidget);
      expect(find.text('Cobrar S/ 18.00'), findsOneWidget);

      final FilledButton cobrarButton =
          tester.widget(find.widgetWithText(FilledButton, 'Cobrar S/ 18.00'));
      expect(cobrarButton.onPressed, isNotNull);
    });

    testWidgets(
        'búsqueda sin coincidencias muestra mensaje y botón para producto libre',
        (tester) async {
      await prodRepo.saveProducto(
        _prod('p1', 'Taladro Bosch', 250.00),
      );

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      expect(find.text('Taladro Bosch'), findsOneWidget);

      // Ingresar término inexistente
      await tester.enterText(
        find.byType(TextField).first,
        'InexistenteXYZ',
      );
      await tester.pumpAndSettle();

      expect(find.text('No encontramos ese producto'), findsOneWidget);
      expect(find.text('Agregar como producto libre'), findsOneWidget);
    });

    testWidgets(
        'FIX-01: CarritoDetalleSheet actualiza cantidades en vivo y muestra botón Cobrar',
        (tester) async {
      await prodRepo.saveProducto(
        _prod('p1', 'Martillo Truper', 25.00),
      );

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      // Agregar al carrito
      await tester.tap(find.byType(ProductoGridCard));
      await tester.pumpAndSettle();

      // Abrir hoja de detalle del carrito tocando el resumen
      await tester.tap(find.text('1 producto · 1 unidad'));
      await tester.pumpAndSettle();

      expect(find.text('Detalle del carrito'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Cobrar S/ 25.00'), findsWidgets);

      // Tocar '+' dentro de la hoja modal
      final addIconInSheet = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byIcon(Icons.add),
      );
      await tester.tap(addIconInSheet);
      await tester.pumpAndSettle();

      // Debe actualizarse en vivo a 2 unidades y S/ 50.00 sin cerrar la hoja
      expect(find.text('Detalle del carrito'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.widgetWithText(FilledButton, 'Cobrar S/ 50.00'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'selector al por mayor permite elegir atajo recomendado (50) e ingresar cantidad manual',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await prodRepo.saveProducto(
        _prod('p_clavos', 'Clavo 2 pulgadas', 1.50),
      );

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      // Abrir hoja de cantidad desde el botón visible Cant. en la tarjeta
      await tester.ensureVisible(find.text('Cant.'));
      await tester.tap(find.text('Cant.'));
      await tester.pumpAndSettle();

      expect(find.text('Cantidad al por mayor'), findsOneWidget);
      expect(find.text('Cantidades recomendadas (al por mayor)'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);

      // Tocar atajo recomendado de 50 unidades
      await tester.tap(find.text('50'));
      await tester.pumpAndSettle();

      expect(find.text('Agregar 50 u. al carrito'), findsOneWidget);
      await tester.tap(find.text('Agregar 50 u. al carrito'));
      await tester.pumpAndSettle();

      // Carrito actualizado con 50 unidades y S/ 75.00
      expect(find.text('1 producto · 50 unidades'), findsOneWidget);
      expect(find.text('Cobrar S/ 75.00'), findsOneWidget);

      // Abrir detalle del carrito y editar cantidad manualmente a 120
      await tester.tap(find.text('1 producto · 50 unidades'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('50'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Cantidad manual'),
        '120',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Actualizar a 120 u.'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.widgetWithText(FilledButton, 'Cobrar S/ 180.00'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Producto libre permite elegir cantidad al por mayor (100)',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Producto libre'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).at(1),
        'Tornillo drywall',
      );
      await tester.enterText(
        find.byType(TextField).at(2),
        '0.50',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('100'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agregar al carrito · S/ 50.00'));
      await tester.pumpAndSettle();

      expect(find.text('1 producto · 100 unidades'), findsOneWidget);
      expect(find.text('Cobrar S/ 50.00'), findsOneWidget);
    });

    testWidgets(
        'botón lápiz Cant. en la barra del carrito edita directo si hay 1 producto y abre detalle si hay varios',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await prodRepo.saveProducto(_prod('p1', 'Disco de corte DeWalt', 6.50));
      await prodRepo.saveProducto(_prod('p2', 'Tubo PVC Pavco', 12.50));

      await tester.pumpWidget(_createVentaApp(prodRepo: prodRepo));
      await tester.pumpAndSettle();

      // Al inicio con carrito vacío no se muestra el lápiz en la barra inferior
      expect(find.byIcon(Icons.edit_rounded), findsNothing);

      // Tocar el primer producto (+1)
      await tester.tap(find.text('Disco de corte DeWalt'));
      await tester.pumpAndSettle();

      // Aparece el botón rápido con lápiz en la barra del carrito
      expect(find.byIcon(Icons.edit_rounded), findsOneWidget);

      // Al tocarlo con 1 producto abre directamente el editor de cantidad al por mayor
      await tester.tap(find.byIcon(Icons.edit_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Cantidad en carrito'), findsOneWidget);
      await tester.tap(find.text('50'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar a 50 u.'));
      await tester.pumpAndSettle();

      expect(find.text('1 producto · 50 unidades'), findsOneWidget);
      expect(find.text('Cobrar S/ 325.00'), findsOneWidget);

      // Agregar un segundo producto: ahora el lápiz abre el detalle del carrito
      await tester.tap(find.text('Tubo PVC Pavco'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.edit_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Detalle del carrito'), findsOneWidget);
    });
  });
}
