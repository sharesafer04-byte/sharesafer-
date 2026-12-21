// lib/forex/forex_detail_screen.dart
import 'package:flutter/material.dart';
import 'forex_math.dart';
import 'forex_models.dart';

class ForexDetailScreen extends StatelessWidget {
  final FxPair pair;
  final FxPosition? position;
  final double pnlUsd;
  final double pips;
  final bool marketOpen;
  final int maxHoldHours;
  final VoidCallback onBuy;
  final VoidCallback onSell;
  final VoidCallback onClose;

  const ForexDetailScreen({
    super.key,
    required this.pair,
    required this.position,
    required this.pnlUsd,
    required this.pips,
    required this.marketOpen,
    required this.maxHoldHours,
    required this.onBuy,
    required this.onSell,
    required this.onClose,
  });

  static const Color gold = Color(0xFFD4AF37);
  static const Color card = Color(0xFF1C212E);

  // +1 = BUY side, -1 = SELL side, 0 = neutral
  List<_Check> _checks() {
    final p = pair;
    final bool up = p.price > p.ma20 && p.ema9 > p.ema20 && p.ema20 > p.ema50;
    final bool down = p.price < p.ma20 && p.ema9 < p.ema20 && p.ema20 < p.ema50;
    int m15 = 0;
    String m15Note = '15 minute data kam hai';
    if (p.m15Closes.length >= 30) {
      final e9 = fxEma(p.m15Closes, 9), e21 = fxEma(p.m15Closes, 21);
      final last = p.m15Closes.last;
      if (e9 > e21 && last > e21) {
        m15 = 1;
        m15Note = 'Short-term (15m) upar ja raha hai';
      } else if (e9 < e21 && last < e21) {
        m15 = -1;
        m15Note = 'Short-term (15m) neeche ja raha hai';
      } else {
        m15Note = 'Short-term (15m) mixed hai';
      }
    }
    final pat = p.pattern;
    return [
      _Check('Daily trend', up ? 1 : (down ? -1 : 0), up ? 'Upar ka trend (price > MA20, EMA9 > EMA20 > EMA50)' : (down ? 'Neeche ka trend (price < MA20, EMA9 < EMA20 < EMA50)' : 'Trend saaf nahi (sideways)')),
      _Check('RSI ${p.rsi.toStringAsFixed(0)}', (p.rsi >= 50 && p.rsi < 70) ? 1 : ((p.rsi <= 50 && p.rsi > 30) ? -1 : 0), p.rsi >= 70 ? 'Overbought - ulta palatne ka risk' : (p.rsi <= 30 ? 'Oversold - ulta palatne ka risk' : (p.rsi >= 50 ? 'Buyers ka momentum' : 'Sellers ka momentum'))),
      _Check('Weekly RSI ${p.weeklyRsi.toStringAsFixed(0)}', p.weeklyRsi >= 50 ? 1 : -1, p.weeklyRsi >= 50 ? 'Weekly momentum upar' : 'Weekly momentum neeche'),
      _Check('MACD ${p.macd.toStringAsFixed(5)}', p.macd > 0 ? 1 : -1, p.macd > 0 ? 'Short-term momentum positive' : 'Short-term momentum negative'),
      _Check('Candle pattern', (pat.contains('Hammer') || pat.contains('Green')) ? 1 : ((pat.contains('Shooting') || pat.contains('Red')) ? -1 : 0), pat),
      _Check('15 min momentum', m15, m15Note),
    ];
  }

  String _dur(int ms) {
    final int mins = ms ~/ 60000;
    final int d = mins ~/ 1440;
    final int h = (mins % 1440) ~/ 60;
    final int m = mins % 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final p = pair;
    final checks = _checks();
    final enough = p.dataPoints >= 50;
    final int score = checks.fold<int>(0, (s, c) => s + c.value);
    final pos = position;

    String verdict;
    Color vColor;
    if (!enough) {
      verdict = '⚪ Data kam hai';
      vColor = Colors.grey;
    } else if (score >= 3) {
      verdict = '🟢 BUY side accha lag raha hai';
      vColor = Colors.green;
    } else if (score <= -3) {
      verdict = '🔴 SELL side accha lag raha hai';
      vColor = Colors.red;
    } else {
      verdict = '🟡 Mixed - wait karna behtar';
      vColor = Colors.orange;
    }

    final double atr = fxAtr(p.m15Highs, p.m15Lows, p.m15Closes, 14);
    final double atrPips = p.pip > 0 ? atr / p.pip : 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        iconTheme: const IconThemeData(color: gold),
        title: Text('💱 ${p.name}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _box(
          border: vColor,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.fmt(p.price), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('${p.changePct >= 0 ? '+' : ''}${p.changePct.toStringAsFixed(2)}% aaj  •  ${marketOpen ? 'Forex Open 🟢' : 'Forex Band 🔴 (price purana ho sakta hai)'}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            const SizedBox(height: 12),
            Text(verdict, style: TextStyle(color: vColor, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Score: ${score >= 0 ? '+' : ''}$score  (🟢 ${checks.where((c) => c.value > 0).length} BUY side, 🔴 ${checks.where((c) => c.value < 0).length} SELL side)', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
        ),
        if (pos != null) _holdTracker(pos) else _plan(),
        _title('🔍 Kyun? (Checklist)'),
        const Text('🟢 = BUY ki taraf   🔴 = SELL ki taraf   ➖ = clear nahi', style: TextStyle(color: Colors.grey, fontSize: 11)),
        const SizedBox(height: 8),
        ...checks.map((c) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Text(c.value > 0 ? '🟢' : (c.value < 0 ? '🔴' : '➖'), style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                    Text(c.note, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                  ]),
                ),
              ]),
            )),
        _title('📊 Levels'),
        _box(
          child: Wrap(runSpacing: 10, children: [
            _kv('MA20', p.fmt(p.ma20)),
            _kv('EMA 9', p.fmt(p.ema9)),
            _kv('EMA 20', p.fmt(p.ema20)),
            _kv('EMA 50', p.fmt(p.ema50)),
            _kv('Volatility (15m ATR)', '${atrPips.toStringAsFixed(1)} pips'),
            _kv('History test', p.backtestScore == 0 ? 'data kam' : '${p.backtestScore}%'),
          ]),
        ),
        if (p.reason.isNotEmpty) ...[
          _title('🧠 Assistant ki raay'),
          _box(child: Text(p.reason, style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5))),
        ],
        const SizedBox(height: 14),
        if (pos != null)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onClose();
              },
              icon: const Icon(Icons.close),
              label: const Text('POSITION CLOSE KARO'),
              style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
          )
        else
          Row(children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: marketOpen
                    ? () {
                        Navigator.pop(context);
                        onBuy();
                      }
                    : null,
                icon: const Icon(Icons.trending_up, size: 18),
                label: const Text('BUY'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: marketOpen
                    ? () {
                        Navigator.pop(context);
                        onSell();
                      }
                    : null,
                icon: const Icon(Icons.trending_down, size: 18),
                label: const Text('SELL'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ),
          ]),
        const SizedBox(height: 12),
        const Text('Ye sirf demo / padhai ke liye hai. Signal ki koi guarantee nahi hoti.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 10)),
        const SizedBox(height: 20),
      ]),
    );
  }

  Widget _holdTracker(FxPosition pos) {
    final DateTime open = DateTime.fromMillisecondsSinceEpoch(pos.openMs);
    final DateTime now = DateTime.now();
    final int day = DateTime(now.year, now.month, now.day).difference(DateTime(open.year, open.month, open.day)).inDays + 1;
    final int maxDays = (maxHoldHours / 24).ceil();
    final int heldMs = now.millisecondsSinceEpoch - pos.openMs;
    final double heldHours = heldMs / 3600000;
    final Color sideColor = pos.dir == 1 ? Colors.green : Colors.redAccent;
    final Color plColor = pnlUsd >= 0 ? Colors.green : Colors.red;
    final bool locked = pos.dir * (pos.sl - pos.entry) > 0;
    final double toSl = ((pos.dir == 1 ? pair.price - pos.sl : pos.sl - pair.price) / pair.pip);
    final double toTp = ((pos.dir == 1 ? pos.tp - pair.price : pair.price - pos.tp) / pair.pip);

    String leftText;
    Color dayColor = gold;
    if (!pos.auto) {
      leftText = 'Manual trade: SL / Target hit hone par ya weekend se pehle band hoga.';
    } else if (heldHours >= maxHoldHours) {
      leftText = '⚠️ Max hold time poora ho gaya - auto close hone wala hai.';
      dayColor = Colors.red;
    } else {
      final double left = maxHoldHours - heldHours;
      leftText = 'Auto-close mein max ${left.toStringAsFixed(0)} ghante baaki (limit $maxHoldHours ghante).';
      if (left < 6) dayColor = Colors.orange;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('⏱️ Tumhari Position'),
      _box(
        border: dayColor,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: sideColor.withOpacity(0.2), borderRadius: BorderRadius.circular(8), border: Border.all(color: sideColor)),
              child: Text(pos.side, style: TextStyle(color: sideColor, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
            Text(pos.auto ? '🤖 Auto trade' : '✋ Manual trade', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          Text('Aaj Din $day / max $maxDays din', style: TextStyle(color: dayColor, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Hold time: ${_dur(heldMs)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 4),
          Text(leftText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: List.generate(maxDays, (i) {
            final int n = i + 1;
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
          const Divider(color: Colors.grey, height: 24),
          _row('Opened', open.toString().substring(0, 16)),
          _row('Size', '${pos.units.toStringAsFixed(0)} units (${(pos.units / 100000).toStringAsFixed(2)} lot)'),
          _row('Entry', pair.fmt(pos.entry)),
          _row('Ab ka price', pair.fmt(pair.price)),
          _row('P/L', '${pnlUsd >= 0 ? '+' : '-'}\$${pnlUsd.abs().toStringAsFixed(2)}  (${pips >= 0 ? '+' : ''}${pips.toStringAsFixed(1)} pips)', color: plColor),
          _row(locked ? 'Stop Loss (profit locked 🔒)' : 'Stop Loss', pair.fmt(pos.sl), color: Colors.red),
          _row('Target', pair.fmt(pos.tp), color: Colors.green),
          _row('SL tak', '${toSl.toStringAsFixed(1)} pips door'),
          _row('Target tak', '${toTp.toStringAsFixed(1)} pips door'),
        ]),
      ),
    ]);
  }

  Widget _plan() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('⏱️ Hold Plan'),
      _box(
        child: Text(
          'Abhi tumhari is pair mein position nahi hai.\n\nAuto trade lagega to ye intraday hoga: aam taur par 2-24 ghante, maximum $maxHoldHours ghante (${(maxHoldHours / 24).ceil()} din). Weekend se pehle (Friday 20:30 UTC) sab position band ho jaati hain.',
          style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
        ),
      ),
    ]);
  }

  Widget _kv(String label, String value) => SizedBox(
        width: 150,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
          Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        ]),
      );

  Widget _row(String l, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(l, style: const TextStyle(color: Colors.grey, fontSize: 12))),
          const SizedBox(width: 8),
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
