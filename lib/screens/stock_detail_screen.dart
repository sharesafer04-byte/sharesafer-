// lib/screens/stock_detail_screen.dart
import 'package:flutter/material.dart';

class StockDetailScreen extends StatelessWidget {
  final Map<String, dynamic> stock;
  final Map<String, double>? holding;
  final DateTime? buyAt;
  final String flag;
  final String priceLabel;
  final bool marketOpen;
  final VoidCallback onBuy;
  final VoidCallback onSell;

  const StockDetailScreen({
    super.key,
    required this.stock,
    required this.holding,
    required this.buyAt,
    required this.flag,
    required this.priceLabel,
    required this.marketOpen,
    required this.onBuy,
    required this.onSell,
  });

  static const Color gold = Color(0xFFD4AF37);
  static const Color card = Color(0xFF1C212E);

  double _d(String k) => (stock[k] as num?)?.toDouble() ?? 0;

  // Same rules as the Assistant tab: (minDays, maxDays). (0,0) = exit zone.
  (int, int) _holdPlan(double rsi) {
    if (rsi < 30) return (5, 7);
    if (rsi < 50) return (3, 4);
    if (rsi < 70) return (1, 2);
    return (0, 0);
  }

  // Counts Mon-Fri days from buy day to today, inclusive. Buy day = Day 1.
  int _tradingDay(DateTime from, DateTime to) {
    var d = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    int n = 0;
    while (!d.isAfter(end)) {
      if (d.weekday <= 5) n++;
      d = d.add(const Duration(days: 1));
    }
    return n < 1 ? 1 : n;
  }

  // 1 = good, 0 = neutral, -1 = bad
  List<_Check> _checks() {
    final price = _d('price'), ma20 = _d('ma20'), e9 = _d('ema9'), e20 = _d('ema20'), e50 = _d('ema50');
    final rsi = _d('rsi'), wrsi = _d('weeklyRsi'), macd = _d('macd');
    final bt = (stock['backtestScore'] as num?)?.toInt() ?? 0;
    final pattern = stock['pattern']?.toString() ?? '';

    final up = price > ma20 && e9 > e20 && e20 > e50;
    final down = price < ma20 && e9 < e20;
    return [
      _Check('Daily trend', up ? 1 : (down ? -1 : 0), up ? 'Upar ka trend (price > MA20, EMA9 > EMA20 > EMA50)' : (down ? 'Neeche ka trend' : 'Trend saaf nahi (sideways)')),
      _Check('RSI ${rsi.toStringAsFixed(0)}', rsi < 30 ? 1 : (rsi > 70 ? -1 : 0), rsi < 30 ? 'Sasta zone (oversold)' : (rsi > 70 ? 'Mehenga zone (overbought)' : 'Normal zone')),
      _Check('Weekly RSI ${wrsi.toStringAsFixed(0)}', wrsi >= 50 ? 1 : -1, wrsi >= 50 ? 'Weekly momentum theek hai' : 'Weekly momentum kamzor hai'),
      _Check('MACD ${macd.toStringAsFixed(2)}', macd > 0 ? 1 : -1, macd > 0 ? 'Short-term momentum positive' : 'Short-term momentum negative'),
      _Check('Candle pattern', (pattern.contains('Hammer') || pattern.contains('Green')) ? 1 : ((pattern.contains('Shooting') || pattern.contains('Red')) ? -1 : 0), pattern),
      _Check('History test $bt%', bt == 0 ? 0 : (bt >= 50 ? 1 : -1), bt == 0 ? 'Test ke liye data kam hai' : 'Pehle ke RSI<30 signals ka win-rate (guarantee nahi)'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final name = stock['name']?.toString() ?? '';
    final price = _d('price');
    final rsi = _d('rsi');
    final checks = _checks();
    final enough = ((stock['dataPoints'] as num?)?.toInt() ?? 0) >= 50;
    final score = checks.fold<int>(0, (s, c) => s + c.value);

    String verdict;
    Color vColor;
    if (!enough) {
      verdict = '⚪ Data kam hai';
      vColor = Colors.grey;
    } else if (score >= 3) {
      verdict = '🟢 Trade ACCHA lag raha hai';
      vColor = Colors.green;
    } else if (score <= -2) {
      verdict = '🔴 Trade BURA lag raha hai';
      vColor = Colors.red;
    } else {
      verdict = '🟡 Mixed - wait karna behtar';
      vColor = Colors.orange;
    }

    final plan = _holdPlan(rsi);
    final h = holding;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        iconTheme: const IconThemeData(color: gold),
        title: Text('$flag $name', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        // Price + verdict
        _box(border: vColor, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(priceLabel, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(marketOpen ? 'Market Open 🟢' : 'Market Band 🔴 (price purana ho sakta hai)', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(height: 12),
          Text(verdict, style: TextStyle(color: vColor, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Score: ${score >= 0 ? '+' : ''}$score (${checks.where((c) => c.value > 0).length} accha, ${checks.where((c) => c.value < 0).length} bura)', style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ])),

        // Hold tracker
        if (h != null) _holdTracker(h, price, plan) else _noPosition(plan, enough && score >= 3),

        // Checklist
        _title('🔍 Kyun accha / bura?'),
        ...checks.map((c) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Text(c.value > 0 ? '✅' : (c.value < 0 ? '❌' : '➖'), style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(c.note, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                ])),
              ]),
            )),

        // Numbers
        _title('📊 Levels'),
        _box(child: Wrap(runSpacing: 10, children: [
          _kv('MA20', _d('ma20')), _kv('EMA 9', _d('ema9')), _kv('EMA 20', _d('ema20')), _kv('EMA 50', _d('ema50')),
        ])),

        // AI reason
        if ((stock['commandReason']?.toString() ?? '').isNotEmpty) ...[
          _title('🧠 Assistant ki raay'),
          _box(child: Text(stock['commandReason'].toString(), style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5))),
        ],

        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: ElevatedButton.icon(
            onPressed: h != null ? null : () { Navigator.pop(context); onBuy(); },
            icon: const Icon(Icons.shopping_cart, size: 18), label: const Text('BUY'),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
          )),
          const SizedBox(width: 10),
          Expanded(child: ElevatedButton.icon(
            onPressed: h == null ? null : () { Navigator.pop(context); onSell(); },
            icon: const Icon(Icons.sell, size: 18), label: const Text('SELL'),
            style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
          )),
        ]),
        const SizedBox(height: 12),
        const Text('Ye sirf demo / padhai ke liye hai. Signal ki koi guarantee nahi hoti.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 10)),
        const SizedBox(height: 20),
      ]),
    );
  }

  Widget _holdTracker(Map<String, double> h, double price, (int, int) plan) {
    final qty = h['qty'] ?? 0, avg = h['avg'] ?? 0, target = h['target'] ?? 0, sl = h['sl'] ?? 0;
    final pl = (price - avg) * qty;
    final plPct = avg > 0 ? ((price - avg) / avg) * 100 : 0.0;
    final plColor = pl >= 0 ? Colors.green : Colors.red;

    final DateTime now = DateTime.now();
    final int day = buyAt == null ? 0 : _tradingDay(buyAt!, now);
    final int minD = plan.$1, maxD = plan.$2;

    String dayText, leftText;
    Color dayColor = gold;
    if (buyAt == null) {
      dayText = 'Buy date available nahi';
      leftText = '';
    } else if (maxD == 0) {
      dayText = 'Aaj Din $day';
      leftText = '🔴 RSI bahut upar hai - exit zone. Position check karo.';
      dayColor = Colors.red;
    } else if (day < minD) {
      dayText = 'Aaj Din $day / plan $minD-$maxD din';
      leftText = 'Kam se kam ${minD - day} din aur hold karo, max ${maxD - day} din.';
    } else if (day <= maxD) {
      dayText = 'Aaj Din $day / plan $minD-$maxD din';
      leftText = day == maxD ? '⏳ Aakhri din - aaj exit review karo.' : 'Max ${maxD - day} din baaki.';
      dayColor = Colors.orange;
    } else {
      dayText = 'Aaj Din $day / plan $minD-$maxD din';
      leftText = '⚠️ Hold time poora ho gaya (${day - maxD} din upar). Exit review karo.';
      dayColor = Colors.red;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('⏱️ Tumhari Position'),
      _box(border: dayColor, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(dayText, style: TextStyle(color: dayColor, fontSize: 18, fontWeight: FontWeight.bold)),
        if (leftText.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(leftText, style: const TextStyle(color: Colors.white70, fontSize: 12))),
        if (buyAt != null && maxD > 0) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: List.generate(maxD, (i) {
            final n = i + 1;
            final bool isToday = n == day;
            final bool done = n < day;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isToday ? dayColor : (done ? Colors.green.withOpacity(0.25) : const Color(0xFF0B0E14)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isToday ? dayColor : Colors.grey.withOpacity(0.4)),
              ),
              child: Text('Din $n', style: TextStyle(color: isToday ? Colors.black : (done ? Colors.green : Colors.grey), fontSize: 11, fontWeight: FontWeight.bold)),
            );
          })),
        ],
        const Divider(color: Colors.grey, height: 24),
        if (buyAt != null) _row('Buy time', buyAt.toString().substring(0, 16)),
        _row('Qty / Avg', '${qty.toStringAsFixed(0)} @ ₹${avg.toStringAsFixed(2)}'),
        _row('P/L', '${pl >= 0 ? '+' : ''}₹${pl.toStringAsFixed(0)} (${plPct.toStringAsFixed(2)}%)', color: plColor),
        _row('Target', '₹${target.toStringAsFixed(2)}', color: Colors.green),
        _row('Trailing SL', '₹${sl.toStringAsFixed(2)}', color: Colors.red),
        const SizedBox(height: 4),
        const Text('Din Mon-Fri ginte hain (weekend nahi).', style: TextStyle(color: Colors.grey, fontSize: 10)),
      ])),
    ]);
  }

  Widget _noPosition(( int, int) plan, bool good) {
    final String text = plan.$2 == 0
        ? 'Abhi RSI bahut upar hai, naya buy mat karo.'
        : (good ? 'Agar ab buy karo to plan: ${plan.$1}-${plan.$2} din hold.' : 'Abhi buy ka clear signal nahi. Agar lo bhi, to plan: ${plan.$1}-${plan.$2} din hold.');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('⏱️ Hold Plan'),
      _box(child: Text('$text\nAbhi tumhare paas ye stock nahi hai.', style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5))),
    ]);
  }

  Widget _kv(String label, double v) => SizedBox(
        width: 140,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
          Text(v.toStringAsFixed(2), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        ]),
      );

  Widget _row(String l, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(l, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          Text(v, style: TextStyle(color: color ?? Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        ]),
      );

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: const TextStyle(color: gold, fontSize: 16, fontWeight: FontWeight.bold)),
      );

  Widget _box({required Widget child, Color? border}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12), border: Border.all(color: border ?? Colors.transparent, width: 2)),
        child: child,
      );
}

class _Check {
  final String title;
  final int value;
  final String note;
  _Check(this.title, this.value, this.note);
}
