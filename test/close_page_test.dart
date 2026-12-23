import 'package:cafeteria_flutter/models/close.dart';
import 'package:cafeteria_flutter/models/close_item.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/pages/close_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

class _Inventory extends InventoryProvider {
  final List<Close> records = [];
  int updates = 0;
  @override
  List<Close> get closes => records;
  @override
  List<Product> get products => [
        Product(
            id: 1,
            name: 'Café',
            costPrice: 1,
            salePrice: 2,
            quantity: 10,
            minStock: 1,
            updatedAt: 0)
      ];
  @override
  Future<void> fetchProducts() async {}
  @override
  Future<void> fetchCloses() async {}
  @override
  Future<List<CloseItem>> getCloseItems(String date) async => [];
  @override
  Future<bool> checkCloseExists(String date) async =>
      records.any((item) => item.date == date);
  @override
  Future<void> generateClose(String date, Map<int, int> quantities) async {
    records.add(Close(
        date: date,
        totalSoldUnits: 1,
        totalRevenue: 2,
        totalProfit: 1,
        createdAt: DateTime(2026, 1, 1, 16, 35).millisecondsSinceEpoch));
    notifyListeners();
  }

  @override
  Future<void> updateClose(String date, Map<int, int> quantities) async {
    updates++;
    notifyListeners();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('es', null));
  testWidgets('El cierre persiste al volver y permite consultar y actualizar',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final inventory = _Inventory();
    Future<void> openPage() async {
      await tester.pumpWidget(ChangeNotifierProvider<InventoryProvider>.value(
          value: inventory,
          child: MaterialApp(
              home: DefaultTabController(
                  length: 5, child: ClosePage(key: UniqueKey())))));
      await tester.pumpAndSettle();
    }

    await openPage();
    expect(find.text('Pendiente'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '9');
    await tester.pumpAndSettle();
    expect(find.text('En progreso'), findsOneWidget);
    await tester.tap(find.text('Realizar cierre diario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hacer cierre'));
    await tester.pumpAndSettle();
    expect(find.text('Completado'), findsOneWidget);
    await openPage();
    expect(find.text('Completado'), findsOneWidget);
    expect(find.text('Cierre a las 16:35'), findsOneWidget);
    await tester.tap(find.text('Ver resumen'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del cierre'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '8');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Actualizar cierre'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Actualizar'));
    await tester.pumpAndSettle();
    expect(inventory.updates, 1);
    expect(inventory.records, hasLength(1));
    expect(find.text('Completado'), findsOneWidget);
    inventory.records.clear();
    await openPage();
    expect(find.text('Pendiente'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Al cambiar el día conserva el cierre anterior y reinicia el conteo',
      (tester) async {
    var now = DateTime(2026, 12, 31, 23, 59);
    final inventory = _Inventory();
    await inventory.generateClose('2026-12-31', {1: 9});
    await tester.pumpWidget(ChangeNotifierProvider<InventoryProvider>.value(
      value: inventory,
      child: MaterialApp(home: ClosePage(now: () => now)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Completado'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '8');
    await tester.pumpAndSettle();
    expect(find.text('En progreso'), findsOneWidget);
    now = DateTime(2027, 1, 1);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Realizar cierre diario'), findsOneWidget);
    expect(find.text('8'), findsNothing);
    expect(inventory.records.single.date, '2026-12-31');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
