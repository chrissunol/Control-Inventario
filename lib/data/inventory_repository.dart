import 'package:cafeteria_flutter/data/database_helper.dart';
import 'package:cafeteria_flutter/domain/inventory_math.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:cafeteria_flutter/models/entry.dart';
import 'package:cafeteria_flutter/models/close.dart';
import 'package:cafeteria_flutter/models/close_item.dart';
import 'package:sqflite/sqflite.dart';
import '../models/day_book.dart';
import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart' show listEquals;

typedef CountChange = ({
  String date,
  String name,
  int initial,
  int finalQty,
  int delta
});
typedef StockChange = ({int id, String name, int stock, int delta});
typedef EntryPreview = ({List<CountChange> counts, List<StockChange> stocks});

class InventoryRepository {
  InventoryRepository({DatabaseHelper? databaseHelper})
      : _dbHelper = databaseHelper ?? DatabaseHelper();

  final DatabaseHelper _dbHelper;
  final DateFormat _isoFormat = DateFormat('yyyy-MM-dd');

  String todayIso() => _isoFormat.format(DateTime.now());

  // --- Products ---
  Future<List<Product>> getAllProducts() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      'products',
      where: 'isActive = 1',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return List.generate(maps.length, (i) => Product.fromMap(maps[i]));
  }

  Future<List<Product>> getArchivedProducts() async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'products',
      where: 'isActive = 0',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return maps.map(Product.fromMap).toList();
  }

  Future<Product?> getProductById(int id) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps =
        await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    if (maps.isEmpty) return null;
    return Product.fromMap(maps.first);
  }

  Future<void> upsertProduct(Product product) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (product.id == null) {
        final id = await txn.insert('products', product.toMap());
        if (product.quantity > 0) {
          await _recordMovement(
            txn,
            productId: id,
            productName: product.name,
            delta: product.quantity,
            type: 'initial',
            note: 'Inventario inicial',
            timestamp: now,
          );
        }
        return;
      }

      final previousMaps = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [product.id],
        limit: 1,
      );
      if (previousMaps.isEmpty) {
        throw StateError('El producto ya no existe.');
      }
      final previous = Product.fromMap(previousMaps.first);
      final values = product.toMap()..remove('id');
      await txn.update(
        'products',
        values,
        where: 'id = ?',
        whereArgs: [product.id],
      );

      final delta = product.quantity - previous.quantity;
      if (delta != 0) {
        await _recordMovement(
          txn,
          productId: product.id!,
          productName: product.name,
          delta: delta,
          type: 'adjustment',
          note: 'Ajuste desde la ficha del producto',
          timestamp: now,
        );
        await _updateClosureForEntryChange(
          txn,
          todayIso(),
          product.id!,
          delta,
        );
      }
    });
  }

  Future<void> deleteProduct(int id) async {
    final db = await _dbHelper.database;
    await db.update(
      'products',
      {
        'isActive': 0,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restoreProduct(int id) async {
    final db = await _dbHelper.database;
    await db.update(
      'products',
      {
        'isActive': 1,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // --- Home Stats ---
  Future<double> getTotalInvestment() async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT SUM(quantity * costPrice) as total '
      'FROM products WHERE isActive = 1',
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0.0;
  }

  Future<int> getProductCount() async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM products WHERE isActive = 1',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<double> getAvgDailyProfit() async {
    final closes = await getAllCloses();
    return closes.isEmpty
        ? 0
        : closes.fold<double>(0, (s, c) => s + c.netProfit) / closes.length;
  }

  // --- Entries ---
  Future<List<Entry>> getAllEntries() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
          SELECT e.*, (SELECT COUNT(*) FROM entry_changes c WHERE c.entryId=e.id) AS revision
          FROM entries e ORDER BY e.timestamp DESC, e.id DESC
        ''');
    return List.generate(maps.length, (i) => Entry.fromMap(maps[i]));
  }

  Future<void> addEntries(Map<int, int> deltaByProductId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final dateStr = todayIso();

      for (var entry in deltaByProductId.entries) {
        final id = entry.key;
        final delta = entry.value;
        if (delta <= 0) continue;

        final productMaps = await txn.query('products',
            where: 'id = ?', whereArgs: [id], limit: 1);
        if (productMaps.isNotEmpty) {
          final p = Product.fromMap(productMaps.first);

          await txn.insert('entries', {
            'productId': id,
            'productName': p.name,
            'quantity': delta,
            'date': dateStr,
            'timestamp': now,
          });

          await txn.rawUpdate(
              'UPDATE products SET quantity = quantity + ?, updatedAt = ? WHERE id = ?',
              [delta, now, id]);

          await _recordMovement(
            txn,
            productId: id,
            productName: p.name,
            delta: delta,
            type: 'entry',
            note: 'Entrada de mercancía',
            timestamp: now,
          );

          await _updateClosureForEntryChange(txn, dateStr, id, delta);
        }
      }
    });
  }

  Future<List<Map<String, Object?>>> entryHistory(int id) async =>
      (await _dbHelper.database).query('entry_changes',
          where: 'entryId = ?', whereArgs: [id], orderBy: 'id DESC');

  Future<EntryPreview> previewEntry(
          Entry entry, int productId, int quantity) async =>
      _preview(await _dbHelper.database, entry, productId, quantity);

  Future<EntryPreview> _preview(
      DatabaseExecutor db, Entry entry, int productId, int quantity) async {
    if (quantity <= 0 || quantity > 999999) {
      throw StateError('Escribe una cantidad entre 1 y 999999.');
    }
    final deltas = {entry.productId: -entry.quantity};
    deltas[productId] = (deltas[productId] ?? 0) + quantity;
    final stocks = <StockChange>[];
    final counts = <CountChange>[];
    for (final MapEntry(key: id, value: delta) in deltas.entries) {
      if (delta == 0) continue;
      final products = await db
          .query('products', where: 'id = ? AND isActive = 1', whereArgs: [id]);
      if (products.isEmpty) {
        throw StateError('Restaura el producto archivado antes de editar.');
      }
      final p = Product.fromMap(products.single);
      if (p.quantity + delta < 0) {
        throw StateError('La corrección dejaría stock negativo en ${p.name}.');
      }
      stocks.add((id: id, name: p.name, stock: p.quantity, delta: delta));
      final rows = await db.query('close_items',
          where: 'productId = ? AND closeDate >= ?',
          whereArgs: [id, entry.date],
          orderBy: 'closeDate');
      for (final row in rows) {
        final item = CloseItem.fromMap(row);
        final date = row['closeDate'] as String;
        if (item.initialQty + delta < 0 || item.finalQty + delta < 0) {
          throw StateError(
              'El cierre del $date quedaría negativo para ${p.name}. Revisa ese conteo.');
        }
        counts.add((
          date: date,
          name: p.name,
          initial: item.initialQty,
          finalQty: item.finalQty,
          delta: delta
        ));
      }
    }
    if (stocks.isEmpty) throw StateError('La entrada no tiene cambios.');
    return (counts: counts, stocks: stocks);
  }

  Future<void> updateEntry(
      Entry entry, int productId, int quantity, EntryPreview preview) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final current = await _preview(txn, entry, productId, quantity);
      if (!listEquals(current.counts, preview.counts) ||
          !listEquals(current.stocks, preview.stocks)) {
        throw StateError('El inventario cambió. Vuelve a revisar la entrada.');
      }
      final name = current.stocks.last.name;
      final changed = await txn.update('entries',
          {'productId': productId, 'quantity': quantity, 'productName': name},
          where:
              'id = ? AND productId = ? AND quantity = ? AND timestamp = ? AND (SELECT COUNT(*) FROM entry_changes WHERE entryId = ?) = ?',
          whereArgs: [
            entry.id,
            entry.productId,
            entry.quantity,
            entry.timestamp,
            entry.id,
            entry.revision
          ]);
      if (changed != 1) {
        throw StateError('La entrada cambió. Actualiza el historial.');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final change in current.stocks) {
        await txn.update('products',
            {'quantity': change.stock + change.delta, 'updatedAt': now},
            where: 'id = ?', whereArgs: [change.id]);
        // Shift both counts equally to preserve recorded sales and profit.
        await txn.rawUpdate(
            'UPDATE close_items SET initialQty = initialQty + ?, finalQty = finalQty + ? WHERE productId = ? AND closeDate >= ?',
            [change.delta, change.delta, change.id, entry.date]);
        await _recordMovement(txn,
            productId: change.id,
            productName: change.name,
            delta: change.delta,
            type: 'entry_edit',
            timestamp: now,
            note: 'Corrección de entrada #${entry.id}');
      }
      await txn.insert('entry_changes', {
        'entryId': entry.id,
        'previousName': entry.productName,
        'previousQty': entry.quantity,
        'newName': name,
        'newQty': quantity,
        'changedAt': now
      });
    });
  }

  Future<void> deleteEntry(Entry entry) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final entryMaps = await txn.query(
        'entries',
        where: 'id = ?',
        whereArgs: [entry.id],
        limit: 1,
      );
      if (entryMaps.isEmpty) {
        throw StateError('La entrada ya no existe.');
      }
      final currentEntry = Entry.fromMap(entryMaps.first);
      final productMaps = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [currentEntry.productId],
        limit: 1,
      );
      if (productMaps.isEmpty) {
        throw StateError('No se encontró el producto asociado.');
      }
      final product = Product.fromMap(productMaps.first);
      if (product.quantity < currentEntry.quantity) {
        throw StateError(
          'No se puede eliminar la entrada porque dejaría el stock negativo.',
        );
      }
      await txn.rawUpdate(
          'UPDATE products SET quantity = quantity - ?, updatedAt = ? WHERE id = ?',
          [currentEntry.quantity, now, currentEntry.productId]);

      await _recordMovement(
        txn,
        productId: currentEntry.productId,
        productName: currentEntry.productName,
        delta: -currentEntry.quantity,
        type: 'entry_reversal',
        note: 'Eliminación de una entrada',
        timestamp: now,
      );

      await _updateClosureForEntryChange(txn, currentEntry.date,
          currentEntry.productId, -currentEntry.quantity);
      await txn
          .delete('entries', where: 'id = ?', whereArgs: [currentEntry.id]);
    });
  }

  Future<void> _updateClosureForEntryChange(
      Transaction txn, String date, int productId, int deltaQty) async {
    final closeMaps = await txn.query('closes',
        where: 'date = ?', whereArgs: [date], limit: 1);
    if (closeMaps.isEmpty) return;

    final itemMaps = await txn.query('close_items',
        where: 'closeDate = ? AND productId = ?', whereArgs: [date, productId]);
    if (itemMaps.isEmpty) return;

    final targetItem = CloseItem.fromMap(itemMaps.first);
    final newInitial = targetItem.initialQty + deltaQty;
    final newFinal = targetItem.finalQty + deltaQty;
    if (newInitial < 0 || newFinal < 0) {
      throw StateError('El ajuste dejaría negativo el conteo del cierre.');
    }

    await txn.update(
      'close_items',
      {'initialQty': newInitial, 'finalQty': newFinal},
      where: 'closeDate = ? AND productId = ?',
      whereArgs: [date, productId],
    );
  }

  // --- Closes ---
  Future<List<Close>> getAllCloses() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.rawQuery(
        'SELECT c.*, b.details FROM closes c LEFT JOIN day_books b ON b.date=c.date ORDER BY c.date DESC');
    return List.generate(maps.length, (i) => Close.fromMap(maps[i]));
  }

  Future<List<CloseItem>> getCloseItems(String date) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query('close_items',
        where: 'closeDate = ?',
        whereArgs: [date],
        orderBy: 'productName COLLATE NOCASE ASC');
    return List.generate(maps.length, (i) => CloseItem.fromMap(maps[i]));
  }

  Future<bool> closeExists(String date) async {
    final db = await _dbHelper.database;
    final maps = await db.query('closes',
        where: 'date = ?', whereArgs: [date], limit: 1);
    return maps.isNotEmpty;
  }

  Future<bool> productUsedInCloses(int productId) async {
    final db = await _dbHelper.database;
    final maps = await db.query('close_items',
        where: 'productId = ?', whereArgs: [productId], limit: 1);
    return maps.isNotEmpty;
  }

  Future<DayBook> readBook(String date) async =>
      _readBook(await _dbHelper.database, date);

  Future<DayBook> _readBook(DatabaseExecutor db, String date) async {
    final rows =
        await db.query('day_books', where: 'date = ?', whereArgs: [date]);
    return DayBook.decode(rows.firstOrNull?['details'] as String?);
  }

  Future<void> saveBook(String date, DayBook book) async {
    book.validate();
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final closed =
          (await txn.query('closes', where: 'date = ?', whereArgs: [date]))
              .isNotEmpty;
      if (closed) {
        await _applyBook(txn, date, book);
      } else {
        for (final id
            in book.lines.map((l) => l.productId).whereType<int>().toSet()) {
          final product = await txn.query('products',
              where: 'id = ? AND isActive = 1', whereArgs: [id]);
          if (product.isEmpty ||
              book.lost(id) > (product.single['quantity'] as int)) {
            throw StateError('La merma supera el inventario disponible.');
          }
        }
      }
      await txn.insert('day_books', {'date': date, 'details': book.encode()},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  // Physical counts already reflect waste. Changing its classification must
  // never subtract units from the product a second time.
  Future<void> _applyBook(Transaction txn, String date, DayBook book) async {
    final rows = await txn
        .query('close_items', where: 'closeDate = ?', whereArgs: [date]);
    final missing = book.lines.map((l) => l.productId).whereType<int>().toSet();
    int units = 0, sales = 0, gross = 0;
    for (final row in rows) {
      final item = CloseItem.fromMap(row);
      missing.remove(item.productId);
      final loss = book.lost(item.productId);
      final sold = item.initialQty - item.finalQty - loss;
      if (sold < 0 && loss > 0) {
        throw StateError('Revisa la merma y el conteo de ${item.productName}.');
      }
      final n = sold < 0 ? 0 : sold;
      final revenue = (n * item.salePrice * 100).round();
      final profit = (n * (item.salePrice - item.costPrice) * 100).round();
      units += n;
      sales += revenue;
      gross += profit;
      if (item.soldUnits != n) {
        await txn.update('close_items',
            {'soldUnits': n, 'revenue': revenue / 100, 'profit': profit / 100},
            where: 'closeDate = ? AND productId = ?',
            whereArgs: [date, item.productId]);
      }
    }
    if (missing.isNotEmpty) {
      throw StateError('Hay mermas de productos que no están en este cierre.');
    }
    if (book.electronic > sales) {
      throw StateError(
          'Los pagos sin efectivo superan las ventas. Revisa caja y conteos.');
    }
    await txn.update(
        'closes',
        {
          'totalSoldUnits': units,
          'totalRevenue': sales / 100,
          'totalProfit': gross / 100
        },
        where: 'date = ?',
        whereArgs: [date]);
  }

  Future<void> generateClose(
      String date, Map<int, int> finalQtyByProductId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final book = await _readBook(txn, date);
      final existing = await txn.query('closes',
          where: 'date = ?', whereArgs: [date], limit: 1);
      if (existing.isNotEmpty) {
        throw Exception('Ya existe un cierre para esta fecha.');
      }

      final productMaps = await txn.query('products', where: 'isActive = 1');
      final products = productMaps.map((m) => Product.fromMap(m)).toList();

      int totalSold = 0;
      double totalRevenue = 0.0;
      double totalProfit = 0.0;
      final now = DateTime.now().millisecondsSinceEpoch;

      await txn.insert('closes', {
        'date': date,
        'totalSoldUnits': 0,
        'totalRevenue': 0.0,
        'totalProfit': 0.0,
        'createdAt': now,
      });

      for (var p in products) {
        final initial = p.quantity;
        final finalQty =
            (finalQtyByProductId[p.id] ?? (initial - book.lost(p.id)))
                .clamp(0, 999999)
                .toInt();
        final sold = InventoryMath.soldUnits(
          initial: initial,
          finalQuantity: finalQty,
        );

        final revenue =
            InventoryMath.revenue(sold: sold, salePrice: p.salePrice);
        final profit = InventoryMath.profit(
          sold: sold,
          salePrice: p.salePrice,
          costPrice: p.costPrice,
        );

        totalSold += sold;
        totalRevenue += revenue;
        totalProfit += profit;

        await txn.insert('close_items', {
          'closeDate': date,
          'productId': p.id,
          'productName': p.name,
          'initialQty': initial,
          'finalQty': finalQty,
          'soldUnits': sold,
          'revenue': revenue,
          'profit': profit,
          'costPrice': p.costPrice,
          'salePrice': p.salePrice,
        });

        await txn.update('products', {'quantity': finalQty, 'updatedAt': now},
            where: 'id = ?', whereArgs: [p.id]);
      }

      await txn.update(
          'closes',
          {
            'totalSoldUnits': totalSold,
            'totalRevenue': totalRevenue,
            'totalProfit': totalProfit,
          },
          where: 'date = ?',
          whereArgs: [date]);
      if (book.electronic > 0 || book.lines.any((l) => l.productId != null)) {
        await _applyBook(txn, date, book);
      }
    });
  }

  Future<void> updateClose(
      String date, Map<int, int> finalQtyByProductId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final book = await _readBook(txn, date);
      final previousItemsMaps = await txn
          .query('close_items', where: 'closeDate = ?', whereArgs: [date]);
      final previousItems =
          previousItemsMaps.map((m) => CloseItem.fromMap(m)).toList();
      final previousProductIds =
          previousItems.map((item) => item.productId).toSet();

      final now = DateTime.now().millisecondsSinceEpoch;
      int totalSold = 0;
      double totalRevenue = 0.0;
      double totalProfit = 0.0;

      for (var old in previousItems) {
        final productMaps = await txn.query('products',
            where: 'id = ?', whereArgs: [old.productId], limit: 1);
        if (productMaps.isEmpty) continue;
        final p = Product.fromMap(productMaps.first);

        // An omitted product must keep its current quantity. Reusing the old
        // final count here would silently discard entries made after closing.
        final finalQty = (finalQtyByProductId[old.productId] ?? p.quantity)
            .clamp(0, 999999)
            .toInt();
        final sold = InventoryMath.soldUnits(
          initial: old.initialQty,
          finalQuantity: finalQty,
        );

        totalSold += sold;
        totalRevenue =
            InventoryMath.money(totalRevenue + (sold * old.salePrice));
        totalProfit = InventoryMath.money(
          totalProfit + (sold * (old.salePrice - old.costPrice)),
        );

        await txn.update(
            'close_items',
            {
              'finalQty': finalQty,
              'soldUnits': sold,
              'revenue':
                  InventoryMath.revenue(sold: sold, salePrice: old.salePrice),
              'profit': InventoryMath.profit(
                sold: sold,
                salePrice: old.salePrice,
                costPrice: old.costPrice,
              ),
            },
            where: 'closeDate = ? AND productId = ?',
            whereArgs: [date, old.productId]);

        await txn.update('products', {'quantity': finalQty, 'updatedAt': now},
            where: 'id = ?', whereArgs: [p.id]);
      }

      // Products created after the first close also belong to an updated
      // close; otherwise a count entered for them would be silently ignored.
      final activeProductMaps =
          await txn.query('products', where: 'isActive = 1');
      for (final productMap in activeProductMaps) {
        final product = Product.fromMap(productMap);
        if (previousProductIds.contains(product.id)) continue;

        final initial = product.quantity;
        final finalQty = (finalQtyByProductId[product.id] ??
                (initial - book.lost(product.id)))
            .clamp(0, 999999)
            .toInt();
        final sold = InventoryMath.soldUnits(
          initial: initial,
          finalQuantity: finalQty,
        );
        final revenue = InventoryMath.revenue(
          sold: sold,
          salePrice: product.salePrice,
        );
        final profit = InventoryMath.profit(
          sold: sold,
          salePrice: product.salePrice,
          costPrice: product.costPrice,
        );

        totalSold += sold;
        totalRevenue = InventoryMath.money(totalRevenue + revenue);
        totalProfit = InventoryMath.money(totalProfit + profit);

        await txn.insert('close_items', {
          'closeDate': date,
          'productId': product.id,
          'productName': product.name,
          'initialQty': initial,
          'finalQty': finalQty,
          'soldUnits': sold,
          'revenue': revenue,
          'profit': profit,
          'costPrice': product.costPrice,
          'salePrice': product.salePrice,
        });
        await txn.update('products', {'quantity': finalQty, 'updatedAt': now},
            where: 'id = ?', whereArgs: [product.id]);
      }

      await txn.update(
          'closes',
          {
            'totalSoldUnits': totalSold,
            'totalRevenue': totalRevenue,
            'totalProfit': totalProfit,
          },
          where: 'date = ?',
          whereArgs: [date]);
      if (book.electronic > 0 || book.lines.any((l) => l.productId != null)) {
        await _applyBook(txn, date, book);
      }
    });
  }

  Future<void> _recordMovement(
    DatabaseExecutor db, {
    required int productId,
    required String productName,
    required int delta,
    required String type,
    required int timestamp,
    String? note,
  }) async {
    await db.insert('inventory_movements', {
      'productId': productId,
      'productName': productName,
      'quantityDelta': delta,
      'type': type,
      'note': note,
      'timestamp': timestamp,
    });
  }
}
