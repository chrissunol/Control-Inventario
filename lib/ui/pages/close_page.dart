import 'dart:async';
import 'day_book_page.dart';
import 'package:cafeteria_flutter/models/close.dart';
import 'package:cafeteria_flutter/ui/pages/close_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/theme/app_theme.dart';
import 'package:cafeteria_flutter/ui/widgets/app_ui.dart';

class ClosePage extends StatefulWidget {
  const ClosePage({super.key, this.now = DateTime.now});

  final DateTime Function() now;

  @override
  State<ClosePage> createState() => _ClosePageState();
}

class _ClosePageState extends State<ClosePage> with WidgetsBindingObserver {
  final Map<int, int> _finals = {};
  final TextEditingController _searchCtrl = TextEditingController();
  String get _todayStr => DateFormat('yyyy-MM-dd', 'en').format(widget.now());
  late String _date;
  Timer? _midnight;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;
  String _searchQuery = '';
  int _formVersion = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _date = _todayStr;
    _scheduleMidnight();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final provider = context.read<InventoryProvider>();
    try {
      await Future.wait([provider.fetchProducts(), provider.fetchCloses()]);
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = widget.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), _refreshDay);
  }

  void _refreshDay() {
    _scheduleMidnight();
    final today = _todayStr;
    if (today != _date) {
      setState(() {
        _date = today;
        _loading = true;
        _clearForm();
      });
    }
    _load();
  }

  void _clearForm() {
    _finals.clear();
    _searchCtrl.clear();
    _searchQuery = '';
    _formVersion++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_failed) {
      return Scaffold(
          body: SafeArea(
              child: AppEmptyState(
        icon: Icons.error_outline_rounded,
        title: 'No se pudo consultar el cierre',
        message: 'Vuelve a intentar antes de guardar.',
        actionLabel: 'Reintentar',
        onAction: () {
          setState(() => _loading = true);
          _refreshDay();
        },
      )));
    }
    final date = _date;
    final close = context.select<InventoryProvider, Close?>(
      (provider) =>
          provider.closes.where((item) => item.date == date).firstOrNull,
    );
    final book = context.watch<InventoryProvider>().bookFor(date);
    final friendlyDate =
        DateFormat('d MMMM yyyy', 'es').format(DateTime.parse(date));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
              const AppPageHeader(
                title: 'Cierre diario',
                subtitle: 'Cuenta lo que quedó al finalizar el día',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: _CloseGuide(
                  date: friendlyDate,
                  close: close,
                  counted: _finals.length,
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.point_of_sale_rounded, size: 19),
                onPressed: _saving
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => DayBookPage(
                                date: date, counts: Map.of(_finals)))),
                label: Text(
                    'Gastos, mermas y caja${book.lines.isEmpty ? '' : ' · ${book.lines.length}'}'),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: AppSearchField(
                controller: _searchCtrl,
                hintText: 'Buscar producto para contar...',
                onChanged: (value) => setState(
                  () => _searchQuery = value.trim().toLowerCase(),
                ),
                onClear: () {
                  _searchCtrl.clear();
                  setState(() => _searchQuery = '');
                },
              ),
            ),
            Expanded(
              child: Consumer<InventoryProvider>(
                builder: (context, provider, _) {
                  final products = provider.products
                      .where((product) =>
                          product.name.toLowerCase().contains(_searchQuery))
                      .toList()
                    ..sort((a, b) => a.name.compareTo(b.name));

                  if (products.isEmpty) {
                    return AppEmptyState(
                      icon: Icons.fact_check_outlined,
                      title: _searchQuery.isEmpty
                          ? 'No hay productos para cerrar'
                          : 'No encontramos ese producto',
                      message: _searchQuery.isEmpty
                          ? 'Agrega productos al inventario antes de realizar un cierre diario.'
                          : 'Prueba buscando con otro nombre.',
                      actionLabel:
                          _searchQuery.isEmpty ? 'Ir a productos' : null,
                      onAction: _searchQuery.isEmpty
                          ? () => DefaultTabController.of(context).animateTo(1)
                          : null,
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
                    itemCount: products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final product = products[index];
                      final selected = _finals.containsKey(product.id);

                      return _CloseProductCard(
                        key: ValueKey('${product.id}-$_formVersion'),
                        name: product.name,
                        expected: product.quantity -
                            (close == null ? book.lost(product.id) : 0),
                        selected: selected,
                        finalQuantity:
                            product.id == null ? null : _finals[product.id!],
                        onChanged: (value) {
                          if (product.id == null) return;
                          setState(() {
                            if (value == null) {
                              _finals.remove(product.id);
                            } else {
                              _finals[product.id!] = value;
                            }
                          });
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomAction(
        label: _saving
            ? 'Guardando cierre…'
            : close == null
                ? 'Realizar cierre diario'
                : 'Actualizar cierre',
        icon: Icons.check_circle_outline_rounded,
        onPressed: _saving ? null : _doClose,
        helperText: _finals.isEmpty
            ? 'Sin conteo, solo se descuentan las mermas pendientes.'
            : '${_finals.length} productos contados manualmente',
      ),
    );
  }

  Future<void> _doClose() async {
    FocusScope.of(context).unfocus();
    final provider = context.read<InventoryProvider>();
    if (provider.products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agrega al menos un producto antes de cerrar.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }
    for (final entry in _finals.entries) {
      final matches = provider.products.where((item) => item.id == entry.key);
      if (matches.isEmpty) continue;
      final product = matches.first;
      final stock = product.quantity -
          (provider.closes.any((c) => c.date == _date)
              ? 0
              : provider.bookFor(_date).lost(product.id));
      if (entry.value > stock) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'La cantidad de “${product.name}” supera el stock disponible ($stock). Revisa las mermas y entradas.',
            ),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }
    }
    final date = _date;
    if (date != _todayStr) {
      _refreshDay();
      return;
    }
    final exists = provider.closes.any((item) => item.date == date);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(exists ? 'Actualizar cierre' : 'Confirmar cierre'),
        content: Text(
          exists
              ? 'Ya existe un cierre para hoy. Los datos ingresados reemplazarán el conteo anterior.'
              : 'Las ventas se calcularán comparando el stock esperado con las cantidades que contaste.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(exists ? 'Actualizar' : 'Hacer cierre'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    if (date != _todayStr || date != _date) {
      _refreshDay();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cambió el día. Revisa el nuevo conteo.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      if (exists) {
        await provider.updateClose(date, Map.of(_finals));
      } else {
        await provider.generateClose(date, Map.of(_finals));
      }

      if (!mounted) return;
      if (_date == date) setState(_clearForm);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            exists
                ? 'Cierre actualizado correctamente.'
                : 'Cierre completado correctamente.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo completar el cierre: $error'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _CloseGuide extends StatelessWidget {
  final String date;
  final int counted;

  final Close? close;

  const _CloseGuide(
      {required this.date, required this.counted, required this.close});

  @override
  Widget build(BuildContext context) {
    final saved = close;
    final editing = counted > 0;
    final time = saved == null
        ? null
        : DateFormat('HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch(saved.createdAt),
          );
    return AppSurface(
      color: AppColors.graphite,
      border: const Border(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.calendar_today_outlined,
                color: AppColors.amber, size: 18),
            const SizedBox(width: 9),
            Expanded(
                child: Text(date,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800))),
            const SizedBox(width: 6),
            AppStatusPill(
              label: editing
                  ? 'En progreso'
                  : saved == null
                      ? 'Pendiente'
                      : 'Completado',
              color: AppColors.graphite,
              backgroundColor: editing
                  ? const Color(0xFF91C9FF)
                  : saved == null
                      ? AppColors.amber
                      : const Color(0xFF83E1AF),
            ),
          ]),
          if (editing || saved == null) ...[
            const SizedBox(height: 8),
            Text(
                editing
                    ? (counted == 1
                        ? '1 producto contado'
                        : '$counted productos contados')
                    : 'Escribe únicamente las cantidades que verificaste.',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
          if (saved != null)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text('Cierre a las $time',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13)),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.amber),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => CloseDetailPage(date: saved.date),
                  )),
                  child: const Text('Ver resumen'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CloseProductCard extends StatelessWidget {
  final String name;
  final int expected;
  final bool selected;
  final int? finalQuantity;
  final ValueChanged<int?> onChanged;

  const _CloseProductCard({
    super.key,
    required this.name,
    required this.expected,
    required this.selected,
    required this.finalQuantity,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final sold = finalQuantity == null
        ? 0
        : (expected - finalQuantity!).clamp(0, expected);

    return AppSurface(
      border: Border.all(
        color: selected ? AppColors.amber : context.palette.border,
        width: selected ? 1.4 : 1,
      ),
      padding: const EdgeInsets.all(15),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: selected
                  ? context.palette.amberSoft
                  : context.palette.background,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              selected ? Icons.fact_check_rounded : Icons.inventory_2_outlined,
              color: selected
                  ? context.palette.accentInk
                  : context.palette.textSecondary,
              size: 21,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  selected
                      ? 'Esperado: $expected · Vendido: $sold'
                      : 'Cantidad esperada: $expected',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 84,
            child: TextFormField(
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              initialValue: finalQuantity?.toString(),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.center,
              onChanged: (value) {
                final clean = value.trim();
                onChanged(clean.isEmpty ? null : int.tryParse(clean));
              },
              decoration: InputDecoration(
                hintText: '$expected',
                labelText: 'Quedan',
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
