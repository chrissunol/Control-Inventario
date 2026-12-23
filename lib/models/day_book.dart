import 'dart:convert';

class DayLine {
  final String label;
  final int cents;
  final bool cash;
  final int? productId;
  final int units;
  final String reason;
  const DayLine(this.label, this.cents,
      {this.cash = false, this.productId, this.units = 0, this.reason = ''});
  Map<String, dynamic> toMap() => {
        'label': label,
        'cents': cents,
        'cash': cash,
        'productId': productId,
        'units': units,
        'reason': reason
      };
  factory DayLine.fromMap(Map<String, dynamic> m) =>
      DayLine(m['label'], m['cents'],
          cash: m['cash'],
          productId: m['productId'],
          units: m['units'],
          reason: m['reason']);
}

class DayBook {
  final List<DayLine> lines;
  final int opening, electronic;
  final int? counted;
  const DayBook(
      {this.lines = const [],
      this.opening = 0,
      this.electronic = 0,
      this.counted});
  int get expenses =>
      lines.where((l) => l.productId == null).fold(0, (s, l) => s + l.cents);
  int get waste =>
      lines.where((l) => l.productId != null).fold(0, (s, l) => s + l.cents);
  int get cashExpenses =>
      lines.where((l) => l.cash).fold(0, (s, l) => s + l.cents);
  int lost(int? id) => lines
      .where((l) => id != null && l.productId == id)
      .fold(0, (s, l) => s + l.units);
  int expected(int sales) => opening + sales - electronic - cashExpenses;
  int? difference(int sales) =>
      counted == null ? null : counted! - expected(sales);
  double net(double gross) => ((gross * 100).round() - expenses - waste) / 100;

  void validate() {
    if (opening < 0 ||
        electronic < 0 ||
        (counted ?? 0) < 0 ||
        lines.any((l) =>
            l.label.trim().isEmpty ||
            l.cents < 0 ||
            (l.productId == null
                ? l.cents == 0 || l.units != 0
                : l.units <= 0 || l.cash || l.reason.trim().isEmpty))) {
      throw const FormatException(
          'Revisa los importes, cantidades y conceptos del día.');
    }
  }

  String encode() => jsonEncode({
        'opening': opening,
        'electronic': electronic,
        'counted': counted,
        'lines': lines.map((l) => l.toMap()).toList()
      });
  factory DayBook.decode(String? data) {
    if (data == null) return const DayBook();
    final m = jsonDecode(data);
    return DayBook(
        opening: m['opening'],
        electronic: m['electronic'],
        counted: m['counted'],
        lines: [for (final l in m['lines']) DayLine.fromMap(l)])
      ..validate();
  }
}
