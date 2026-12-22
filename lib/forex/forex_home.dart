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
  double maxLossUsd = 0.20; // maximum loss of ONE trade if its stop loss is hit (cents)
  double targetUsd = 0.5; // profit target of ONE trade (dollars)
  double dailyLossUsd = 1.0; // new auto trades stop when today's loss reaches this
  double get _rr => (targetUsd / maxLossUsd).clamp(1.0, 20.0).toDouble();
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
        maxLossUsd = (d['lossV2'] as num?)?.toDouble() ?? 0.20;
        targetUsd = (d['targetV3'] as num?)?.toDouble() ?? 0.5;
        dailyLossUsd = (d['dailyV2'] as num?)?.toDouble() ?? 1.0;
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
        'lossV2': maxLossUsd,
        'targetV3': targetUsd,
        'dailyV2': dailyLossUsd,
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

  bool get dailyLossReached => (_dayStartEquity - equity) >= dailyLossUsd;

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
    final double tp = entry + dir * risk * _rr;

    final double riskUsd = maxLossUsd;
    double units = riskUsd / (risk * qUsd);
    final double maxUnits = (freeMargin * leverage) / bUsd;
    units = math.min(units, maxUnits);
    units = (units / 10).floorToDouble() * 10;
    if (units < 10) return 'Margin ya risk budget kaafi nahi hai.';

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
      final double be = pos.entry + pos.dir * pos.risk * 0.05;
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
      if (heldMin >= 180 && p.m15Closes.length >= 30) {
        final e9 = fxEma(p.m15Closes, 9), e21 = fxEma(p.m15Closes, 21);
        final last = p.m15Closes.last;
        final double a = fxAtr(p.m15Highs, p.m15Lows, p.m15Closes, 14);
        final bool reversed = pos.dir == 1 ? (e9 < e21 && last < e21 - a * 0.5) : (e9 > e21 && last > e21 + a * 0.5);
        if (reversed) {
          _closePosition(pos, marketFill, '🔄 Trend palat gaya (auto exit)');
          return;
        }
      }
    }
  }

  /// Weekend gap protection: nothing stays open over Friday close / weekend.
  void _flattenForWeekend() {
    if (positions.isEmpty) return;
    final nowUtc = DateTime.now().toUtc();
    if (forexOpenAt(nowUtc) && !forexFridayCloseWindow(nowUtc)) return;
    for (final pos in List<FxPosition>.of(positions.values)) {
      final p = _pair(pos.symbol);
      if (p == null || p.price <= 0) continue;
      final double half = spreadPips * p.pip / 2;
      _closePosition(pos, p.price - pos.dir * half, '📅 Weekend se pehle close');
    }
  }

  // =====================================================================
  //  AUTOMATIC ENTRY
  // =====================================================================
  bool _paused(String name) {
    final cutoff = DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    final closed = trades.where((t) => t['type'] == 'CLOSE' && t['pair'] == name && t['auto'] == true && ((t['ts'] as num?)?.toInt() ?? 0) > cutoff).toList();
    if (closed.length < 5) return false;
    final recent = closed.length > 10 ? closed.sublist(closed.length - 10) : closed;
    final wins = recent.where((t) => ((t['pnl'] as num?)?.toDouble() ?? 0) > 0).length;
    return wins / recent.length < 0.3;
  }

  /// +1 = BUY, -1 = SELL, 0 = no trade (15 minute chart, with the daily trend as filter).
  int _entrySignal(FxPair p) {
    final c = p.m15Closes;
    if (c.length < 60 || p.dataPoints < 50) return 0;
    final double price = c.last;
    final double e9 = fxEma(c, 9), e21 = fxEma(c, 21);
    final double rsi = fxRsi(c, 14);
    final double macd = fxMacd(c);
    final double atr = fxAtr(p.m15Highs, p.m15Lows, c, 14);
    if (atr < p.pip * 3 || atr > p.pip * 40) return 0; // dead or too wild market
    if ((price - e21).abs() > atr * 1.5) return 0; // do not chase a stretched move
    if ((e9 - e21).abs() < atr * 0.3) return 0; // flat / weak trend
    final double prev = c[c.length - 2];
    // daily trend + weekly momentum + 15m trend must all agree, last candle must move the same way
    final bool dailyUp = p.ema20 > p.ema50 && p.weeklyRsi >= 50;
    final bool dailyDown = p.ema20 < p.ema50 && p.weeklyRsi < 50;
    if (dailyUp && e9 > e21 && price > e21 && price > prev && rsi >= 52 && rsi <= 65 && macd > 0) return 1;
    if (dailyDown && e9 < e21 && price < e21 && price < prev && rsi <= 48 && rsi >= 35 && macd < 0) return -1;
    return 0;
  }

  void _tryEntry(FxPair p) {
    if (!autoEnabled || emergencyStop || dailyLossReached) return;
    if (p.m15Times.isEmpty) return;
    final nowUtc = DateTime.now().toUtc();
    if (!forexEntryTimeOk(nowUtc)) return;
    final int barTime = p.m15Times.last;
    final int nowSec = nowUtc.millisecondsSinceEpoch ~/ 1000;
    if (nowSec - barTime > 45 * 60) return; // stale feed: never trade on old prices
    if (_lastBar[p.symbol] == barTime) return;
    _lastBar[p.symbol] = barTime;

    if (positions.containsKey(p.symbol)) return;
    if (positions.length >= maxOpen || _openedToday() >= maxTradesPerDay) return;
    if (DateTime.now().millisecondsSinceEpoch - (_lastExitMs[p.symbol] ?? 0) < 120 * 60 * 1000) return;
    if (!fxSessionOkFor(p, nowUtc) || _paused(p.name)) return;

    final int dir = _entrySignal(p);
    if (dir == 0) return;
    final err = _openPosition(p, dir, auto: true);
    if (err != null) debugPrint('Auto entry skipped ${p.name}: $err');
  }

  // =====================================================================
  //  MANUAL ACTIONS
  // =====================================================================
  void _manualOpen(FxPair p, int dir) {
    String? err;
    _safeSetState(() => err = _openPosition(p, dir, auto: false));
    if (err != null) {
      showMsg('⚠️ $err');
    } else {
      showMsg('✅ ${dir == 1 ? 'BUY' : 'SELL'} ${p.name} khul gaya (SL / Target auto set).');
      unawaited(_save());
    }
  }

  void _manualClose(FxPair p) {
    final pos = positions[p.symbol];
    if (pos == null) return;
    final double half = spreadPips * p.pip / 2;
    _safeSetState(() => _closePosition(pos, p.price - pos.dir * half, '✋ Manual close'));
    unawaited(_save());
  }

  void _openDetail(FxPair p) {
    final pos = positions[p.symbol];
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ForexDetailScreen(
          pair: p,
          position: pos,
          pnlUsd: pos == null ? 0 : _unrealized(pos),
          pips: pos == null ? 0 : _pipsOf(pos),
          marketOpen: forexOpenAt(DateTime.now().toUtc()),
          maxHoldHours: _maxHoldHours,
          onBuy: () => _manualOpen(p, 1),
          onSell: () => _manualOpen(p, -1),
          onClose: () => _manualClose(p),
        ),
      ),
    );
  }

  // =====================================================================
  //  SMALL UI HELPERS
  // =====================================================================
  String _dur(int ms) {
    final int mins = ms ~/ 60000;
    final int d = mins ~/ 1440;
    final int h = (mins % 1440) ~/ 60;
    final int m = mins % 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  String _money(double v, {bool sign = false}) {
    final s = v.abs().toStringAsFixed(2);
    if (v < 0) return '-\$$s';
    return sign ? '+\$$s' : '\$$s';
  }

  Widget _box({required Widget child, Color? border, EdgeInsets? margin}) => Container(
        width: double.infinity,
        margin: margin ?? const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(14), border: border == null ? null : Border.all(color: border, width: 2)),
        child: child,
      );

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 10),
        child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
      );

  Widget _stat(String label, String value, {Color? color}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      ]);

  Widget _analyticsBox(String label, String value, Color color) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Column(children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
          const SizedBox(height: 5),
          Text(value, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.bold)),
        ]),
      );

  Widget _settingTile(IconData icon, String title, String subtitle) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, color: gold),
          const SizedBox(width: 15),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ]),
          ),
        ]),
      );

  String _autoStatus() {
    final now = DateTime.now().toUtc();
    if (emergencyStop) return '🛑 Emergency Stop ON - naye auto trade band';
    if (!autoEnabled) return '⏸️ Auto trading OFF';
    if (!forexOpenAt(now)) return '😴 Forex band hai - Monday subah ~3:30 AM (IST) se chalu';
    if (dailyLossReached) return '⚠️ Daily loss limit reached - aaj naye trade band';
    if (!forexEntryTimeOk(now)) return '⏳ Abhi naye entry ka time nahi (rollover / Friday late). Open trades monitor ho rahe hain';
    return '🤖 Auto ON • ${pairs.length} pairs scan ho rahe hain';
  }

  // =====================================================================
  //  BUILD
  // =====================================================================
  Widget _bellButton() {
    return ValueListenableBuilder<List<AppNotification>>(
      valueListenable: NotificationStore.instance.items,
      builder: (ctx, list, _) {
        final int unread = list.where((n) => !n.read).length;
        return GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          child: Stack(clipBehavior: Clip.none, children: [
            const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.notifications, color: gold)),
            if (unread > 0)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                  child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                ),
              ),
          ]),
        );
      },
    );
  }

  Widget _sessionBar() {
    final now = DateTime.now().toUtc();
    final bool open = forexOpenAt(now);
    final sessions = fxSessions(now);
    Widget chip(String label, bool on, VoidCallback onTap) {
      final Color c = on ? Colors.green : Colors.red;
      return GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withOpacity(0.7))),
          child: Center(child: Text(label, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold))),
        ),
      );
    }

    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: [
          chip(open ? '💱 Forex Open 🟢' : '💱 Forex Closed 🔴', open, _showSessionInfo),
          ...sessions.map((s) => chip('${s.name} ${s.open ? '🟢' : '🔴'}', s.open, _showSessionInfo)),
        ],
      ),
    );
  }

  void _showSessionInfo() {
    final now = DateTime.now().toUtc();
    final sessions = fxSessions(now);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: card,
        title: const Text('💱 Forex Sessions', style: TextStyle(color: Colors.white)),
        content: Text(
          'Forex Mon-Fri 24 ghante chalta hai (Sunday raat se Friday raat tak).\n\n${sessions.map((s) => '${s.open ? '🟢' : '🔴'} ${s.name}: ${s.istRange}').join('\n')}\n\nSabse zyada movement London + New York ke overlap mein hoti hai. Auto system sirf active session mein entry leta hai.',
          style: const TextStyle(color: Colors.white70, height: 1.5),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK', style: TextStyle(color: gold)))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        bottom: PreferredSize(preferredSize: const Size.fromHeight(40), child: _sessionBar()),
        title: Row(children: [
          const Icon(Icons.currency_exchange, color: gold),
          const SizedBox(width: 10),
          const Expanded(child: Text('FOREX PRO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
          _bellButton(),
        ]),
        actions: const [ModeToggle(), SizedBox(width: 8)],
      ),
      body: IndexedStack(index: _tab, children: [_buildHome(), _buildPairs(), _buildTrades(), _buildAssistant(), _buildSettings()]),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF151A25),
        selectedItemColor: gold,
        unselectedItemColor: Colors.grey,
        type: BottomNavigationBarType.fixed,
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.candlestick_chart), label: 'Pairs'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Trades'),
          BottomNavigationBarItem(icon: Icon(Icons.smart_toy), label: 'Assistant'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- HOME
  Widget _buildHome() {
    final eq = equity;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _box(
        border: gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('DEMO FOREX WALLET (USD)', style: TextStyle(color: gold, letterSpacing: 1)),
          const SizedBox(height: 10),
          Text(_money(balance), style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Virtual money only • Broker connected nahi', style: TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _stat('Equity', _money(eq))),
            Expanded(child: _stat('Margin used', _money(_marginUsed()))),
            Expanded(child: _stat('Free margin', _money(freeMargin))),
          ]),
        ]),
      ),
      _box(
        border: emergencyStop ? Colors.red : (autoEnabled ? Colors.green : Colors.grey),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.smart_toy, color: gold),
            const SizedBox(width: 10),
            const Expanded(child: Text('Automatic Forex Trading', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16))),
            Switch(
              value: autoEnabled && !emergencyStop,
              activeColor: gold,
              onChanged: (v) {
                setState(() => autoEnabled = v && !emergencyStop);
                _save();
              },
            ),
          ]),
          const SizedBox(height: 6),
          Text(_autoStatus(), style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
          const SizedBox(height: 6),
          Text('Open positions: ${positions.length}/$maxOpen  •  Aaj ke trades: ${_openedToday()}/$maxTradesPerDay', style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ]),
      ),
      _box(
        border: todayPL >= 0 ? Colors.green : Colors.red,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.today, color: gold),
            SizedBox(width: 10),
            Text("TODAY'S SESSION", style: TextStyle(color: gold, fontWeight: FontWeight.bold, letterSpacing: 1)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _stat('Aaj ka P/L', _money(todayPL, sign: true), color: todayPL >= 0 ? Colors.green : Colors.red)),
            Expanded(child: _stat('Total P/L', _money(totalPL, sign: true), color: totalPL >= 0 ? Colors.green : Colors.red)),
          ]),
          const SizedBox(height: 8),
          Text('Daily loss limit: \$${dailyLossUsd.toStringAsFixed(2)} • ${dailyLossReached ? 'LIMIT REACHED' : 'Within limit'}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ]),
      ),
      _title('📈 Equity Growth (Live)'),
      _box(
        child: SizedBox(
          height: 120,
          child: equityHistory.length > 1
              ? CustomPaint(size: Size.infinite, painter: _LinePainter(equityHistory, equityHistory.last >= equityHistory.first ? Colors.green : Colors.red))
              : const Center(child: Text('Data collect ho raha hai...', style: TextStyle(color: Colors.grey, fontSize: 12))),
        ),
      ),
      _title('📌 Open Positions'),
      if (positions.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Abhi koi position khuli nahi hai', style: TextStyle(color: Colors.grey))),
      ...positions.values.map(_positionCard),
      _title('💱 Pairs (Live)'),
      ...pairs.map(_pairRow),
    ]);
  }

  Widget _positionCard(FxPosition pos) {
    final p = _pair(pos.symbol);
    final double pnl = _unrealized(pos);
    final double pips = _pipsOf(pos);
    final Color sideColor = pos.dir == 1 ? Colors.green : Colors.redAccent;
    final DateTime open = DateTime.fromMillisecondsSinceEpoch(pos.openMs);
    final DateTime now = DateTime.now();
    final int day = DateTime(now.year, now.month, now.day).difference(DateTime(open.year, open.month, open.day)).inDays + 1;
    final bool locked = pos.dir * (pos.sl - pos.entry) > 0;
    return GestureDetector(
      onTap: p == null ? null : () => _openDetail(p),
      child: _box(
        border: pnl >= 0 ? Colors.green : Colors.red,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: sideColor.withOpacity(0.2), borderRadius: BorderRadius.circular(6), border: Border.all(color: sideColor)),
                child: Text(pos.side, style: TextStyle(color: sideColor, fontWeight: FontWeight.bold, fontSize: 12)),
              ),
              const SizedBox(width: 8),
              Text(pos.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ]),
            Text(_money(pnl, sign: true), style: TextStyle(color: pnl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 16)),
          ]),
          const SizedBox(height: 6),
          Text('${pos.units.toStringAsFixed(0)} units @ ${p?.fmt(pos.entry) ?? pos.entry.toStringAsFixed(5)}  •  ${pips >= 0 ? '+' : ''}${pips.toStringAsFixed(1)} pips', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(height: 4),
          Text('⏱️ Din $day • ${_dur(DateTime.now().millisecondsSinceEpoch - pos.openMs)} ${pos.auto ? '• 🤖 auto' : '• ✋ manual'}', style: const TextStyle(color: gold, fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(children: [
            Container(
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: Colors.green.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
              child: Text('T: ${p?.fmt(pos.tp) ?? pos.tp.toStringAsFixed(5)}', style: const TextStyle(color: Colors.green, fontSize: 12)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: Colors.red.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
              child: Text('${locked ? '🔒 ' : ''}SL: ${p?.fmt(pos.sl) ?? pos.sl.toStringAsFixed(5)}', style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _pairRow(FxPair p) {
    final Color ch = p.changePct >= 0 ? Colors.green : Colors.red;
    return GestureDetector(
      onTap: () => _openDetail(p),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 4),
              Text(p.price > 0 ? p.command : p.status, style: TextStyle(color: p.price > 0 ? p.commandColor : Colors.grey, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(p.price > 0 ? p.fmt(p.price) : '--', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            Text(p.price > 0 ? '${p.changePct >= 0 ? '+' : ''}${p.changePct.toStringAsFixed(2)}%' : '', style: TextStyle(color: ch, fontSize: 12)),
          ]),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- PAIRS (charts)
  Widget _buildPairs() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('📊 Candlestick Charts (Last 30 Days)', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 15),
      ...pairs.map(_candleCard),
    ]);
  }

  Widget _candleCard(FxPair p) {
    final candles = p.candles;
    if (candles.isEmpty) {
      return _box(child: Text('${p.name}: ${p.status}', style: const TextStyle(color: Colors.grey)));
    }
    final double minP = candles.map((c) => c.low).reduce(math.min);
    final double maxP = candles.map((c) => c.high).reduce(math.max);
    double range = maxP - minP;
    if (range == 0) range = 1;
    final bool hasPos = positions.containsKey(p.symbol);
    final bool open = forexOpenAt(DateTime.now().toUtc());
    return GestureDetector(
      onTap: () => _openDetail(p),
      child: _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text(p.fmt(p.price), style: TextStyle(color: p.changePct >= 0 ? Colors.green : Colors.red)),
            ]),
            Text(p.command, style: TextStyle(color: p.commandColor, fontWeight: FontWeight.bold, fontSize: 12)),
          ]),
          const SizedBox(height: 15),
          SizedBox(height: 150, child: CustomPaint(size: Size.infinite, painter: _CandlePainter(candles, minP - range * 0.05, range * 1.1))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: ElevatedButton(
                onPressed: (!open || hasPos) ? null : () => _manualOpen(p, 1),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.black),
                child: const Text('BUY', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: (!open || hasPos) ? null : () => _manualOpen(p, -1),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.black),
                child: const Text('SELL', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            if (hasPos) ...[
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _manualClose(p),
                  style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black),
                  child: const Text('CLOSE', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- TRADES
  Widget _buildTrades() {
    if (trades.isEmpty) return const Center(child: Text('Koi forex trade nahi hai abhi', style: TextStyle(color: Colors.grey)));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: trades.length,
      itemBuilder: (ctx, i) {
        final t = trades[trades.length - 1 - i];
        final bool isOpen = t['type'] == 'OPEN';
        final bool buy = t['side'] == 'BUY';
        final double pnl = (t['pnl'] as num?)?.toDouble() ?? 0;
        final FxPair? p = pairs.where((x) => x.name == t['pair']).isEmpty ? null : pairs.firstWhere((x) => x.name == t['pair']);
        final String price = p != null ? p.fmt((t['price'] as num).toDouble()) : (t['price'] as num).toStringAsFixed(5);
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(isOpen ? Icons.login : Icons.logout, color: buy ? Colors.green : Colors.redAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${isOpen ? 'OPEN' : 'CLOSE'} ${t['side']} • ${t['pair']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  Text('${(t['units'] as num).toStringAsFixed(0)} units @ $price', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                  Text('${t['time']}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                  if ((t['note']?.toString() ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('📝 ${t['note']}', style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic))),
                ]),
              ),
            ]),
            if (!isOpen)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: pnl >= 0 ? const Color(0xFF0D3320) : const Color(0xFF331414), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('Trade P/L (${((t['pips'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} pips):', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                  Text(_money(pnl, sign: true), style: TextStyle(color: pnl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 14)),
                ]),
              ),
          ]),
        );
      },
    );
  }

  // ---------------------------------------------------------------- ASSISTANT
  Widget _buildAssistant() {
    final closed = trades.where((t) => t['type'] == 'CLOSE').toList();
    final int wins = closed.where((t) => ((t['pnl'] as num?)?.toDouble() ?? 0) > 0).length;
    final int losses = closed.length - wins;
    final double totalProfit = closed.fold<double>(0, (s, t) => s + ((t['pnl'] as num?)?.toDouble() ?? 0));
    final double avg = closed.isEmpty ? 0 : totalProfit / closed.length;
    final double best = closed.isEmpty ? 0 : closed.map((t) => (t['pnl'] as num).toDouble()).reduce(math.max);
    final double worst = closed.isEmpty ? 0 : closed.map((t) => (t['pnl'] as num).toDouble()).reduce(math.min);
    final double winRate = closed.isEmpty ? 0 : wins / closed.length * 100;
    double peak = equityHistory.isEmpty ? startingBalance : equityHistory.first;
    double maxDd = 0;
    for (final v in equityHistory) {
      if (v > peak) peak = v;
      if (peak > 0) maxDd = math.max(maxDd, (peak - v) / peak * 100);
    }
    final int demoDays = demoStartAt == null ? 0 : DateTime.now().difference(demoStartAt!).inDays.clamp(0, 30).toInt();

    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('🤖 Forex AI Assistant', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Main har pair ka trend dekh kar BUY / SELL setup batata hoon, aur auto system 15 minute chart par trade leta hai.', style: TextStyle(color: Colors.grey)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: gold.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.shield, color: gold),
          const SizedBox(width: 10),
          Expanded(child: Text('Loss max ${(maxLossUsd * 100).round()}¢ • Target \$${targetUsd.toStringAsFixed(2)} (1:${_rr.toStringAsFixed(1)}) • Break-even + Trailing • Leverage 1:$leverage', style: const TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 12))),
        ]),
      ),
      const SizedBox(height: 16),
      if (closed.isNotEmpty) ...[
        _box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('📊 Performance Analytics', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 15),
            Row(children: [
              Expanded(child: _analyticsBox('Win Rate', '${winRate.toStringAsFixed(0)}%', winRate >= 50 ? Colors.green : Colors.orange)),
              const SizedBox(width: 10),
              Expanded(child: _analyticsBox('Avg Profit', _money(avg, sign: true), avg >= 0 ? Colors.green : Colors.red)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _analyticsBox('Best Trade', _money(best, sign: true), Colors.green)),
              const SizedBox(width: 10),
              Expanded(child: _analyticsBox('Worst Trade', _money(worst, sign: true), Colors.red)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _analyticsBox('Total Trades', '${closed.length}', gold)),
              const SizedBox(width: 10),
              Expanded(child: _analyticsBox('Total P/L', _money(totalProfit, sign: true), totalProfit >= 0 ? Colors.green : Colors.red)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _analyticsBox('Max Drawdown', '${maxDd.toStringAsFixed(2)}%', Colors.orange)),
              const SizedBox(width: 10),
              Expanded(child: _analyticsBox('30-Day Test', '$demoDays / 30 days', gold)),
            ]),
          ]),
        ),
        _box(
          child: Column(children: [
            const Text('🏆 Win/Loss Ratio', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 15),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(height: 100, width: 100, child: CustomPaint(painter: _PiePainter([wins.toDouble(), losses.toDouble()], const [Colors.green, Colors.red]))),
              const SizedBox(width: 20),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('🟢 Wins: $wins', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Text('🔴 Losses: $losses', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ]),
            ]),
          ]),
        ),
        _box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('📝 Trade Journal', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...closed.reversed.take(8).map((t) {
              final double pnl = (t['pnl'] as num).toDouble();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(pnl >= 0 ? '🟢' : '🔴', style: const TextStyle(fontSize: 14)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${t['side']} ${t['pair']} • ${t['time']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12))),
                    Text(_money(pnl, sign: true), style: TextStyle(color: pnl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 12)),
                  ]),
                  const SizedBox(height: 4),
                  Text('${t['note']}', style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic)),
                ]),
              );
            }),
          ]),
        ),
      ],
      const Text('🤖 AI Commands (har pair)', style: TextStyle(color: gold, fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Kisi bhi pair par tap karo - poori detail, hold din aur checklist khulegi.', style: TextStyle(color: Colors.grey, fontSize: 12)),
      const SizedBox(height: 12),
      ...pairs.map((p) {
        final col = p.command.isEmpty ? Colors.grey : p.commandColor;
        return GestureDetector(
          onTap: () => _openDetail(p),
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12), border: Border.all(color: col, width: 2)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(p.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                Text(p.price > 0 ? p.fmt(p.price) : '--', style: const TextStyle(color: Colors.grey)),
              ]),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: col.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.command.isEmpty ? 'Loading...' : p.command, style: TextStyle(color: col, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 5),
                  Text('🧠 ${p.reason}', style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.4)),
                  const SizedBox(height: 5),
                  Text(_holdAdvice(p), style: TextStyle(color: col, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 5),
                  Text('📊 ${p.pattern}   📈 Weekly RSI: ${p.weeklyRsi.toStringAsFixed(0)}   RSI: ${p.rsi.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
              ),
            ]),
          ),
        );
      }),
    ]);
  }

  // ---------------------------------------------------------------- SETTINGS
  Widget _buildSettings() {
    final now = DateTime.now().toUtc();
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Forex Settings', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 20),
      _settingTile(Icons.account_balance_wallet, 'Account Mode', 'FOREX DEMO • Wallet ${_money(balance)} • Equity ${_money(equity)}'),
      _settingTile(Icons.access_time, 'Forex Market', forexOpenAt(now) ? 'Open 🟢 (Mon-Fri 24h)' : 'Closed 🔴 • Monday subah ~3:30 AM IST ko khulega'),
      _settingTile(Icons.notifications, 'Notifications', 'Forex alerts phone par aayenge 🔔'),
      GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
        child: _settingTile(Icons.history, 'Notification History', 'Saari alerts app me save hain • tap to open'),
      ),
      _settingTile(Icons.shield, 'Safety', 'DEMO ONLY • Broker execution connected nahi'),
      _settingTile(Icons.cloud_off, 'Cloud Automation', 'Not configured • Auto trade ke liye app open aur online honi chahiye'),
      _settingTile(Icons.timer, 'Strategy Timeframe', '15-minute candles + daily trend filter • Data provider delay kar sakta hai'),
      _settingTile(Icons.event_busy, 'Weekend Safety', 'Friday 20:30 UTC (Sat 2:00 AM IST) se pehle sab position band'),
      SwitchListTile(
        value: autoEnabled && !emergencyStop,
        activeColor: gold,
        title: const Text('Automatic Forex Trading', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        subtitle: const Text('Demo BUY / SELL / profit booking apne aap', style: TextStyle(color: Colors.grey, fontSize: 12)),
        onChanged: (v) {
          setState(() => autoEnabled = v && !emergencyStop);
          _save();
        },
      ),
      SwitchListTile(
        value: emergencyStop,
        activeColor: Colors.red,
        title: const Text('Emergency Stop', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        subtitle: const Text('Naye automatic entries turant band (open trades SL se chalte rahenge)', style: TextStyle(color: Colors.grey, fontSize: 12)),
        onChanged: (v) {
          setState(() {
            emergencyStop = v;
            if (v) autoEnabled = false;
          });
          _save();
        },
      ),
      _settingTile(Icons.security, 'Max loss per trade', '${(maxLossUsd * 100).round()}¢ (stop-loss hit hone par)'),
      Slider(
        value: maxLossUsd,
        min: 0.10,
        max: 1.00,
        divisions: 18,
        activeColor: gold,
        label: '${(maxLossUsd * 100).round()}¢',
        onChanged: (v) {
          setState(() => maxLossUsd = v);
          _save();
        },
      ),
      _settingTile(Icons.flag, 'Profit target per trade', '\$${targetUsd.toStringAsFixed(2)}  •  1:${_rr.toStringAsFixed(1)}  •  break-even ke liye ~${(maxLossUsd / (maxLossUsd + targetUsd) * 100).toStringAsFixed(0)}% trades jeetna zaruri (kharche alag)'),
      Slider(
        value: targetUsd,
        min: 0.2,
        max: 2.0,
        divisions: 18,
        activeColor: gold,
        label: '\$${targetUsd.toStringAsFixed(2)}',
        onChanged: (v) {
          setState(() => targetUsd = v);
          _save();
        },
      ),
      _settingTile(Icons.warning_amber, 'Daily loss limit', '\$${dailyLossUsd.toStringAsFixed(2)} • ${dailyLossReached ? 'LIMIT REACHED' : 'Within limit'}'),
      Slider(
        value: dailyLossUsd,
        min: 0.5,
        max: 10,
        divisions: 19,
        activeColor: gold,
        label: '\$${dailyLossUsd.toStringAsFixed(2)}',
        onChanged: (v) {
          setState(() => dailyLossUsd = v);
          _save();
        },
      ),
      _settingTile(Icons.stacked_line_chart, 'Maximum open positions', '$maxOpen'),
      Slider(
        value: maxOpen.toDouble(),
        min: 1,
        max: 5,
        divisions: 4,
        activeColor: gold,
        label: '$maxOpen',
        onChanged: (v) {
          setState(() => maxOpen = v.round());
          _save();
        },
      ),
      _settingTile(Icons.swap_vert, 'Spread (demo cost)', '${spreadPips.toStringAsFixed(1)} pips per trade'),
      Slider(
        value: spreadPips,
        min: 0.5,
        max: 3.0,
        divisions: 5,
        activeColor: gold,
        label: '${spreadPips.toStringAsFixed(1)} pips',
        onChanged: (v) {
          setState(() => spreadPips = v);
          _save();
        },
      ),
      _settingTile(Icons.speed, 'Leverage', '1:$leverage  (margin = trade size / leverage)'),
      Wrap(
        spacing: 8,
        children: [5, 10, 20, 30, 50]
            .map((x) => ChoiceChip(
                  label: Text('1:$x'),
                  selected: leverage == x,
                  selectedColor: gold,
                  labelStyle: TextStyle(color: leverage == x ? Colors.black : Colors.white),
                  backgroundColor: card,
                  onSelected: (_) {
                    setState(() => leverage = x);
                    _save();
                  },
                ))
            .toList(),
      ),
      _settingTile(Icons.calendar_month, 'Demo test duration', '${demoStartAt == null ? 0 : DateTime.now().difference(demoStartAt!).inDays} / 30 days elapsed'),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () async {
            final ok = await sendNotif('🔔 Forex Test', 'Test successful! Forex notifications working. ✅', 20999, source: 'forex');
            if (!mounted) return;
            showMsg(ok ? 'Notification post ho gaya. Notification shade check karo. 🔔' : 'Notification FAILED. App notification settings check karo.');
          },
          icon: const Icon(Icons.notifications_active, color: gold),
          label: const Text('🔔 Test Notification', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(side: const BorderSide(color: gold), padding: const EdgeInsets.all(15)),
        ),
      ),
      const SizedBox(height: 15),
      const Text('📋 My Forex Watchlist', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      ...pairs.map((p) {
        final bool locked = kFxCore.contains(p.symbol) || positions.containsKey(p.symbol);
        return Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Expanded(child: Text('💱 ${p.name}  (${p.symbol})', style: const TextStyle(color: Colors.white, fontSize: 12))),
            if (locked)
              const Icon(Icons.lock, color: Colors.grey, size: 16)
            else
              InkWell(
                onTap: () {
                  setState(() => pairs.remove(p));
                  _save();
                  showMsg('${p.name} hat gaya');
                },
                child: const Icon(Icons.close, color: Colors.red, size: 18),
              ),
          ]),
        );
      }),
      const Text('🔒 wale 8 main pairs hatte nahi (profit/loss USD me badalne ke liye zaruri hain).', style: TextStyle(color: Colors.grey, fontSize: 10)),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: _showAddPair,
          icon: const Icon(Icons.add),
          label: const Text('➕ Add Forex Pair'),
          style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black, padding: const EdgeInsets.all(12)),
        ),
      ),
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () {
            setState(() {
              balance = startingBalance;
              demoStartAt = DateTime.now();
              _dayStartEquity = startingBalance;
              positions.clear();
              trades.clear();
              _lastBar.clear();
              _lastExitMs.clear();
              equityHistory
                ..clear()
                ..add(startingBalance);
              emergencyStop = false;
            });
            _save();
            showMsg('Forex demo account reset! Wallet \$10,000 par aa gaya.');
          },
          icon: const Icon(Icons.refresh),
          label: const Text('Reset Forex Demo Account'),
          style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black, padding: const EdgeInsets.all(15)),
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }

  void _showAddPair() {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: card,
        title: const Text('➕ Add Forex Pair', style: TextStyle(color: Colors.white)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(hintText: 'Pair (jaise: EUR/CHF ya AUDJPY)', hintStyle: TextStyle(color: Colors.grey)),
          ),
          const SizedBox(height: 8),
          Text('Supported: ${kFxCurrencies.join(', ')}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            onPressed: () {
              final raw = c.text.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
              if (raw.length != 6) {
                showMsg('6 letters daalo, jaise EURCHF');
                return;
              }
              final b = raw.substring(0, 3), q = raw.substring(3);
              if (!kFxCurrencies.contains(b) || !kFxCurrencies.contains(q) || b == q) {
                showMsg('Ye currency supported nahi hai.');
                return;
              }
              final sym = '$raw=X';
              if (pairs.any((p) => p.symbol == sym)) {
                showMsg('Ye pair pehle se hai!');
                return;
              }
              Navigator.pop(ctx);
              setState(() => pairs.add(FxPair(FxPair.nameFromSymbol(sym), sym)));
              showMsg('✅ ${FxPair.nameFromSymbol(sym)} add ho gaya!');
              _save();
              unawaited(_fetchAll());
            },
            style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black),
            child: const Text('ADD'),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
//  PAINTERS
// =====================================================================
class _CandlePainter extends CustomPainter {
  final List<FxCandle> data;
  final double minPrice, range;
  _CandlePainter(this.data, this.minPrice, this.range);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final double w = size.width / data.length;
    final double body = w * 0.6;
    double y(double v) => size.height - ((v - minPrice) / range) * size.height;
    for (int i = 0; i < data.length; i++) {
      final c = data[i];
      final double x = i * w + w / 2;
      final Color color = c.close >= c.open ? Colors.green : Colors.red;
      canvas.drawLine(Offset(x, y(c.high)), Offset(x, y(c.low)), Paint()..color = color..strokeWidth = 1);
      final double top = math.min(y(c.open), y(c.close));
      double h = (y(c.open) - y(c.close)).abs();
      if (h < 1) h = 1;
      canvas.drawRect(Rect.fromLTWH(x - body / 2, top, body, h), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _LinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  _LinePainter(this.values, this.lineColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final double minV = values.reduce(math.min);
    final double maxV = values.reduce(math.max);
    double range = maxV - minV;
    if (range == 0) range = 1;
    final line = Paint()..color = lineColor..strokeWidth = 2..style = PaintingStyle.stroke;
    final fill = Paint()..color = lineColor.withOpacity(0.15)..style = PaintingStyle.fill;
    final path = Path();
    final fillPath = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = (i / (values.length - 1)) * size.width;
      final double y = size.height - ((values[i] - minV) / range) * size.height * 0.9 - size.height * 0.05;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();
    canvas.drawPath(fillPath, fill);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _PiePainter extends CustomPainter {
  final List<double> parts;
  final List<Color> colors;
  _PiePainter(this.parts, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final double total = parts.fold<double>(0, (a, b) => a + b);
    final double d = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    if (total <= 0) {
      canvas.drawCircle(center, d / 2, Paint()..color = Colors.grey.withOpacity(0.25));
      return;
    }
    final rect = Rect.fromCenter(center: center, width: d, height: d);
    double start = -math.pi / 2;
    for (int i = 0; i < parts.length; i++) {
      if (parts[i] <= 0) continue;
      final double sweep = (parts[i] / total) * 2 * math.pi;
      canvas.drawArc(rect, start, sweep, true, Paint()..color = colors[i]..style = PaintingStyle.fill);
      start += sweep;
    }
    canvas.drawCircle(center, d * 0.30, Paint()..color = const Color(0xFF1C212E));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
