// lib/forex/forex_home.dart
// FOREX MODE: a completely separate set of screens, settings and automatic demo trading.
// Nothing from the stock side (wallet, holdings, trades, watchlist) is used here.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../app_mode.dart';
import '../main.dart' show sendNotif;
import '../screens/notifications_screen.dart';
import '../services/notification_store.dart';
import 'forex_detail_screen.dart';
import 'forex_math.dart';
import 'forex_models.dart';

class ForexHome extends StatefulWidget {
  const ForexHome({super.key});
  @override
  State<ForexHome> createState() => _ForexHomeState();
}

class _ForexHomeState extends State<ForexHome> with WidgetsBindingObserver {
  static const Color gold = Color(0xFFD4AF37);
  static const Color card = Color(0xFF1C212E);
  static const Color bg = Color(0xFF0B0E14);
  static const double startingBalance = 10000.0;
  static const int _maxHoldHours = 48;
  static const String _key = 'share_safer_forex_state_v1';

  int _tab = 0;

  // ---- demo account ----
  double balance = startingBalance;
  DateTime? demoStartAt;
  final Map<String, FxPosition> positions = {};
  final List<Map<String, dynamic>> trades = [];
  List<double> equityHistory = [];

  final List<FxPair> pairs = kFxDefaults.map((e) => FxPair(e[0], e[1])).toList();

  // ---- settings (forex only) ----
  bool autoEnabled = true;
  bool emergencyStop = false;
  double riskPercent = 0.5;
  double dailyLossPercent = 2.0;
  int maxOpen = 3;
  int leverage = 30;
  double spreadPips = 1.0;
  static const int maxTradesPerDay = 6;

  String _activeDay = '';
  double _dayStartEquity = startingBalance;
  final Map<String, int> _lastExitMs = {};
  final Map<String, int> _lastBar = {};

  Timer? _timer;
  Timer? _clock;
  bool _fetching = false;
  bool _loaded = false;

  // =====================================================================
  //  LIFECYCLE
  // =====================================================================
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    await _load();
    if (!mounted) return;
    demoStartAt ??= DateTime.now();
    _rollDay();
    if (equityHistory.isEmpty) equityHistory.add(equity);
    _safeSetState(() {});
    await _tick();
    if (!mounted) return;
    _timer = Timer.periodic(const Duration(minutes: 3), (_) => _tick());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _safeSetState(() {}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(NotificationStore.instance.load());
      if (_loaded) unawaited(_tick());
    }
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // =====================================================================
  //  SAVE / LOAD
  // =====================================================================
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final Map<String, dynamic> d = jsonDecode(raw) as Map<String, dynamic>;
        balance = (d['balance'] as num?)?.toDouble() ?? startingBalance;
        demoStartAt = DateTime.tryParse(d['demoStartAt']?.toString() ?? '');
        autoEnabled = d['autoEnabled'] != false;
        emergencyStop = d['emergencyStop'] == true;
        riskPercent = (d['riskPercent'] as num?)?.toDouble() ?? 0.5;
        dailyLossPercent = (d['dailyLossPercent'] as num?)?.toDouble() ?? 2.0;
        maxOpen = (d['maxOpen'] as num?)?.toInt() ?? 3;
        leverage = (d['leverage'] as num?)?.toInt() ?? 30;
        spreadPips = (d['spreadPips'] as num?)?.toDouble() ?? 1.0;
        _activeDay = d['activeDay']?.toString() ?? '';
        _dayStartEquity = (d['dayStartEquity'] as num?)?.toDouble() ?? balance;

        final pl = d['positions'];
        if (pl is List) {
          positions.clear();
          for (final e in pl.whereType<Map>()) {
            final pos = FxPosition.fromJson(Map<String, dynamic>.from(e));
            positions[pos.symbol] = pos;
          }
        }
        final tl = d['trades'];
        if (tl is List) {
          trades
            ..clear()
            ..addAll(tl.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
        }
        final hl = d['equityHistory'];
        if (hl is List) {
          equityHistory = hl.whereType<num>().map((e) => e.toDouble()).toList();
        }
        final le = d['lastExit'];
        if (le is Map) {
          le.forEach((k, v) {
            if (v is num) _lastExitMs[k.toString()] = v.toInt();
          });
        }
        final watch = d['watch'];
        if (watch is List) {
          final Set<String> syms = watch.map((e) => e.toString()).toSet();
          pairs.removeWhere((p) => !kFxCore.contains(p.symbol) && !syms.contains(p.symbol) && !positions.containsKey(p.symbol));
          for (final s in syms) {
            if (pairs.any((p) => p.symbol == s)) continue;
            if (_validSymbol(s)) pairs.add(FxPair(FxPair.nameFromSymbol(s), s));
          }
        }
      }
    } catch (e) {
      debugPrint('Forex state load failed: $e');
    } finally {
      _loaded = true;
    }
  }

  bool _validSymbol(String s) {
    if (!s.endsWith('=X') || s.length != 8) return false;
    final b = s.substring(0, 3), q = s.substring(3, 6);
    return kFxCurrencies.contains(b) && kFxCurrencies.contains(q) && b != q;
  }

  Future<void> _save() async {
    if (!_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'balance': balance,
        'demoStartAt': (demoStartAt ?? DateTime.now()).toIso8601String(),
        'autoEnabled': autoEnabled,
        'emergencyStop': emergencyStop,
        'riskPercent': riskPercent,
        'dailyLossPercent': dailyLossPercent,
        'maxOpen': maxOpen,
        'leverage': leverage,
        'spreadPips': spreadPips,
        'activeDay': _activeDay,
        'dayStartEquity': _dayStartEquity,
        'positions': positions.values.map((e) => e.toJson()).toList(),
        'trades': trades.length > 400 ? trades.sublist(trades.length - 400) : trades,
        'equityHistory': equityHistory,
        'lastExit': _lastExitMs,
        'watch': pairs.map((p) => p.symbol).toList(),
      };
      await prefs.setString(_key, jsonEncode(payload));
    } catch (e) {
      debugPrint('Forex state save failed: $e');
    }
  }

  // =====================================================================
  //  ACCOUNT MATHS
  // =====================================================================
  FxPair? _pair(String symbol) {
    for (final p in pairs) {
      if (p.symbol == symbol) return p;
    }
    return null;
  }

  double _priceOf(String symbol) => _pair(symbol)?.price ?? 0;

  /// USD value of 1 unit of [ccy] (EUR -> EURUSD, JPY -> 1 / USDJPY ...). 0 when unknown.
  double _usdPer(String ccy) {
    if (ccy == 'USD') return 1.0;
    final direct = _priceOf('${ccy}USD=X');
    if (direct > 0) return direct;
    final inverse = _priceOf('USD$ccy=X');
    if (inverse > 0) return 1 / inverse;
    return 0;
  }

  double _unrealized(FxPosition pos) {
    final p = _pair(pos.symbol);
    if (p == null || p.price <= 0) return 0;
    final double half = spreadPips * p.pip / 2;
    final double mark = p.price - pos.dir * half;
    final double q = _usdPer(p.quote);
    final double qUsd = q > 0 ? q : pos.quoteUsd;
    return pos.dir * (mark - pos.entry) * pos.units * qUsd;
  }

  double _pipsOf(FxPosition pos) {
    final p = _pair(pos.symbol);
    if (p == null || p.price <= 0) return 0;
    final double half = spreadPips * p.pip / 2;
    return pos.dir * ((p.price - pos.dir * half) - pos.entry) / p.pip;
  }

  double get equity => balance + positions.values.fold<double>(0, (s, e) => s + _unrealized(e));

  double _marginUsed() {
    double m = 0;
    for (final pos in positions.values) {
      final b = _usdPer(pos.symbol.substring(0, 3));
      m += pos.units * (b > 0 ? b : 1) / leverage;
    }
    return m;
  }

  double get freeMargin => equity - _marginUsed();
  double get todayPL => equity - _dayStartEquity;
  double get totalPL => equity - startingBalance;

  bool get dailyLossReached => (_dayStartEquity - equity) >= _dayStartEquity * dailyLossPercent / 100;

  void _rollDay() {
    final n = DateTime.now().toUtc();
    final key = '${n.year}-${n.month}-${n.day}';
    if (_activeDay != key) {
      _activeDay = key;
      _dayStartEquity = equity;
    }
  }

  int _openedToday() {
    final n = DateTime.now().toUtc();
    final start = DateTime.utc(n.year, n.month, n.day).millisecondsSinceEpoch;
    return trades.where((t) => t['type'] == 'OPEN' && ((t['ts'] as num?)?.toInt() ?? 0) >= start).length;
  }

  void _recordEquity() {
    final e = equity;
    if (equityHistory.isEmpty || (e - equityHistory.last).abs() > 0.01) equityHistory.add(e);
    if (equityHistory.length > 150) equityHistory.removeAt(0);
  }

  // =====================================================================
  //  TICK: fetch -> exits -> entries
  // =====================================================================
  Future<void> _tick() async {
    if (!_loaded || !mounted) return;
    _rollDay();
    await _fetchAll();
    _flattenForWeekend();
    _recordEquity();
    await _save();
    _safeSetState(() {});
  }

  Future<void> _fetchAll() async {
    if (_fetching) return;
    _fetching = true;
    try {
      for (final p in List<FxPair>.of(pairs)) {
        if (!mounted) return;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final bool hasData = p.price > 0 && p.lastFetchMs > 0;
        // Closed market: no need to refresh every 3 minutes.
        if (hasData && !forexOpenAt(DateTime.now().toUtc()) && nowMs - p.lastFetchMs < 45 * 60 * 1000) continue;
        final ok = await _fetchPair(p);
        if (ok) {
          _checkExits(p);
          _tryEntry(p);
        }
      }
    } finally {
      _fetching = false;
      _safeSetState(() {});
    }
  }

  Future<bool> _fetchPair(FxPair p) async {
    try {
      final dailyUri = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(p.symbol)}?interval=1d&range=6mo');
      final r = await http.get(dailyUri, headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) {
        if (p.price == 0) _safeSetState(() => p.status = 'Error ❌');
        return false;
      }
      final data = json.decode(r.body);
      final results = data['chart']?['result'];
      if (results is! List || results.isEmpty || results.first == null) {
        if (p.price == 0) _safeSetState(() => p.status = 'No market data');
        return false;
      }
      final res = results.first;
      final quote = res['indicators']?['quote']?[0];
      final rawPrice = res['meta']?['regularMarketPrice'];
      if (quote == null || rawPrice is! num || rawPrice <= 0) {
        if (p.price == 0) _safeSetState(() => p.status = 'No valid price');
        return false;
      }
      final List<dynamic> closes = (quote['close'] as List?) ?? <dynamic>[];
      final List<dynamic> opens = (quote['open'] as List?) ?? <dynamic>[];
      final List<dynamic> highs = (quote['high'] as List?) ?? <dynamic>[];
      final List<dynamic> lows = (quote['low'] as List?) ?? <dynamic>[];
      final List<dynamic> stamps = (res['timestamp'] as List?) ?? <dynamic>[];
      final List<double> valid = closes.whereType<num>().map((e) => e.toDouble()).toList();

      // True weekly closes (last close of each ISO week).
      final Map<String, double> weekly = {};
      for (int i = 0; i < stamps.length && i < closes.length; i++) {
        if (stamps[i] is! num || closes[i] is! num) continue;
        final date = DateTime.fromMillisecondsSinceEpoch((stamps[i] as num).toInt() * 1000, isUtc: true);
        final thursday = date.add(Duration(days: 4 - date.weekday));
        weekly['${thursday.year}-${thursday.month}-${thursday.day}'] = (closes[i] as num).toDouble();
      }
      final double weeklyRsi = fxRsi(weekly.values.toList(), 14);

      final List<FxCandle> candles = [];
      final int len = closes.length;
      final int start = len > 30 ? len - 30 : 0;
      for (int i = start; i < len; i++) {
        if (i < opens.length && i < highs.length && i < lows.length && closes[i] is num && opens[i] is num && highs[i] is num && lows[i] is num) {
          candles.add(FxCandle((opens[i] as num).toDouble(), (highs[i] as num).toDouble(), (lows[i] as num).toDouble(), (closes[i] as num).toDouble()));
        }
      }

      // 15 minute feed (only fully closed bars) for the automatic strategy.
      List<double> m15c = p.m15Closes, m15h = p.m15Highs, m15l = p.m15Lows;
      List<int> m15t = p.m15Times;
      try {
        final uri = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(p.symbol)}?interval=15m&range=5d');
        final r2 = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
        if (r2.statusCode == 200) {
          final j2 = json.decode(r2.body);
          final rr = j2['chart']?['result'];
          if (rr is List && rr.isNotEmpty && rr.first != null) {
            final q2 = rr.first['indicators']?['quote']?[0];
            final List<dynamic> it = (rr.first['timestamp'] as List?) ?? <dynamic>[];
            final List<dynamic> ic = (q2?['close'] as List?) ?? <dynamic>[];
            final List<dynamic> ih = (q2?['high'] as List?) ?? <dynamic>[];
            final List<dynamic> il = (q2?['low'] as List?) ?? <dynamic>[];
            final int nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
            final cl = <double>[], hi = <double>[], lo = <double>[];
            final tm = <int>[];
            for (int k = 0; k < it.length && k < ic.length && k < ih.length && k < il.length; k++) {
              if (it[k] is num && ic[k] is num && ih[k] is num && il[k] is num) {
                final int stamp = (it[k] as num).toInt();
                if (stamp + 900 <= nowSec) {
                  cl.add((ic[k] as num).toDouble());
                  hi.add((ih[k] as num).toDouble());
                  lo.add((il[k] as num).toDouble());
                  tm.add(stamp);
                }
              }
            }
            m15c = cl;
            m15h = hi;
            m15l = lo;
            m15t = tm;
          }
        }
      } catch (e) {
        debugPrint('15m data unavailable for ${p.symbol}: $e');
      }

      _safeSetState(() {
        p.price = rawPrice.toDouble();
        p.prevClose = valid.length >= 2 ? valid[valid.length - 2] : 0;
        p.lastTradeSec = (res['meta']?['regularMarketTime'] as num?)?.toInt() ?? 0;
        p.lastFetchMs = DateTime.now().millisecondsSinceEpoch;
        p.rsi = fxRsi(valid, 14);
        p.weeklyRsi = weeklyRsi;
        p.ma20 = fxSma(valid, 20);
        p.ema9 = fxEma(valid, 9);
        p.ema20 = fxEma(valid, 20);
        p.ema50 = fxEma(valid, 50);
        p.macd = fxMacd(valid);
        p.dataPoints = valid.length;
        p.backtestScore = fxBacktest(valid);
        p.candles = candles;
        p.pattern = fxPattern(candles);
        p.m15Closes = m15c;
        p.m15Highs = m15h;
        p.m15Lows = m15l;
        p.m15Times = m15t;
        p.status = 'OK';
        _generateCommand(p);
      });
      return true;
    } catch (e) {
      debugPrint('Forex fetch error ${p.symbol}: $e');
      if (p.price == 0) _safeSetState(() => p.status = 'Error ❌');
      return false;
    }
  }

  // =====================================================================
  //  ASSISTANT COMMAND (daily view)
  // =====================================================================
  void _generateCommand(FxPair p) {
    final bool enough = p.price > 0 && p.ma20 > 0 && p.ema50 > 0 && p.dataPoints >= 50;
    final bool up = p.price > p.ma20 && p.ema9 > p.ema20 && p.ema20 > p.ema50;
    final bool down = p.price < p.ma20 && p.ema9 < p.ema20 && p.ema20 < p.ema50;
    String cmd;
    Color col;
    if (!enough) {
      cmd = '⚪ WAIT - DATA INSUFFICIENT';
      col = Colors.grey;
    } else if (up && p.macd > 0 && p.weeklyRsi >= 50 && p.rsi >= 45 && p.rsi <= 70) {
      cmd = '🟢 BUY SETUP';
      col = Colors.green;
    } else if (down && p.macd < 0 && p.weeklyRsi < 50 && p.rsi <= 55 && p.rsi >= 30) {
      cmd = '🔴 SELL SETUP';
      col = Colors.redAccent;
    } else {
      cmd = '🟡 WAIT / HOLD';
      col = Colors.orange;
    }
    String why;
    if (cmd.contains('BUY')) {
      why = 'Daily trend upar hai (EMA9 > EMA20 > EMA50), MACD positive, weekly RSI ${p.weeklyRsi.toStringAsFixed(0)} aur RSI ${p.rsi.toStringAsFixed(0)} theek zone mein. Pattern: ${p.pattern}. Auto system 15 minute chart par entry dhundhega.';
    } else if (cmd.contains('SELL')) {
      why = 'Daily trend neeche hai (EMA9 < EMA20 < EMA50), MACD negative, weekly RSI ${p.weeklyRsi.toStringAsFixed(0)} aur RSI ${p.rsi.toStringAsFixed(0)}. Pattern: ${p.pattern}. Forex mein SELL (short) bhi hota hai - auto system 15 minute chart par entry dhundhega.';
    } else {
      why = 'RSI ${p.rsi.toStringAsFixed(0)}, weekly RSI ${p.weeklyRsi.toStringAsFixed(0)}. Pattern: ${p.pattern}. Trend ki saaf confirmation nahi hai, isliye WAIT.';
    }
    if (p.prevCommand.isNotEmpty && p.prevCommand != cmd && cmd.contains('SETUP')) {
      unawaited(sendNotif('💱 Forex AI: ${p.name}', 'Naya command: $cmd', 21000 + pairs.indexOf(p), source: 'forex'));
    }
    p.command = cmd;
    p.commandColor = col;
    p.reason = '$why  (Guarantee nahi - demo)';
    p.prevCommand = cmd;
  }

  String _holdAdvice(FxPair p) {
    final hasPos = positions.containsKey(p.symbol);
    if (hasPos) return '⏱️ Position khuli hai - detail me Din / hold time dekho';
    if (p.command.contains('SETUP')) return '⏱️ Intraday plan: 2-24 ghante, max $_maxHoldHours ghante';
    return '⚪ Abhi trade nahi - wait';
  }

  // =====================================================================
  //  OPEN / CLOSE POSITIONS
  // =====================================================================
  String _tradeTime() => DateTime.now().toString().substring(0, 16);

  /// Returns null on success, otherwise a message telling why the trade was not opened.
  String? _openPosition(FxPair p, int dir, {required bool auto}) {
    if (positions.containsKey(p.symbol)) return 'Is pair me position pehle se khuli hai.';
    final nowUtc = DateTime.now().toUtc();
    if (!forexOpenAt(nowUtc)) return 'Forex market abhi band hai.';
    if (p.price <= 0) return 'Price abhi load nahi hua.';
    final double qUsd = _usdPer(p.quote);
    final double bUsd = _usdPer(p.base);
    if (qUsd <= 0 || bUsd <= 0) return 'Currency rate abhi nahi mila, thoda wait karo.';

    final double atr = fxAtr(p.m15Highs, p.m15Lows, p.m15Closes, 14);
    final double risk = (atr > 0 ? atr * 2 : p.pip * 15).clamp(p.pip * 8, p.pip * 60).toDouble();
    final double half = spreadPips * p.pip / 2;
    final double entry = p.price + dir * half;
    final double sl = entry - dir * risk;
    final double tp = entry + dir * risk * 2;

    final double eq = equity;
    final double riskUsd = eq * riskPercent / 100;
    double units = riskUsd / (risk * qUsd);
    final double maxUnits = (freeMargin * leverage) / bUsd;
    units = math.min(units, maxUnits);
    units = (units / 1000).floorToDouble() * 1000;
    if (units < 1000) return 'Margin ya risk budget kaafi nahi hai.';

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    positions[p.symbol] = FxPosition(
      symbol: p.symbol,
      name: p.name,
      dir: dir,
      units: units,
      entry: entry,
      sl: sl,
      tp: tp,
      risk: risk,
      openMs: nowMs,
      auto: auto,
      quoteUsd: qUsd,
      checkedSec: nowMs ~/ 1000,
    );
    final String side = dir == 1 ? 'BUY' : 'SELL';
    trades.add({
      'type': 'OPEN',
      'side': side,
      'pair': p.name,
      'units': units,
      'price': entry,
      'sl': sl,
      'tp': tp,
      'time': _tradeTime(),
      'ts': nowMs,
      'auto': auto,
      'note': auto ? '🤖 AUTO $side • risk sized' : '✋ Manual $side',
    });
    unawaited(sendNotif(
      '💱 ${auto ? 'AUTO ' : ''}$side: ${p.name}',
      '${units.toStringAsFixed(0)} units @ ${p.fmt(entry)} • SL ${p.fmt(sl)} • Target ${p.fmt(tp)}',
      22000 + pairs.indexOf(p),
      source: 'forex',
    ));
    return null;
  }

  void _closePosition(FxPosition pos, double fill, String reason) {
    final p = _pair(pos.symbol);
    final double pip = p?.pip ?? ((pos.symbol.substring(3, 6) == 'JPY' || pos.symbol.substring(3, 6) == 'INR') ? 0.01 : 0.0001);
    final double q = _usdPer(pos.symbol.substring(3, 6));
    final double qUsd = q > 0 ? q : pos.quoteUsd;
    final double pnl = pos.dir * (fill - pos.entry) * pos.units * qUsd;
    final double pips = pos.dir * (fill - pos.entry) / pip;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    balance += pnl;
    positions.remove(pos.symbol);
    _lastExitMs[pos.symbol] = nowMs;
    trades.add({
      'type': 'CLOSE',
      'side': pos.side,
      'pair': pos.name,
      'units': pos.units,
      'price': fill,
      'pnl': pnl,
      'pips': pips,
      'time': _tradeTime(),
      'ts': nowMs,
      'auto': pos.auto,
      'note': reason,
    });
    unawaited(sendNotif(
      '${pnl >= 0 ? '💰 PROFIT' : '📉 LOSS'}: ${pos.name}',
      '$reason\nP/L ${_money(pnl, sign: true)} (${pips.toStringAsFixed(1)} pips) • Wallet ${_money(balance)}',
      23000 + (p == null ? 0 : pairs.indexOf(p)),
      source: 'forex',
    ));
  }

  void _trail(FxPosition pos, double price) {
    final double fav = pos.dir * (price - pos.entry);
    if (fav >= pos.risk) {
      final double be = pos.entry + pos.dir * pos.risk * 0.1;
      pos.sl = pos.dir == 1 ? math.max(pos.sl, be) : math.min(pos.sl, be);
    }
    if (fav >= pos.risk * 1.5) {
      final double t = price - pos.dir * pos.risk;
      pos.sl = pos.dir == 1 ? math.max(pos.sl, t) : math.min(pos.sl, t);
    }
  }

  void _checkExits(FxPair p) {
    final pos = positions[p.symbol];
    if (pos == null) return;
    final double half = spreadPips * p.pip / 2;
    final int openSec = pos.openMs ~/ 1000;

    // 1) every closed 15m bar after the trade opened (stop loss is checked first = careful)
    for (int i = 0; i < p.m15Times.length; i++) {
      final int t = p.m15Times[i];
      if (t < pos.checkedSec || t < openSec) continue;
      final double hi = p.m15Highs[i], lo = p.m15Lows[i], cl = p.m15Closes[i];
      final bool slHit = pos.dir == 1 ? (lo - half <= pos.sl) : (hi + half >= pos.sl);
      if (slHit) {
        final bool locked = pos.dir * (pos.sl - pos.entry) > 0;
        _closePosition(pos, pos.sl, locked ? '🔒 Trailing SL (profit locked)' : '🛑 Stop Loss');
        return;
      }
      final bool tpHit = pos.dir == 1 ? (hi - half >= pos.tp) : (lo + half <= pos.tp);
      if (tpHit) {
        _closePosition(pos, pos.tp, '🎯 Target hit');
        return;
      }
      _trail(pos, cl);
      pos.checkedSec = t + 1;
    }

    // 2) live price
    final double price = p.price;
    if (price > 0) {
      final bool slLive = pos.dir == 1 ? (price - half <= pos.sl) : (price + half >= pos.sl);
      if (slLive) {
        final bool locked = pos.dir * (pos.sl - pos.entry) > 0;
        final double fill = pos.dir == 1 ? math.min(pos.sl, price - half) : math.max(pos.sl, price + half);
        _closePosition(pos, fill, locked ? '🔒 Trailing SL (profit locked)' : '🛑 Stop Loss');
        return;
      }
      final bool tpLive = pos.dir == 1 ? (price - half >= pos.tp) : (price + half <= pos.tp);
      if (tpLive) {
        _closePosition(pos, pos.tp, '🎯 Target hit');
        return;
      }
      _trail(pos, price);
    }

    // 3) time / trend exits for automatic trades only
    if (pos.auto && price > 0) {
      final double heldMin = (DateTime.now().millisecondsSinceEpoch - pos.openMs) / 60000;
      final double marketFill = price - pos.dir * half;
      if (heldMin >= _maxHoldHours * 60) {
        _closePosition(pos, marketFill, '⏰ Max hold time ($_maxHoldHours ghante)');
        return;
      }
      if (heldMin >= 60 && p.m15Closes.length >= 30) {
        f
