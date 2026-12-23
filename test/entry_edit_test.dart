import 'package:cafeteria_flutter/data/database_helper.dart';
import 'package:cafeteria_flutter/data/inventory_repository.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/pages/entry_history_page.dart';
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
  testWidgets('Editar y consultar correcciones desde el historial',
      (tester) async {
    final db = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath);
    final repo = InventoryRepository(databaseHelper: db);
    final provider = InventoryProvider(repository: repo);
    await tester.runAsync(() async {
      await repo.upsertProduct(Product(
          name: 'Pan',
          costPrice: 1,
          salePrice: 2,
          quantity: 10,
          minStock: 1,
          updatedAt: 0));
      await repo.addEntries({(await repo.getAllProducts()).single.id!: 5});
      await repo.generateClose(
          repo.todayIso(), {(await repo.getAllProducts()).single.id!: 12});
      await provider.fetchEntries();
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider, child: const MaterialApp(home: EntryHistoryPage())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opciones de entrada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar entrada'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await repo.getAllProducts();
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.pumpAndSettle();
    expect(find.text('Pan · 12 → 10 (-2)'), findsOneWidget);
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar cierres'), findsOneWidget);
    expect(provider.entries.single.quantity, 5);
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();
    expect(provider.entries.single.quantity, 5);
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar corrección'));
    await tester.pumpAndSettle();
    expect(find.text('Modificado'), findsOneWidget);
    expect(provider.entries.single.quantity, 3);
    await tester.tap(find.text('Modificado'));
    await tester.pumpAndSettle();
    expect(find.text('Pan × 5 → Pan × 3'), findsOneWidget);
    await tester.runAsync(db.close);
  });
}
