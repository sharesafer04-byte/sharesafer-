// lib/markets.dart
// Market definitions: India, USA, UK, Germany, Japan.
// Holidays are NOT listed here; main.dart detects them through its "stale data" check.

class MarketSession {
  final int start; // local minutes from midnight
  final int end;
  const MarketSession(this.start, this.end);
}

// ---------- DST helpers ----------
int _nthSunday(int y, int m, int n) {
  final wd = DateTime.utc(y, m, 1).weekday; // Mon=1 .. Sun=7
  return 1 + (7 - wd) % 7 + 7 * (n - 1);
}

int _lastSunday(int y, int m) {
  final last = DateTime.utc(y, m + 1, 0).day;
  final wd = DateTime.utc(y, m, last).weekday;
  return last - (wd % 7);
}

bool _usDst(DateTime u) {
  final y = u.year;
  final start = DateTime.utc(y, 3, _nthSunday(y, 3, 2), 7); // 2:00 EST
  final end = DateTime.utc(y, 11, _nthSunday(y, 11, 1), 6); // 2:00 EDT
  return !u.isBefore(start) && u.isBefore(end);
}

bool _euDst(DateTime u) {
  final y = u.year;
  final start = DateTime.utc(y, 3, _lastSunday(y, 3), 1);
  final end = DateTime.utc(y, 10, _lastSunday(y, 10), 1);
  return !u.isBefore(start) && u.isBefore(end);
}

int _inOffset(DateTime u) => 330;
int _usOffset(DateTime u) => _usDst(u) ? -240 : -300;
int _ukOffset(DateTime u) => _euDst(u) ? 60 : 0;
int _deOffset(DateTime u) => _euDst(u) ? 120 : 60;
int _jpOffset(DateTime u) => 540;

String _two(int n) => n.toString().padLeft(2, '0');

String _hm12(DateTime istClock) {
  final h = istClock.hour;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${_two(istClock.minute)} ${h >= 12 ? 'PM' : 'AM'}';
}

class Market {
  final String code;
  final String name;
  final String shortName;
  final String flag;
  final String benchmark;
  final List<MarketSession> sessions;
  final int Function(DateTime utc) offsetMinutes;

  Market({
    required this.code,
    required this.name,
    required this.shortName,
    required this.flag,
    required this.benchmark,
    required this.sessions,
    required this.offsetMinutes,
  });

  DateTime _local(DateTime utc) {
    final u = utc.toUtc();
    return u.add(Duration(minutes: offsetMinutes(u)));
  }

  DateTime _utcFor(DateTime localDay, int minutes) {
    final localAsUtc = DateTime.utc(localDay.year, localDay.month, localDay.day, 0, minutes);
    final guess = localAsUtc.subtract(Duration(minutes: offsetMinutes(localAsUtc)));
    return localAsUtc.subtract(Duration(minutes: offsetMinutes(guess)));
  }

  bool isOpenAt(DateTime utc) {
    final l = _local(utc);
    if (l.weekday > 5) return false;
    final m = l.hour * 60 + l.minute;
    return sessions.any((s) => m >= s.start && m < s.end);
  }

  /// New entries: not in the first 15 minutes and not in the last 30 minutes of the day.
  bool entryWindowAt(DateTime utc) {
    if (!isOpenAt(utc)) return false;
    final l = _local(utc);
    final m = l.hour * 60 + l.minute;
    return m >= sessions.first.start + 15 && m < sessions.last.end - 30;
  }

  DateTime? nextOpenUtc(DateTime nowUtc) {
    final now = nowUtc.toUtc();
    final l = _local(now);
    for (int d = 0; d <= 8; d++) {
      final day = DateTime.utc(l.year, l.month, l.day + d);
      if (day.weekday > 5) continue;
      for (final s in sessions) {
        final t = _utcFor(day, s.start);
        if (t.isAfter(now)) return t;
      }
    }
    return null;
  }

  /// e.g. "7:00 PM - 1:30 AM IST"
  String hoursInIst(DateTime nowUtc) {
    final l = _local(nowUtc);
    final day = DateTime.utc(l.year, l.month, l.day);
    final s = _utcFor(day, sessions.first.start).add(const Duration(minutes: 330));
    final e = _utcFor(day, sessions.last.end).add(const Duration(minutes: 330));
    return '${_hm12(s)} - ${_hm12(e)} IST';
  }
}

final Map<String, Market> kMarkets = {
  'IN': Market(
    code: 'IN', name: 'India (NSE)', shortName: 'NSE', flag: '🇮🇳', benchmark: '^NSEI',
    sessions: const [MarketSession(9 * 60 + 15, 15 * 60 + 30)], offsetMinutes: _inOffset,
  ),
  'US': Market(
    code: 'US', name: 'USA (NYSE/NASDAQ)', shortName: 'USA', flag: '🇺🇸', benchmark: '^GSPC',
    sessions: const [MarketSession(9 * 60 + 30, 16 * 60)], offsetMinutes: _usOffset,
  ),
  'UK': Market(
    code: 'UK', name: 'UK (London)', shortName: 'UK', flag: '🇬🇧', benchmark: '^FTSE',
    sessions: const [MarketSession(8 * 60, 16 * 60 + 30)], offsetMinutes: _ukOffset,
  ),
  'DE': Market(
    code: 'DE', name: 'Germany (Xetra)', shortName: 'DE', flag: '🇩🇪', benchmark: '^GDAXI',
    sessions: const [MarketSession(9 * 60, 17 * 60 + 30)], offsetMinutes: _deOffset,
  ),
  'JP': Market(
    code: 'JP', name: 'Japan (Tokyo)', shortName: 'JP', flag: '🇯🇵', benchmark: '^N225',
    sessions: const [MarketSession(9 * 60, 11 * 60 + 30), MarketSession(12 * 60 + 30, 15 * 60 + 30)],
    offsetMinutes: _jpOffset,
  ),
};

const List<String> kMarketOrder = ['IN', 'US', 'UK', 'DE', 'JP'];

/// [display name, Yahoo symbol]
const List<List<String>> kIntlDefaults = [
  ['S&P 500', '^GSPC'],
  ['APPLE', 'AAPL'],
  ['TESLA', 'TSLA'],
  ['MICROSOFT', 'MSFT'],
  ['FTSE 100', '^FTSE'],
  ['SHELL', 'SHEL.L'],
  ['HSBC', 'HSBA.L'],
  ['DAX', '^GDAXI'],
  ['SAP', 'SAP.DE'],
  ['SIEMENS', 'SIE.DE'],
  ['NIKKEI 225', '^N225'],
  ['TOYOTA', '7203.T'],
  ['SONY', '6758.T'],
];

String marketCodeForSymbol(String symbol) {
  final s = symbol.toUpperCase();
  if (s.startsWith('^')) {
    switch (s) {
      case '^GSPC':
      case '^DJI':
      case '^IXIC':
        return 'US';
      case '^FTSE':
        return 'UK';
      case '^GDAXI':
        return 'DE';
      case '^N225':
        return 'JP';
      default:
        return 'IN'; // ^NSEI, ^NSEBANK
    }
  }
  if (s.endsWith('.NS') || s.endsWith('.BO')) return 'IN';
  if (s.endsWith('.L')) return 'UK';
  if (s.endsWith('.DE')) return 'DE';
  if (s.endsWith('.T')) return 'JP';
  return 'US';
}

Market marketForSymbol(String symbol) => kMarkets[marketCodeForSymbol(symbol)]!;

String currencySymbol(String cur) {
  switch (cur.toUpperCase()) {
    case 'USD':
      return '\$';
    case 'GBP':
      return '£';
    case 'EUR':
      return '€';
    case 'JPY':
      return '¥';
    case 'INR':
      return '₹';
    default:
      return '$cur ';
  }
}

String formatIst(DateTime utc) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final ist = utc.toUtc().add(const Duration(minutes: 330));
  return '${days[ist.weekday - 1]} ${ist.day} ${months[ist.month - 1]}, ${_hm12(ist)} IST';
}
