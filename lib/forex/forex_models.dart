// lib/forex/forex_models.dart
import 'package:flutter/material.dart';

class FxCandle {
  final double open, high, low, close;
  const FxCandle(this.open, this.high, this.low, this.close);
}

/// [display name, Yahoo symbol]
const List<List<String>> kFxDefaults = [
  ['EUR/USD', 'EURUSD=X'],
  ['GBP/USD', 'GBPUSD=X'],
  ['USD/JPY', 'USDJPY=X'],
  ['AUD/USD', 'AUDUSD=X'],
  ['USD/CAD', 'USDCAD=X'],
  ['USD/CHF', 'USDCHF=X'],
  ['NZD/USD', 'NZDUSD=X'],
  ['USD/INR', 'USDINR=X'],
  ['EUR/GBP', 'EURGBP=X'],
  ['EUR/JPY', 'EURJPY=X'],
  ['GBP/JPY', 'GBPJPY=X'],
];

/// These 8 pairs are always kept: they are needed to convert any profit/loss to USD.
const Set<String> kFxCore = {
  'EURUSD=X',
  'GBPUSD=X',
  'USDJPY=X',
  'AUDUSD=X',
  'USDCAD=X',
  'USDCHF=X',
  'NZDUSD=X',
  'USDINR=X',
};

/// Currencies that can be used when adding a custom pair.
const Set<String> kFxCurrencies = {'USD', 'EUR', 'GBP', 'JPY', 'AUD', 'NZD', 'CAD', 'CHF', 'INR'};

class FxPair {
  final String name;
  final String symbol;

  double price = 0;
  double prevClose = 0;
  double rsi = 50, weeklyRsi = 50, ma20 = 0, ema9 = 0, ema20 = 0, ema50 = 0, macd = 0;
  int dataPoints = 0;
  int backtestScore = 0;
  String pattern = '...';
  String command = '';
  Color commandColor = Colors.grey;
  String reason = '';
  String prevCommand = '';
  String status = 'Loading...';
  List<FxCandle> candles = [];
  List<double> m15Closes = [];
  List<double> m15Highs = [];
  List<double> m15Lows = [];
  List<int> m15Times = [];
  int lastFetchMs = 0;
  int lastTradeSec = 0;

  FxPair(this.name, this.symbol);

  String get base => symbol.substring(0, 3);
  String get quote => symbol.substring(3, 6);
  double get pip => (quote == 'JPY' || quote == 'INR') ? 0.01 : 0.0001;
  int get decimals => pip == 0.01 ? 3 : 5;
  double get changePct => prevClose > 0 ? (price - prevClose) / prevClose * 100 : 0;
  String fmt(double v) => v.toStringAsFixed(decimals);

  static String nameFromSymbol(String s) => '${s.substring(0, 3)}/${s.substring(3, 6)}';
}

class FxPosition {
  final String symbol;
  final String name;
  final int dir; // 1 = BUY (long), -1 = SELL (short)
  final double units;
  final double entry;
  double sl;
  final double tp;
  final double risk; // price distance between entry and the first stop loss
  final int openMs;
  final bool auto;
  final double quoteUsd; // USD value of 1 quote-currency unit when the trade was opened
  int checkedSec;

  FxPosition({
    required this.symbol,
    required this.name,
    required this.dir,
    required this.units,
    required this.entry,
    required this.sl,
    required this.tp,
    required this.risk,
    required this.openMs,
    required this.auto,
    required this.quoteUsd,
    required this.checkedSec,
  });

  String get side => dir == 1 ? 'BUY' : 'SELL';

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'name': name,
        'dir': dir,
        'units': units,
        'entry': entry,
        'sl': sl,
        'tp': tp,
        'risk': risk,
        'openMs': openMs,
        'auto': auto,
        'quoteUsd': quoteUsd,
        'checkedSec': checkedSec,
      };

  factory FxPosition.fromJson(Map<String, dynamic> j) => FxPosition(
        symbol: j['symbol'].toString(),
        name: j['name'].toString(),
        dir: (j['dir'] as num).toInt(),
        units: (j['units'] as num).toDouble(),
        entry: (j['entry'] as num).toDouble(),
        sl: (j['sl'] as num).toDouble(),
        tp: (j['tp'] as num).toDouble(),
        risk: (j['risk'] as num).toDouble(),
        openMs: (j['openMs'] as num).toInt(),
        auto: j['auto'] == true,
        quoteUsd: (j['quoteUsd'] as num?)?.toDouble() ?? 1.0,
        checkedSec: (j['checkedSec'] as num?)?.toInt() ?? ((j['openMs'] as num).toInt() ~/ 1000),
      );
}
