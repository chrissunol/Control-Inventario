import 'day_book.dart';

class Close {
  final DayBook book;
  double get netProfit => book.net(totalProfit);
  final String date;
  final int totalSoldUnits;
  final double totalRevenue;
  final double totalProfit;
  final int createdAt;

  Close({
    this.book = const DayBook(),
    required this.date,
    required this.totalSoldUnits,
    required this.totalRevenue,
    required this.totalProfit,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'date': date,
      'totalSoldUnits': totalSoldUnits,
      'totalRevenue': totalRevenue,
      'totalProfit': totalProfit,
      'createdAt': createdAt,
    };
  }

  factory Close.fromMap(Map<String, dynamic> map) {
    return Close(
      book: DayBook.decode(map['details']),
      date: map['date'],
      totalSoldUnits: (map['totalSoldUnits'] as num).toInt(),
      totalRevenue: (map['totalRevenue'] as num).toDouble(),
      totalProfit: (map['totalProfit'] as num).toDouble(),
      createdAt: (map['createdAt'] as num).toInt(),
    );
  }
}
