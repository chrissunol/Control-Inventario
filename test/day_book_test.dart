import 'package:cafeteria_flutter/data/database_helper.dart';
import 'package:cafeteria_flutter/data/inventory_repository.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/pages/close_page.dart';
import 'package:cafeteria_flutter/ui/pages/data_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('es');
  });
  testWidgets('Gastos, mermas y caja en una pantalla de teléfono',
      (tester) async {
    final db = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath);
    final repo = InventoryRepository(databaseHelper: db);
    final provider = InventoryProvider(repository: repo);
    await repo.upsertProduct(Product(
        name: 'Pan',
        costPrice: 2,
        salePrice: 5,
        quantity: 20,
        minStock: 1,
        updatedAt: 0));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
            home: DefaultTabController(length: 5, child: ClosePage()))));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextField).last, '10');
    await tester.pumpAndSettle();
    await tap('Gastos, mermas y caja');
    await tap('Gasto');
    await tester.enterText(find.byType(TextField).at(3), 'Taxi');
    await tester.enterText(find.byType(TextField).last, '5,25');
    await tester.pumpAndSettle();
    await tap('Agregar');
    await tap('Merma');
    await tap('Producto');
    await tap('Pan');
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.pumpAndSettle();
    await tap('Agregar');
    await tester.enterText(find.byType(TextField).at(0), '10');
    await tester.enterText(find.byType(TextField).at(1), '15');
    await tester.enterText(find.byType(TextField).at(2), '29.75');
    await tester.pumpAndSettle();
    await tap('Guardar datos del día');
    await tap('Realizar cierre diario');
    await tap('Hacer cierre');
    expect(provider.closes.single.netProfit, 14.75);
    expect(provider.closes.single.totalSoldUnits, 8);
    await tap('Ver resumen');
    expect(find.text('Caja cuadrada'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: DataManagementPage()));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(find.text('FlowStock · Versión 1.1.0'), findsOneWidget);
    await db.close();
  });
}
