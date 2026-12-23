import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cafeteria_flutter/models/product.dart';
import 'package:cafeteria_flutter/data/inventory_repository.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:cafeteria_flutter/models/entry.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/theme/app_theme.dart';
import 'package:cafeteria_flutter/ui/widgets/app_ui.dart';

class EntryHistoryPage extends StatefulWidget {
  const EntryHistoryPage({super.key});

  @override
  State<EntryHistoryPage> createState() => _EntryHistoryPageState();
}

class _EntryHistoryPageState extends State<EntryHistoryPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<InventoryProvider>().fetchEntries();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Historial de entradas')),
      body: Consumer<InventoryProvider>(
        builder: (context, provider, _) {
          if (provider.entries.isEmpty) {
            return const AppEmptyState(
              icon: Icons.history_rounded,
              title: 'Sin entradas registradas',
              message:
                  'Aquí aparecerán todas las entradas de mercancía que realices.',
            );
          }

          final totalUnits = provider.entries.fold<int>(
            0,
            (sum, entry) => sum + entry.quantity,
          );

          return RefreshIndicator(
            onRefresh: provider.fetchEntries,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
              children: [
                _HistorySummary(
                  movements: provider.entries.length,
                  units: totalUnits,
                ),
                const SizedBox(height: 24),
                const AppSectionHeader(title: 'Movimientos recientes'),
                const SizedBox(height: 12),
                ...provider.entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _EntryCard(
                      entry: entry,
                      onEdit: () => _openEntry(context, entry, false),
                      onHistory: () => _openEntry(context, entry, true),
                      onDelete: () => _confirmDelete(context, entry),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openEntry(
      BuildContext context, Entry entry, bool history) async {
    final provider = context.read<InventoryProvider>();
    try {
      if (history) {
        final changes = await provider.entryHistory(entry.id!);
        if (!context.mounted) return;
        await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('Historial de cambios'),
                  scrollable: true,
                  content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final c in changes) ...[
                          Text(
                              DateFormat('dd/MM/yyyy · HH:mm').format(
                                  DateTime.fromMillisecondsSinceEpoch(
                                      c['changedAt'] as int)),
                              style: Theme.of(ctx).textTheme.labelMedium),
                          Text(
                              "${c['previousName']} × ${c['previousQty']} → ${c['newName']} × ${c['newQty']}"),
                          const Divider(),
                        ],
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cerrar'))
                  ],
                ));
        return;
      }
      await provider.fetchProducts();
      if (!context.mounted) return;
      if (!provider.products.any((p) => p.id == entry.productId)) {
        throw StateError('Restaura el producto archivado antes de editar.');
      }
      final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _EditEntry(
              entry: entry, provider: provider, products: provider.products));
      if (saved == true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Entrada corregida e inventario actualizado.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is StateError
                ? e.message
                : 'No se pudo consultar la entrada.')));
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, Entry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar entrada'),
        content: Text(
          'Se restarán ${entry.quantity} unidades del stock actual de “${entry.productName}”.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      try {
        await context.read<InventoryProvider>().deleteEntry(entry);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Entrada eliminada y stock corregido.')),
        );
      } catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo eliminar la entrada: $error'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }
}

class _HistorySummary extends StatelessWidget {
  final int movements;
  final int units;

  const _HistorySummary({required this.movements, required this.units});

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      color: AppColors.graphite,
      border: const Border(),
      padding: const EdgeInsets.all(19),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.move_to_inbox_rounded,
              color: AppColors.amber,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: _DarkMetric(label: 'Movimientos', value: '$movements'),
          ),
          Container(width: 1, height: 36, color: Colors.white12),
          const SizedBox(width: 18),
          Expanded(
            child: _DarkMetric(label: 'Unidades', value: '$units'),
          ),
        ],
      ),
    );
  }
}

class _DarkMetric extends StatelessWidget {
  final String label;
  final String value;

  const _DarkMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }
}

class _EntryCard extends StatelessWidget {
  final Entry entry;
  final VoidCallback onDelete, onEdit, onHistory;

  const _EntryCard(
      {required this.entry,
      required this.onDelete,
      required this.onEdit,
      required this.onHistory});

  @override
  Widget build(BuildContext context) {
    final date = DateTime.fromMillisecondsSinceEpoch(entry.timestamp);
    final formatted = DateFormat('d MMM yyyy · h:mm a', 'es').format(date);

    return AppSurface(
      padding: const EdgeInsets.all(15),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: context.palette.successSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.add_rounded,
              color: AppColors.success,
              size: 23,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.productName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(formatted, style: Theme.of(context).textTheme.bodySmall),
                if (entry.revision > 0)
                  TextButton(
                      onPressed: onHistory,
                      style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact),
                      child: const Text('Modificado')),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '+${entry.quantity}',
                style: const TextStyle(
                  color: AppColors.success,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'unidades',
                style: TextStyle(
                  color: context.palette.textSecondary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          PopupMenuButton<String>(
            tooltip: 'Opciones de entrada',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) {
              if (action == 'edit') onEdit();
              if (action == 'history') onHistory();
              if (action == 'delete') onDelete();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Editar entrada')),
              if (entry.revision > 0)
                const PopupMenuItem(
                    value: 'history', child: Text('Historial de cambios')),
              const PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar entrada',
                      style: TextStyle(color: AppColors.danger))),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditEntry extends StatefulWidget {
  const _EditEntry(
      {required this.entry, required this.products, required this.provider});
  final Entry entry;
  final List<Product> products;
  final InventoryProvider provider;
  @override
  State<_EditEntry> createState() => _EditEntryState();
}

class _EditEntryState extends State<_EditEntry> {
  late final original =
      widget.products.firstWhere((p) => p.id == widget.entry.productId);
  late Product selected = original;
  late int qty = widget.entry.quantity;
  bool busy = false;
  String? error;

  Future<bool> _confirm(EntryPreview preview) async {
    final entry = widget.entry;
    final past =
        entry.date != DateFormat('yyyy-MM-dd', 'en').format(DateTime.now());
    if (!past && preview.counts.isEmpty) return true;
    return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  scrollable: true,
                  title: Text(preview.counts.isEmpty
                      ? 'Revisar entrada anterior'
                      : 'Revisar cierres'),
                  content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Entrada del ${entry.date} · ${entry.productName} × ${entry.quantity} → ${selected.name} × $qty'),
                        if (preview.counts.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                              'Cambiarán el stock esperado y el conteo final. Las ventas y ganancias se mantienen. Confirma solo si los nuevos conteos son correctos.'),
                          for (final c in preview.counts) ...[
                            const Divider(),
                            Text('${c.date} · ${c.name}',
                                style: Theme.of(ctx).textTheme.titleSmall),
                            Text(
                                'Esperado  ${c.initial} → ${c.initial + c.delta}'),
                            Text(
                                'Final  ${c.finalQty} → ${c.finalQty + c.delta}'),
                          ],
                        ] else
                          const Text(
                              'La corrección afectará al inventario actual.'),
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Confirmar corrección')),
                  ],
                )) ??
        false;
  }

  Future<void> _save() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final preview =
          await widget.provider.previewEntry(widget.entry, selected.id!, qty);
      if (!mounted) return;
      for (final s in preview.stocks) {
        if (s.stock !=
            widget.products.firstWhere((p) => p.id == s.id).quantity) {
          throw StateError(
              'El stock cambió. Cierra y vuelve a abrir la entrada.');
        }
      }
      if (!await _confirm(preview) || !mounted) return;
      await widget.provider
          .updateEntry(widget.entry, selected.id!, qty, preview);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is StateError
            ? e.message
            : 'No se pudo guardar. Revisa el historial.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final same = selected.id == original.id;
    final delta = (same ? qty : 0) - entry.quantity;
    final negative = original.quantity + delta < 0;
    final enabled = !busy && qty > 0 && !negative && (!same || delta != 0);
    Widget stock(Product p, int diff) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
            '${p.name} · ${p.quantity} → ${p.quantity + diff} (${diff > 0 ? '+' : ''}$diff)',
            style: Theme.of(context).textTheme.titleSmall));
    return PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('Editar entrada'),
          scrollable: true,
          content: SizedBox(
              width: 360,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Registro original · ${entry.productName} × ${entry.quantity}'),
                    const SizedBox(height: 18),
                    DropdownButtonFormField<Product>(
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Producto'),
                      items: [
                        for (final p in widget.products)
                          DropdownMenuItem(
                              value: p,
                              child:
                                  Text(p.name, overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: busy
                          ? null
                          : (p) => setState(() {
                                selected = p!;
                                error = null;
                              }),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      initialValue: qty.toString(),
                      enabled: !busy,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6)
                      ],
                      decoration: InputDecoration(
                          labelText: 'Cantidad corregida',
                          errorText:
                              qty <= 0 ? 'Ingresa al menos una unidad' : null),
                      onChanged: (value) => setState(() {
                        qty = int.tryParse(value) ?? 0;
                        error = null;
                      }),
                    ),
                    if (qty > 0) ...[
                      const SizedBox(height: 18),
                      const Text('Stock actual → nuevo stock'),
                      stock(original, delta),
                      if (!same) stock(selected, qty),
                    ],
                    if (negative || error != null)
                      Text(
                          negative
                              ? 'El stock no puede quedar negativo.'
                              : error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                  ])),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: enabled ? _save : null,
                child: Text(busy ? 'Revisando…' : 'Guardar cambios')),
          ],
        ));
  }
}
