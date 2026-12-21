// lib/forex/forex_math.dart
import 'dart:math' as math;
import '../markets.dart';
import 'forex_models.dart';

double fxSma(List<double> v, int period) {
  if (v.isEmpty) return 0;
  if (v.length < period) return v.last;
  double sum = 0;
  for (int i = v.length - period; i < v.length; i++) {
    sum += v[i];
  }
  return sum / period;
}

double fxEma(List<double> values, int period) {
  if (values.isEmpty || period <= 0) return 0;
  if (values.length < period) return values.last;
  double ema = values.take(period).reduce((a, b) => a + b) / period;
  final double k = 2 / (period + 1);
  for (int i = period; i < values.length; i++) {
    ema = (values[i] - ema) * k + ema;
  }
  return ema;
}

double fxRsi(List<double> prices, int period) {
  if (period <= 0 || prices.length < period + 1) return 50.0;
  double avgGain = 0, avgLoss = 0;
  for (int i = 1; i <= period; i++) {
    final change = prices[i] - prices[i - 1];
    if (change > 0) {
      avgGain += change;
    } else {
      avgLoss += -change;
    }
  }
  avgGain /= period;
  avgLoss /= period;
  for (int i = period + 1; i < prices.length; i++) {
    final change = prices[i] - prices[i - 1];
    final gain = change > 0 ? change : 0.0;
    final loss = change < 0 ? -change : 0.0;
    avgGain = ((avgGain * (period - 1)) + gain) / period;
    avgLoss = ((avgLoss * (period - 1)) + loss) / period;
  }
  if (avgLoss == 0) return avgGain == 0 ? 50.0 : 100.0;
  if (avgGain == 0) return 0.0;
  final rs = avgGain / avgLoss;
  return 100 - (100 / (1 + rs));
}

double fxMacd(List<double> closes) {
  if (closes.length < 35) return 0;
  return fxEma(closes, 12) - fxEma(closes, 26);
}

/// Average true range (simple average of the last [period] bars), in price units.
double fxAtr(List<double> highs, List<double> lows, List<double> closes, int period) {
  final int n = closes.length;
  if (n < period + 1 || highs.length != n || lows.length != n) return 0;
  double sum = 0;
  for (int i = n - period; i < n; i++) {
    final double tr = math.max(
      highs[i] - lows[i],
      math.max((highs[i] - closes[i - 1]).abs(), (lows[i] - closes[i - 1]).abs()),
    );
    sum += tr;
  }
  return sum / period;
}

String fxPattern(List<FxCandle> candles) {
  if (candles.length < 2) return 'Data kam hai';
  final c = candles.last;
  final double body = (c.close - c.open).abs();
  final double range = c.high - c.low;
  if (range == 0 || body < range * 0.1) return 'Doji (Indecision) ⚖️';
  final double lowerWick = math.min(c.open, c.close) - c.low;
  final double upperWick = c.high - math.max(c.open, c.close);
  if (lowerWick > body * 2 && upperWick < body * 0.5) return 'Hammer (Bullish) 🔨';
  if (upperWick > body * 2 && lowerWick < body * 0.5) return 'Shooting Star (Bearish) 🌠';
  final prev = candles[candles.length - 2];
  if (c.close > c.open && c.close > prev.close) return 'Green Momentum 🟢';
  if (c.close < c.open && c.close < prev.close) return 'Red Momentum 🔴';
  return 'Normal Candle ➖';
}

/// Win-rate (%) of old RSI extremes: RSI<35 -> price higher 3 bars later, RSI>65 -> lower.
/// Returns 0 when there are fewer than 5 old signals (not enough proof).
int fxBacktest(List<double> closes) {
  if (closes.length < 60) return 0;
  int total = 0, wins = 0;
  for (int i = 14; i < closes.length - 3; i++) {
    final r = fxRsi(closes.sublist(0, i + 1), 14);
    if (r < 35) {
      total++;
      if (closes[i + 3] > closes[i]) wins++;
    } else if (r > 65) {
      total++;
      if (closes[i + 3] < closes[i]) wins++;
    }
  }
  if (total < 5) return 0;
  return ((wins / total) * 100).round();
}

// ---------------- Forex market hours (UTC) ----------------

/// Forex trades 24h from Sunday ~22:00 UTC to Friday ~21:00 UTC.
bool forexOpenAt(DateTime utc) {
  final u = utc.toUtc();
  switch (u.weekday) {
    case DateTime.saturday:
      return false;
    case DateTime.sunday:
      return u.hour >= 22;
    case DateTime.friday:
      return u.hour < 21;
    default:
      return true;
  }
}

/// Friday 20:30 UTC onwards: positions must be closed before the weekend gap.
bool forexFridayCloseWindow(DateTime utc) {
  final u = utc.toUtc();
  return u.weekday == DateTime.friday && (u.hour > 20 || (u.hour == 20 && u.minute >= 30));
}

/// No new entries on Sunday, late Friday and during the daily rollover (21:00-23:00 UTC), when spreads are wide.
bool forexEntryTimeOk(DateTime utc) {
  final u = utc.toUtc();
  if (!forexOpenAt(u)) return false;
  if (u.weekday == DateTime.sunday) return false;
  if (u.weekday == DateTime.friday && u.hour >= 18) return false;
  if (u.hour >= 21 && u.hour < 23) return false;
  return true;
}

class FxSession {
  final String name;
  final bool open;
  final String istRange;
  const FxSession(this.name, this.open, this.istRange);
}

String _fmtMin(int m) {
  final int mm = ((m % 1440) + 1440) % 1440;
  final int h = mm ~/ 60;
  final int min = mm % 60;
  final int h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${min.toString().padLeft(2, '0')} ${h >= 12 ? 'PM' : 'AM'}';
}

/// Sydney, Tokyo, London and New York sessions (local 8/9:00 to 17/18:00) converted to IST.
List<FxSession> fxSessions(DateTime nowUtc) {
  final u = nowUtc.toUtc();
  final bool marketOpen = forexOpenAt(u);
  final int ukOff = kMarkets['UK']!.offsetMinutes(u);
  final int usOff = kMarkets['US']!.offsetMinutes(u);
  final int sydOff = (u.month >= 10 || u.month <= 3) ? 660 : 600; // approximate AEDT/AEST

  FxSession make(String name, int offsetMin, int startH, int endH) {
    final local = u.add(Duration(minutes: offsetMin));
    final int m = local.hour * 60 + local.minute;
    final bool open = marketOpen && m >= startH * 60 && m < endH * 60;
    final int istStart = startH * 60 - offsetMin + 330;
    final int istEnd = endH * 60 - offsetMin + 330;
    return FxSession(name, open, '${_fmtMin(istStart)} - ${_fmtMin(istEnd)} IST');
  }

  return [
    make('Sydney', sydOff, 8, 17),
    make('Tokyo', 540, 9, 18),
    make('London', ukOff, 8, 17),
    make('New York', usOff, 8, 17),
  ];
}

/// Entry filter: trade only when the pair's own sessions are active.
bool fxSessionOkFor(FxPair p, DateTime nowUtc) {
  final s = fxSessions(nowUtc);
  final bool sydney = s[0].open, tokyo = s[1].open, london = s[2].open, newYork = s[3].open;
  if (p.quote == 'INR' || p.base == 'INR') {
    final h = nowUtc.toUtc().hour;
    return h >= 4 && h < 11; // Indian business hours
  }
  if (london || newYork) return true;
  final String sym = p.symbol;
  final bool asia = sym.contains('JPY') || sym.contains('AUD') || sym.contains('NZD');
  return asia && (tokyo || sydney);
}
