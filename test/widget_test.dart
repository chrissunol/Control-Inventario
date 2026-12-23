import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:cafeteria_flutter/main.dart';

void main() {
  testWidgets('Inicio centrado y cambio reversible de tema', (tester) async {
    await tester.binding.setSurfaceSize(const Size(414, 896));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const FlowStockApp());
    final title = find.text('FlowStock');
    expect(tester.getCenter(title).dx, closeTo(207, 0.5));
    expect(tester.getCenter(find.text('POWERED BY SUNOL LABS')).dx,
        closeTo(207, 0.5));
    final toggle = tester.element(title).read<VoidCallback>();
    expect(Theme.of(tester.element(title)).brightness, Brightness.light);
    for (final brightness in [Brightness.dark, Brightness.light]) {
      toggle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(Theme.of(tester.element(title)).brightness, brightness);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
