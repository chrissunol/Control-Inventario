import 'dart:convert';
import 'dart:io';
import 'package:cafeteria_flutter/models/day_book.dart';
import 'dart:typed_data';

import 'package:cafeteria_flutter/data/database_helper.dart';
import 'package:cafeteria_flutter/data/backup_service.dart';
import 'package:cafeteria_flutter/data/inventory_repository.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  late DatabaseHelper databaseHelper;
  late InventoryRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    databaseHelper = DatabaseHelper.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    repository = InventoryRepository(databaseHelper: databaseHelper);
  });

  tearDown(() => databaseHelper.close());

  Future<Product> createProduct({
    String name = 'Café',
    int quantity = 10,
    double cost = 2,
    double sale = 5,
  }) async {
    await repository.upsertProduct(
      Product(
        name: name,
        costPrice: cost,
        salePrice: sale,
        quantity: quantity,
        minStock: 3,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    return (await repository.getAllProducts())
        .singleWhere((product) => product.name == name);
  }

  test('editing adjusts both products, preserves sales and survives backup',
      () async {
    final a = await createProduct();
    final b = await createProduct(name: 'Pan');
    await repository.addEntries({a.id!: 5});
    final entry = (await repository.getAllEntries()).single;
    await repository.generateClose(entry.date, {a.id!: 12, b.id!: 8});
    final preview = await repository.previewEntry(entry, b.id!, 4);
    expect(preview.counts, hasLength(2));
    await repository.updateEntry(entry, b.id!, 4, preview);
    expect((await repository.getProductById(a.id!))!.quantity, 7);
    expect((await repository.getProductById(b.id!))!.quantity, 12);
    final close = (await repository.getAllCloses()).single;
    expect(close.totalSoldUnits, 5);
    expect(close.totalRevenue, 25);
    final service = BackupService(databaseHelper: databaseHelper);
    await service.restoreBackup(await service.createBackup());
    final changed = (await repository.getAllEntries()).single;
    expect(changed.revision, 1);
    expect(changed.timestamp, entry.timestamp);
    expect(changed.productId, b.id);
    expect((await repository.entryHistory(entry.id!)).single['previousQty'], 5);
    final items = await repository.getCloseItems(entry.date);
    expect(items.singleWhere((i) => i.productId == a.id).finalQty, 7);
    expect(items.singleWhere((i) => i.productId == b.id).initialQty, 14);
  });

  test('rejects stale previews and counts that would become negative',
      () async {
    final p = await createProduct();
    await repository.addEntries({p.id!: 6});
    final e = (await repository.getAllEntries()).single;
    final preview = await repository.previewEntry(e, p.id!, 2);
    await repository.generateClose(e.date, {p.id!: 1});
    await repository.addEntries({p.id!: 5});
    await expectLater(
        repository.updateEntry(e, p.id!, 2, preview), throwsStateError);
    await expectLater(repository.previewEntry(e, p.id!, 0), throwsStateError);
    await expectLater(repository.previewEntry(e, p.id!, 6), throwsStateError);
    expect(await repository.entryHistory(e.id!), isEmpty);
    expect((await repository.getProductById(p.id!))!.quantity, 6);
  });

  test('a later count blocks an edit even if current stock is sufficient',
      () async {
    final p = await createProduct();
    await repository.addEntries({p.id!: 6});
    final e = (await repository.getAllEntries()).single;
    await repository.generateClose(e.date, {p.id!: 9});
    await repository.generateClose('2099-01-01', {p.id!: 1});
    await repository.addEntries({p.id!: 10});
    await expectLater(repository.previewEntry(e, p.id!, 2), throwsStateError);
    expect((await repository.getProductById(p.id!))!.quantity, 11);
    expect(await repository.entryHistory(e.id!), isEmpty);
  });

  test('separates sales from waste, tracks cash and preserves a restored close',
      () async {
    final p = await createProduct(quantity: 20);
    final date = repository.todayIso();
    final book =
        DayBook(opening: 1000, electronic: 1500, counted: 3100, lines: [
      DayLine(p.name, 400, productId: p.id, units: 2, reason: 'Rotura'),
      const DayLine('Taxi', 500, cash: true),
      const DayLine('Internet', 200),
    ]);
    await repository.saveBook(date, book);
    await repository.generateClose(date, {p.id!: 10});
    final c = (await repository.getAllCloses()).single;
    expect(c.totalSoldUnits, 8);
    expect(c.totalRevenue, 40);
    expect(c.totalProfit, 24);
    expect(c.netProfit, 13);
    expect(c.book.expected(4000), 3000);
    expect(c.book.difference(4000), 100);
    expect(await repository.getAvgDailyProfit(), 13);
    await repository.updateClose(date, {});
    final service = BackupService(databaseHelper: databaseHelper);
    await service.restoreBackup(await service.createBackup());
    expect((await repository.getAllCloses()).single.netProfit, 13);
    expect((await repository.getCloseItems(date)).single.soldUnits, 8);
    await repository.saveBook(date, const DayBook());
    expect((await repository.getAllCloses()).single.totalSoldUnits, 10);
    expect((await repository.getProductById(p.id!))!.quantity, 10);
  });

  test('uncounted losses are deducted once and an invalid count rolls back',
      () async {
    final p = await createProduct();
    final date = repository.todayIso();
    await repository.saveBook(
        date,
        DayBook(lines: [
          DayLine(p.name, 400, productId: p.id, units: 2, reason: 'Rotura')
        ]));
    await expectLater(
        repository.generateClose(date, {p.id!: 9}), throwsStateError);
    expect(await repository.getAllCloses(), isEmpty);
    expect((await repository.getProductById(p.id!))!.quantity, 10);
    await repository.generateClose(date, {});
    await repository.updateClose(date, {});
    expect((await repository.getProductById(p.id!))!.quantity, 8);
    expect((await repository.getAllCloses()).single.netProfit, -4);
    expect((await repository.getAllCloses()).single.totalSoldUnits, 0);
    await expectLater(
        repository.saveBook(date, const DayBook(electronic: 1500)),
        throwsStateError);
    expect((await repository.readBook(date)).waste, 400);
  });

  test('upgrading a v3 database keeps its closed days and allows expenses',
      () async {
    final dir = await Directory.systemTemp.createTemp('flowstock_v3_');
    final path = '${dir.path}/inventory.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, version) async {
              await db.execute(
                  'CREATE TABLE closes(date TEXT PRIMARY KEY,totalProfit REAL,totalSoldUnits INTEGER,totalRevenue REAL,createdAt INTEGER)');
              await db.execute(
                  'CREATE TABLE close_items(closeDate TEXT,productId INTEGER,productName TEXT,initialQty INTEGER,finalQty INTEGER,soldUnits INTEGER,revenue REAL,profit REAL,costPrice REAL,salePrice REAL)');
              await db
                  .execute("INSERT INTO closes VALUES ('2026-12-16',6,2,10,1)");
              await db.execute(
                  "INSERT INTO close_items VALUES ('2026-12-16',1,'Pan',5,3,2,10,6,2,5)");
            }));
    await old.close();
    final upgraded = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfi, databasePath: path);
    try {
      final r = InventoryRepository(databaseHelper: upgraded);
      expect((await r.getAllCloses()).single.netProfit, 6);
      await r.saveBook(
          '2026-12-16', const DayBook(lines: [DayLine('Taxi', 125)]));
      expect((await r.getAllCloses()).single.netProfit, 4.75);
    } finally {
      await upgraded.close();
      await dir.delete(recursive: true);
    }
  });

  test('updating a close preserves uncounted current inventory', () async {
    final product = await createProduct();
    final today = repository.todayIso();

    await repository.generateClose(today, {product.id!: 7});
    await repository.addEntries({product.id!: 5});

    final afterEntry = await repository.getProductById(product.id!);
    final afterEntryItem = (await repository.getCloseItems(today)).single;
    expect(afterEntry?.quantity, 12);
    expect(afterEntryItem.initialQty, 15);
    expect(afterEntryItem.finalQty, 12);
    expect(afterEntryItem.soldUnits, 3);

    await repository.updateClose(today, const {});

    final updated = await repository.getProductById(product.id!);
    final close = (await repository.getAllCloses()).single;
    expect(updated?.quantity, 12);
    expect(close.totalSoldUnits, 3);
    expect(close.totalRevenue, 15);
  });

  test('an entry after closing does not create fictitious sales', () async {
    final product = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {product.id!: 7});

    await repository.addEntries({product.id!: 5});

    final item = (await repository.getCloseItems(today)).single;
    final close = (await repository.getAllCloses()).single;
    expect(item.initialQty, 15);
    expect(item.finalQty, 12);
    expect(item.soldUnits, 3);
    expect(close.totalSoldUnits, 3);
    expect(close.totalRevenue, 15);
  });

  test('a stock adjustment after closing does not change sales', () async {
    final product = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {product.id!: 7});

    await repository.upsertProduct(
      Product(
        id: product.id,
        name: product.name,
        costPrice: product.costPrice,
        salePrice: product.salePrice,
        quantity: 9,
        minStock: product.minStock,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    final item = (await repository.getCloseItems(today)).single;
    expect(item.initialQty, 12);
    expect(item.finalQty, 9);
    expect(item.soldUnits, 3);
    expect((await repository.getAllCloses()).single.totalRevenue, 15);
  });

  test('a new product is included when updating an existing close', () async {
    final coffee = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {coffee.id!: 7});
    final tea = await createProduct(name: 'Té', quantity: 8);

    await repository.updateClose(today, {tea.id!: 6});

    final items = await repository.getCloseItems(today);
    final close = (await repository.getAllCloses()).single;
    expect(items, hasLength(2));
    expect(items.singleWhere((item) => item.productId == tea.id).soldUnits, 2);
    expect((await repository.getProductById(tea.id!))?.quantity, 6);
    expect(close.totalSoldUnits, 5);
    expect(close.totalRevenue, 25);
  });

  test('same-day entries remain separate and cannot be deleted twice',
      () async {
    final product = await createProduct();
    await repository.addEntries({product.id!: 2});
    await repository.addEntries({product.id!: 3});

    final entries = await repository.getAllEntries();
    expect(entries.map((entry) => entry.quantity), containsAll([2, 3]));
    expect(entries, hasLength(2));

    await repository.deleteEntry(entries.first);
    await expectLater(
      repository.deleteEntry(entries.first),
      throwsA(isA<StateError>()),
    );
    expect((await repository.getProductById(product.id!))?.quantity,
        15 - entries.first.quantity);
  });

  test('a close keeps the price snapshot when product prices change', () async {
    final product = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {product.id!: 7});

    await repository.upsertProduct(
      Product(
        id: product.id,
        name: product.name,
        costPrice: 10,
        salePrice: 20,
        quantity: 7,
        minStock: product.minStock,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await repository.updateClose(today, {product.id!: 6});

    final close = (await repository.getAllCloses()).single;
    expect(close.totalSoldUnits, 4);
    expect(close.totalRevenue, 20);
    expect(close.totalProfit, 12);
  });

  test('archiving a product preserves its close history', () async {
    final product = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {product.id!: 8});

    await repository.deleteProduct(product.id!);

    expect(await repository.getAllProducts(), isEmpty);
    expect(await repository.getArchivedProducts(), hasLength(1));
    expect(await repository.getProductCount(), 0);
    expect(await repository.getTotalInvestment(), 0);
    expect(await repository.getCloseItems(today), hasLength(1));
    expect((await repository.getProductById(product.id!))?.isActive, isFalse);
  });

  test('backup restores products and history atomically', () async {
    final product = await createProduct();
    final today = repository.todayIso();
    await repository.generateClose(today, {product.id!: 8});
    final backup =
        await BackupService(databaseHelper: databaseHelper).createBackup();

    await repository.deleteProduct(product.id!);
    await BackupService(databaseHelper: databaseHelper).restoreBackup(backup);

    expect(await repository.getAllProducts(), hasLength(1));
    expect(await repository.getCloseItems(today), hasLength(1));
    expect((await repository.getAllCloses()).single.totalSoldUnits, 2);
  });

  test('a failed restore leaves the current database untouched', () async {
    await createProduct();
    final service = BackupService(databaseHelper: databaseHelper);
    final payload = jsonDecode(utf8.decode(await service.createBackup()))
        as Map<String, dynamic>;
    payload['products'] = <Object?>[];

    await expectLater(
      service.restoreBackup(
        Uint8List.fromList(utf8.encode(jsonEncode(payload))),
      ),
      throwsA(anything),
    );

    expect(await repository.getAllProducts(), hasLength(1));
  });

  test('an entry cannot be removed if inventory would become negative',
      () async {
    final product = await createProduct();
    await repository.addEntries({product.id!: 5});
    final entry = (await repository.getAllEntries()).single;
    await repository.generateClose(repository.todayIso(), {product.id!: 2});

    await expectLater(
      repository.deleteEntry(entry),
      throwsA(isA<StateError>()),
    );
    expect((await repository.getProductById(product.id!))?.quantity, 2);
  });
}
