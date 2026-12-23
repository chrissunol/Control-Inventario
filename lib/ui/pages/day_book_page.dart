import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/day_book.dart';
import '../../providers/inventory_provider.dart';
import '../widgets/app_ui.dart';

final _currency = NumberFormat.currency(symbol: r'$', decimalDigits: 2);
String _money(int cents) => _currency.format(cents / 100);
String _input(int? cents) =>
    cents == null ? '' : (cents / 100).toStringAsFixed(2);
int? _parse(String text) {
  final s = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^[0-9]{1,9}([.][0-9]{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
}

class DaySummary extends StatelessWidget {
  final DayBook book;
  final int sales, gross;
  const DaySummary(
      {super.key,
      required this.book,
      required this.sales,
      required this.gross});
  @override
  Widget build(BuildContext context) {
    final diff = book.difference(sales);
    Widget amount(String label, int value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(_money(value),
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500))
        ]));
    return AppSurface(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          amount('Ventas', sales),
          amount('Ganancia bruta', gross),
          amount('Costo de mermas', book.waste),
          amount('Gastos', book.expenses),
          amount('Ganancia neta', gross - book.waste - book.expenses,
              bold: true),
          const Divider(height: 26),
          amount('Fondo inicial', book.opening),
          amount('Pagos sin efectivo', book.electronic),
          amount('Gastos de caja', book.cashExpenses),
          amount('Efectivo esperado', book.expected(sales), bold: true),
          if (diff == null)
            const Text('Caja pendiente de conteo')
          else ...[
            amount('Efectivo contado', book.counted!),
            amount(
                diff == 0
                    ? 'Caja cuadrada'
                    : diff < 0
                        ? 'Faltante'
                        : 'Sobrante',
                diff.abs(),
                bold: true),
          ],
        ]));
  }
}

typedef _Stock = ({
  int id,
  String name,
  int available,
  double cost,
  double price
});

class DayBookPage extends StatefulWidget {
  final String date;
  final Map<int, int> counts;
  const DayBookPage({super.key, required this.date, this.counts = const {}});
  @override
  State<DayBookPage> createState() => _DayBookPageState();
}

class _DayBookPageState extends State<DayBookPage> {
  final lines = <DayLine>[];
  final stock = <_Stock>[];
  String opening = '', electronic = '', counted = '';
  bool loading = true, busy = false, closed = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = context.read<InventoryProvider>();
    final book = provider.bookFor(widget.date);
    lines.addAll(book.lines);
    opening = book.opening == 0 ? '' : _input(book.opening);
    electronic = book.electronic == 0 ? '' : _input(book.electronic);
    counted = _input(book.counted);
    closed = provider.closes.any((c) => c.date == widget.date);
    try {
      if (closed) {
        final items = await provider.getCloseItems(widget.date);
        for (final i in items) {
          stock.add((
            id: i.productId,
            name: i.productName,
            available: i.initialQty - i.finalQty,
            cost: i.costPrice,
            price: i.salePrice
          ));
        }
      } else {
        for (final p in provider.products) {
          stock.add((
            id: p.id!,
            name: p.name,
            available: p.quantity - (widget.counts[p.id] ?? 0),
            cost: p.costPrice,
            price: p.salePrice
          ));
        }
      }
    } catch (_) {
      error = 'No se pudo leer el cierre. Vuelve a abrir esta pantalla.';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _add(bool waste) async {
    String concept = '', value = '', reason = 'Rotura';
    bool cash = true;
    _Stock? selected;
    final result = await showDialog<DayLine>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
              final p = selected;
              final maxQty = p == null
                  ? 0
                  : p.available -
                      lines
                          .where((l) => l.productId == p.id)
                          .fold<int>(0, (s, l) => s + l.units);
              final qty = int.tryParse(value) ?? 0;
              final cents = _parse(value) ?? 0;
              final valid = waste
                  ? p != null && qty > 0 && qty <= maxQty
                  : concept.trim().isNotEmpty && cents > 0;
              return AlertDialog(
                  scrollable: true,
                  title: Text(waste ? 'Registrar merma' : 'Registrar gasto'),
                  content: SizedBox(
                      width: 340,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (waste) ...[
                          DropdownButtonFormField<_Stock>(
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Producto'),
                              items: [
                                for (final item in stock)
                                  DropdownMenuItem(
                                      value: item,
                                      child: Text(item.name,
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: (v) => refresh(() => selected = v)),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                              initialValue: reason,
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Motivo'),
                              items: [
                                for (final r in [
                                  'Rotura',
                                  'Vencimiento',
                                  'Consumo interno',
                                  'Cortesía',
                                  'Otro'
                                ])
                                  DropdownMenuItem(value: r, child: Text(r))
                              ],
                              onChanged: (v) => refresh(() => reason = v!)),
                        ] else
                          TextField(
                              decoration: const InputDecoration(
                                  labelText: 'Concepto',
                                  hintText: 'Ej. Transporte'),
                              onChanged: (v) => refresh(() => concept = v)),
                        const SizedBox(height: 14),
                        TextField(
                            keyboardType: TextInputType.numberWithOptions(
                                decimal: !waste),
                            decoration: InputDecoration(
                                labelText: waste ? 'Unidades' : 'Importe',
                                helperText: waste && p != null
                                    ? 'Máximo según conteo: $maxQty'
                                    : null,
                                errorText: value.isNotEmpty &&
                                        (waste
                                            ? qty <= 0 ||
                                                (p != null && qty > maxQty)
                                            : cents <= 0)
                                    ? 'Revisa el valor'
                                    : null),
                            onChanged: (v) => refresh(() => value = v)),
                        if (!waste)
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: cash,
                              title: const Text('Pagado con dinero de caja'),
                              onChanged: (v) => refresh(() => cash = v)),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: !valid
                            ? null
                            : () => Navigator.pop(
                                ctx,
                                waste
                                    ? DayLine(
                                        p!.name, (p.cost * qty * 100).round(),
                                        productId: p.id,
                                        units: qty,
                                        reason: reason)
                                    : DayLine(concept.trim(), cents,
                                        cash: cash)),
                        child: const Text('Agregar'))
                  ]);
            }));
    if (result != null && mounted) setState(() => lines.add(result));
  }

  Future<void> _save(DayBook book) async {
    setState(() => busy = true);
    try {
      await context.read<InventoryProvider>().saveBook(widget.date, book);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is StateError
                ? e.message
                : 'No se pudieron guardar los datos.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = DayBook(
        lines: List.unmodifiable(lines),
        opening: _parse(opening) ?? 0,
        electronic: _parse(electronic) ?? 0,
        counted: _parse(counted));
    int sales = 0, gross = 0;
    for (final p in stock) {
      if (!closed && !widget.counts.containsKey(p.id)) continue;
      final sold = p.available - book.lost(p.id);
      if (sold > 0) {
        sales += (sold * p.price * 100).round();
        gross += (sold * (p.price - p.cost) * 100).round();
      }
    }
    final valid = [opening, electronic, counted]
            .every((v) => v.isEmpty || _parse(v) != null) &&
        (!closed || book.electronic <= sales);
    Widget field(String label, String value, ValueChanged<String> change) =>
        Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: TextFormField(
                key: ValueKey(label),
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                initialValue: value,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: label,
                    prefixText: r'$ ',
                    errorText: value.isNotEmpty && _parse(value) == null
                        ? 'Usa hasta dos decimales'
                        : null),
                onChanged: (s) => setState(() => change(s))));
    return Scaffold(
        appBar: AppBar(title: const Text('Gastos, mermas y caja')),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : error != null
                ? Center(child: Text(error!))
                : AbsorbPointer(
                    absorbing: busy,
                    child:
                        ListView(padding: const EdgeInsets.all(18), children: [
                      Text(
                          DateFormat('d MMMM yyyy', 'es')
                              .format(DateTime.parse(widget.date)),
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text(closed
                          ? 'Al guardar, las mermas se restan de las ventas del cierre sin cambiar el conteo físico.'
                          : 'Vista previa según el conteo actual. Guarda aquí y completa el cierre para actualizar inventario y reportes.'),
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () => _add(false),
                                icon: const Icon(Icons.add),
                                label: const Text('Gasto'))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed:
                                    stock.isEmpty ? null : () => _add(true),
                                icon: const Icon(Icons.add),
                                label: const Text('Merma')))
                      ]),
                      for (final l in lines)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(l.label),
                            subtitle: Text(l.productId == null
                                ? (l.cash ? 'Desde caja' : 'Fuera de caja')
                                : '${l.reason} · ${l.units} uds.'),
                            trailing:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(_money(l.cents)),
                              IconButton(
                                  tooltip: 'Quitar',
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () =>
                                      setState(() => lines.remove(l)))
                            ])),
                      const SizedBox(height: 20),
                      const AppSectionHeader(title: 'Cuadre de caja'),
                      const SizedBox(height: 16),
                      field('Fondo inicial', opening, (v) => opening = v),
                      field('Tarjetas y transferencias', electronic,
                          (v) => electronic = v),
                      field('Efectivo contado (opcional)', counted,
                          (v) => counted = v),
                      if (book.electronic > sales)
                        const Text(
                            'Los pagos sin efectivo superan las ventas. Revisa el conteo antes de cerrar.'),
                      DaySummary(book: book, sales: sales, gross: gross),
                      const SizedBox(height: 24),
                    ])),
        bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(14),
            child: FilledButton(
                onPressed: valid && !busy && !loading && error == null
                    ? () => _save(book)
                    : null,
                child: Text(closed
                    ? 'Actualizar resultados'
                    : 'Guardar datos del día'))));
  }
}
