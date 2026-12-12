import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin notifPlugin = FlutterLocalNotificationsPlugin();

Future<void> initNotifications() async {
  try {
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings settings = InitializationSettings(android: androidSettings);
    await notifPlugin.initialize(settings);
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }
}

Future<void> requestPermission() async {
  try {
    await notifPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  } catch (e) {
    debugPrint('Permission request failed: $e');
  }
}

Future<void> sendNotif(String title, String body, int id) async {
  const AndroidNotificationDetails details = AndroidNotificationDetails(
    'share_safer_channel',
    'Share Safer AI',
    channelDescription: 'Trading alerts',
    importance: Importance.max,
    priority: Priority.high,
    enableVibration: true,
    playSound: true,
  );
  try {
    await notifPlugin.show(id, title, body, NotificationDetails(android: details));
  } catch (e) {
    debugPrint('Notification failed: $e');
  }
}

class BlinkBox extends StatefulWidget {
  final Widget child;
  final bool shouldBlink;
  const BlinkBox({super.key, required this.child, required this.shouldBlink});
  @override
  State<BlinkBox> createState() => _BlinkBoxState();
}

class _BlinkBoxState extends State<BlinkBox> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(duration: const Duration(milliseconds: 600), vsync: this);
    _opacity = Tween<double>(begin: 1.0, end: 0.3).animate(_ctrl);
    if (widget.shouldBlink) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(BlinkBox old) {
    super.didUpdateWidget(old);
    if (widget.shouldBlink && !_ctrl.isAnimating) _ctrl.repeat(reverse: true);
    else if (!widget.shouldBlink && _ctrl.isAnimating) { _ctrl.stop(); _ctrl.value = 1.0; }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (!widget.shouldBlink) return widget.child;
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  runApp(const ShareSaferApp());
}

class CandleData {
  final double x, open, close, high, low;
  CandleData({required this.x, required this.open, required this.close, required this.high, required this.low});
}

class _CandlePainter extends CustomPainter {
  final List<CandleData> data;
  final double minPrice, range;
  _CandlePainter(this.data, this.minPrice, this.range);
  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    double candleWidth = size.width / data.length;
    double bodyWidth = candleWidth * 0.6;
    for (int i = 0; i < data.length; i++) {
      CandleData c = data[i];
      double x = i * candleWidth + candleWidth / 2;
      bool isGreen = c.close >= c.open;
      Color color = isGreen ? Colors.green : Colors.red;
      double highY = size.height - ((c.high - minPrice) / range) * size.height;
      double lowY = size.height - ((c.low - minPrice) / range) * size.height;
      double openY = size.height - ((c.open - minPrice) / range) * size.height;
      double closeY = size.height - ((c.close - minPrice) / range) * size.height;
      Paint wickPaint = Paint()..color = color..strokeWidth = 1;
      canvas.drawLine(Offset(x, highY), Offset(x, lowY), wickPaint);
      double bodyTop = openY < closeY ? openY : closeY;
      double bodyHeight = (openY - closeY).abs();
      if (bodyHeight < 1) bodyHeight = 1;
      Paint bodyPaint = Paint()..color = color;
      canvas.drawRect(Rect.fromLTWH(x - bodyWidth / 2, bodyTop, bodyWidth, bodyHeight), bodyPaint);
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _PieChartPainter extends CustomPainter {
  final List<double> percentages;
  final List<Color> colors;
  _PieChartPainter(this.percentages, this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    double total = percentages.fold(0, (a, b) => a + b);
    if (total == 0) return;
    double startAngle = -math.pi / 2;
    Rect rect = Rect.fromLTWH(0, 0, size.width, size.height);
    for (int i = 0; i < percentages.length; i++) {
      double sweepAngle = (percentages[i] / total) * 2 * math.pi;
      Paint paint = Paint()..color = colors[i]..style = PaintingStyle.fill;
      canvas.drawArc(rect, startAngle, sweepAngle, true, paint);
      startAngle += sweepAngle;
    }
    Paint centerPaint = Paint()..color = const Color(0xFF0B0E14);
    canvas.drawCircle(Offset(size.width / 2, size.height / 2), size.width * 0.5, centerPaint);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

const List<String> motivationalMessages = [
  "📚 Market band hai, lekin tera dimaag khula hai. Aaj kuch naya seekh!",
  "🎯 Har bade trader ne chhote waqt me mehnat ki hai. Tu bhi kar raha hai!",
  "💪 Aaj virtual practice kar, kal real profit kama!",
  "🧠 Market wait karta hai, lekin tera waqt nahi. Aaj strategy bana!",
  "🔥 Jo log market band hone par bhi seekhte hain, wahi kal jeette hain!",
  "⭐ Tera ₹50,000 ka wallet teri mehnat ka proof hai. Aage badh!",
  "📈 Har loss ek lesson hai. Har profit ek motivation. Dono se seekh!",
  "🏆 Champions wo nahi jo kabhi haare nahi, wo hain jo kabhi haare nahi maane!",
  "🎓 Aaj 1 ghanta RSI padh le, kal 1 lakh kama lega!",
  "💎 Diamond bhi pressure me banta hai. Tu bhi ban raha hai!",
  "🚀 Tera app ban gaya, ab tera dimaag banao. Padhai jari rakho!",
  "🌟 Market roz khulta hai, lekin mauka sirf unhe milta hai jo ready hote hain!",
];

enum TradingMode { ultraSafe, balanced, aggressive }

class ShareSaferApp extends StatelessWidget {
  const ShareSaferApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Share Safer AI Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(scaffoldBackgroundColor: const Color(0xFF0B0E14), useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  double virtualBalance = 50000.00;
  final double startingBalance = 50000.00;
  double sessionStartBalance = 50000.00;
  DateTime? sessionStartTime;
  final Map<String, Map<String, double>> holdings = {};
  final List<Map<String, dynamic>> trades = [];
  
  // PRO Features
  String marketMood = 'Checking...';
  Color moodColor = Colors.grey;

  final List<Map<String, dynamic>> stocks = [
    {'name': 'NIFTY 50', 'symbol': '^NSEI', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'BANK NIFTY', 'symbol': '^NSEBANK', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'RELIANCE', 'symbol': 'RELIANCE.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'TCS', 'symbol': 'TCS.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'INFOSYS', 'symbol': 'INFY.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'HDFC BANK', 'symbol': 'HDFCBANK.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'volume': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
  ];

  Timer? _timer;
  bool isMarketOpen = false;
  String marketStatus = 'Checking...';
  String randomMotivation = '';
  TradingMode currentMode = TradingMode.ultraSafe;
  bool _marketOpenNotified = false;
  final Map<String, bool> _targetNotified = {};
  final Map<String, bool> _slNotified = {};
  bool _notifReady = false;

  @override
  void initState() {
    super.initState();
    sessionStartTime = DateTime.now();
    randomMotivation = motivationalMessages[DateTime.now().millisecondsSinceEpoch % motivationalMessages.length];
    _notifReady = true;
    requestPermission();
    checkMarketStatus();
    fetchMarketData();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      checkMarketStatus();
      fetchMarketData();
      checkAlerts();
    });
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void checkAlerts() {
    for (var s in stocks) {
      String sym = s['symbol'];
      if (holdings.containsKey(sym)) {
        double current = s['price'];
        double target = holdings[sym]!['target'] ?? 0;
        double sl = holdings[sym]!['sl'] ?? 0;
        if (target > 0 && current >= target && _targetNotified[sym] != true) {
          _targetNotified[sym] = true;
          sendNotif('🎯 TARGET HIT! ${s['name']}', 'Price ₹${current.toStringAsFixed(0)} pahunch gaya! Abhi SELL karo!', 1000 + stocks.indexOf(s));
        }
        if (sl > 0 && current <= sl && _slNotified[sym] != true) {
          _slNotified[sym] = true;
          sendNotif('🛑 SL HIT! ${s['name']}', 'Price ₹${current.toStringAsFixed(0)} tak gir gaya! Abhi SELL karo!', 2000 + stocks.indexOf(s));
        }
      }
    }
  }

  Color getSignalColor(String signal) {
    if (signal.contains('BUY')) return Colors.green;
    if (signal.contains('SELL')) return Colors.red;
    if (signal.contains('HOLD')) return Colors.orange;
    return Colors.grey;
  }

  double getProfitTargetPercent() {
    switch (currentMode) {
      case TradingMode.ultraSafe: return 1.0;
      case TradingMode.balanced: return 2.0;
      case TradingMode.aggressive: return 3.0;
    }
  }

  String getModeName() {
    switch (currentMode) {
      case TradingMode.ultraSafe: return 'Ultra Safe (1%)';
      case TradingMode.balanced: return 'Balanced (2%)';
      case TradingMode.aggressive: return 'Aggressive (3%)';
    }
  }

  // PRO Feature: Candlestick Pattern Detection
  String detectPattern(List<CandleData> candles) {
    if (candles.length < 2) return "Data kam hai";
    var c = candles.last;
    double body = (c.close - c.open).abs();
    double range = c.high - c.low;
    if (range == 0) return "Doji (Indecision) ⚖️";
    if (body < range * 0.1) return "Doji (Indecision) ⚖️";
    double lowerWick = math.min(c.open, c.close) - c.low;
    double upperWick = c.high - math.max(c.open, c.close);
    if (lowerWick > body * 2 && upperWick < body * 0.5) return "Hammer (Bullish) 🔨";
    if (upperWick > body * 2 && lowerWick < body * 0.5) return "Shooting Star (Bearish) 🌠";
    if (c.close > c.open && c.close > candles[candles.length-2].close) return "Green Momentum 🟢";
    if (c.close < c.open && c.close < candles[candles.length-2].close) return "Red Momentum 🔴";
    return "Normal Candle ➖";
  }

  // PRO Feature: AI Hindi Explanation
  String generateAiReason(String command, double rsi, double weeklyRsi, String pattern, int score) {
    String reason = "";
    if (command.contains('BUY')) {
      reason = "Bhai, RSI $rsi (Sasta hai) + Weekly Trend ${weeklyRsi < 50 ? 'Accha' : 'Average'} hai. Pattern: $pattern. Backtest: $score% safe. Isliye BUY kar!";
    } else if (command.contains('SELL')) {
      reason = "Bhai, RSI $rsi (Mehenga/Gir raha hai). Pattern: $pattern. Market risk me hai. Isliye SELL kar ya mat kharid!";
    } else {
      reason = "Bhai, RSI $rsi (Normal zone me hai). Pattern: $pattern. Koi clear signal nahi. Wait kar, jaldi mat kar!";
    }
    return reason;
  }

  void generateCommand(Map<String, dynamic> stock) {
    double rsi = stock['rsi'] ?? 50.0;
    double weeklyRsi = stock['weeklyRsi'] ?? 50.0;
    double price = stock['price'] ?? 0.0;
    double ma20 = stock['ma20'] ?? 0.0;
    int backtestScore = stock['backtestScore'] ?? 0;
    String pattern = stock['pattern'] ?? '...';
    
    String command = '';
    Color commandColor = Colors.grey;
    
    // Multi-Timeframe Logic
    bool weeklyUptrend = weeklyRsi > 40 && weeklyRsi < 60; 
    bool dailyUptrend = price > ma20;

    if (rsi < 30 && dailyUptrend && backtestScore >= 60) {
      command = '🟢 STRONG BUY NOW!';
      commandColor = Colors.green;
    } else if (rsi < 35 && (dailyUptrend || weeklyUptrend)) {
      command = '🟢 BUY NOW';
      commandColor = Colors.green;
    } else if (rsi > 70 || (price < ma20 && ma20 > 0)) {
      command = '🔴 SELL NOW!';
      commandColor = Colors.red;
    } else {
      command = '🟡 HOLD';
      commandColor = Colors.orange;
    }

    String prev = stock['prevCommand'] ?? '';
    if (prev.isNotEmpty && prev != command && _notifReady) {
      sendNotif('🤖 AI Update: ${stock['name']}', 'Naya command: $command', 3000 + stocks.indexOf(stock));
    }

    stock['command'] = command;
    stock['commandColor'] = commandColor;
    stock['commandReason'] = generateAiReason(command, rsi, weeklyRsi, pattern, backtestScore);
    stock['prevCommand'] = command;
  }

  int calculateBacktestScore(List<double> closes, List<double> prices) {
    if (closes.length < 15) return 50;
    int successCount = 0;
    int totalSignals = 0;
    for (int i = 14; i < closes.length - 1; i++) {
      double gainSum = 0, lossSum = 0;
      for (int j = i - 13; j <= i; j++) {
        double change = closes[j] - closes[j - 1];
        if (change > 0) gainSum += change; else lossSum += change.abs();
      }
      double avgGain = gainSum / 14;
      double avgLoss = lossSum / 14;
      double rsi = avgLoss == 0 ? 100 : 100 - (100 / (1 + avgGain / avgLoss));
      if (rsi < 30) {
        totalSignals++;
        if (i + 3 < closes.length && closes[i + 3] > closes[i]) successCount++;
      }
    }
    if (totalSignals == 0) return 50;
    return ((successCount / totalSignals) * 100).round();
  }

  double calculateRSI(List<double> prices, int period) {
    if (prices.length < period + 1) return 50.0;
    double gainSum = 0, lossSum = 0;
    for (int i = prices.length - period; i < prices.length; i++) {
      double change = prices[i] - prices[i - 1];
      if (change > 0) gainSum += change; else lossSum += change.abs();
    }
    double avgGain = gainSum / period;
    double avgLoss = lossSum / period;
    if (avgLoss == 0) return 100.0;
    double rs = avgGain / avgLoss;
    return 100 - (100 / (1 + rs));
  }

  double calculateMA20(List<double> closes) {
    if (closes.length < 20) return closes.isEmpty ? 0 : closes.last;
    double sum = 0;
    for (int i = closes.length - 20; i < closes.length; i++) sum += closes[i];
    return sum / 20;
  }

  String getActionAdvice(String command, double rsi, bool isHolding) {
    if (command.contains('SELL')) {
      if (isHolding) return "🔴 ABHI SELL KARO";
      return "⚪ Tumhare paas nahi hai - ignore karo";
    } else if (command.contains('BUY')) {
      if (isHolding) return "🟢 Pehle SELL karo";
      return "🟢 Abhi BUY karo";
    } else {
      if (!isHolding) return "⚪ Abhi mat kharid - wait kar";
      if (rsi < 30) return "5-7 din hold karo (Sasta hai)";
      if (rsi < 50) return "3-4 din hold karo (Stable)";
      if (rsi < 70) return "1-2 din hold karo (Trend accha)";
      return "🔴 ABHI SELL KARO";
    }
  }

  void checkMarketStatus() {
    DateTime now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    int day = now.weekday;
    int totalMinutes = now.hour * 60 + now.minute;
    int openMinutes = 9 * 60 + 15;
    int closeMinutes = 15 * 60 + 30;
    bool wasOpen = isMarketOpen;
    if (day >= 1 && day <= 5 && totalMinutes >= openMinutes && totalMinutes <= closeMinutes) {
      _safeSetState(() { isMarketOpen = true; marketStatus = 'Market Open 🟢'; });
      if (!wasOpen && !_marketOpenNotified && _notifReady) {
        _marketOpenNotified = true;
        sendNotif('📊 Market Khul Gaya!', 'Abhi trading shuru karo. AI commands check karo.', 9999);
      }
    } else {
      _safeSetState(() {
        isMarketOpen = false;
        if (day == 6 || day == 7) marketStatus = 'Weekend - Market Band 🔴';
        else if (totalMinutes < openMinutes) marketStatus = 'Abhi Khula Nahi (9:15 AM) 🔴';
        else marketStatus = 'Band Ho Gaya (3:30 PM) 🔴';
      });
      if (wasOpen) _marketOpenNotified = false;
    }
  }

  bool _fetching = false;

  Future<void> fetchMarketData() async {
    if (_fetching) return;
    _fetching = true;
    try {
      for (var stock in stocks) {
        if (!mounted) return;
        try {
          final url = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(stock['symbol'])}?interval=1d&range=6mo');
          final response = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 15));
          if (response.statusCode != 200) {
            if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'Error ❌');
            continue;
          }
          final data = json.decode(response.body);
          final result = data['chart']['result'][0];
          final quote = result['indicators']['quote'][0];
          final double price = (result['meta']['regularMarketPrice'] as num).toDouble();
          final List<dynamic> closes = quote['close'] ?? [];
          final List<dynamic> opens = quote['open'] ?? [];
          final List<dynamic> highs = quote['high'] ?? [];
          final List<dynamic> lows = quote['low'] ?? [];
          final List<double> validCloses = closes.whereType<num>().map((e) => e.toDouble()).toList();
          
          // PRO: Weekly RSI
          List<double> weeklyCloses = [];
          for(int i=0; i<validCloses.length; i+=5) { if(i < validCloses.length) weeklyCloses.add(validCloses[i]); }
          double weeklyRsi = calculateRSI(weeklyCloses, 14);

          final double rsi = calculateRSI(validCloses, 14);
          final double ma20 = calculateMA20(validCloses);
          final int backtestScore = calculateBacktestScore(validCloses, validCloses);
          
          String signal = 'HOLD 🟡';
          if (rsi < 30) signal = 'STRONG BUY 🟢';
          if (rsi > 70) signal = 'STRONG SELL 🔴';
          
          final List<CandleData> candles = [];
          final int len = closes.length;
          final int start = len > 30 ? len - 30 : 0;
          for (int i = start; i < len; i++) {
            if (closes[i] is num && opens[i] is num && highs[i] is num && lows[i] is num) {
              candles.add(CandleData(x: (i - start).toDouble(), open: (opens[i] as num).toDouble(), close: (closes[i] as num).toDouble(), high: (highs[i] as num).toDouble(), low: (lows[i] as num).toDouble()));
            }
          }
          
          String pattern = detectPattern(candles);

          // PRO: Market Mood
          if (stock['symbol'] == '^NSEI' && validCloses.length > 1) {
            double prevClose = validCloses[validCloses.length - 2];
            double changePercent = ((price - prevClose) / prevClose) * 100;
            if (changePercent > 1.0) { marketMood = 'GREED 🟢'; moodColor = Colors.green; }
            else if (changePercent < -1.0) { marketMood = 'FEAR 🔴'; moodColor = Colors.red; }
            else { marketMood = 'NEUTRAL 🟡'; moodColor = Colors.orange; }
          }

          _safeSetState(() {
            stock['price'] = price;
            stock['rsi'] = rsi;
            stock['weeklyRsi'] = weeklyRsi;
            stock['ma20'] = ma20;
            stock['volume'] = 0;
            stock['signal'] = signal;
            stock['candles'] = candles;
            stock['backtestScore'] = backtestScore;
            stock['pattern'] = pattern;
            generateCommand(stock);
          });
        } catch (e) {
          debugPrint('Fetch error ${stock['symbol']}: $e');
          if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'Error ❌');
        }
      }
    } finally {
      _fetching = false;
    }
  }

  double get holdingsValue {
    double total = 0;
    for (var stock in stocks) {
      String sym = stock['symbol'];
      if (holdings.containsKey(sym)) total += holdings[sym]!['qty']! * stock['price'];
    }
    return total;
  }

  double get totalPL => virtualBalance + holdingsValue - startingBalance;
  double get todayPL => virtualBalance + holdingsValue - sessionStartBalance;

  // PRO: Smart Quantity Calculator
  double calculateSmartQty(double price) {
    double riskPerTrade = virtualBalance * 0.02;
    double slDistance = price * 0.003;
    double qty = riskPerTrade / slDistance;
    if (qty < 1) return 1;
    if (qty * price > virtualBalance) {
      qty = virtualBalance / price;
    }
    return qty.floorToDouble();
  }

  void _showPortfolioDetail() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0B0E14),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(20),
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[800], borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 15),
              const Text("📊 Portfolio Details", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(child: _miniStat('Invested', '₹${(startingBalance - virtualBalance).toStringAsFixed(0)}')),
                Expanded(child: _miniStat('Current', '₹${(virtualBalance + holdingsValue).toStringAsFixed(0)}')),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _miniStat('Today P/L', '${todayPL >= 0 ? "+" : ""}₹${todayPL.toStringAsFixed(0)}', color: todayPL >= 0 ? Colors.green : Colors.red)),
                Expanded(child: _miniStat('Total P/L', '${totalPL >= 0 ? "+" : ""}₹${totalPL.toStringAsFixed(0)}', color: totalPL >= 0 ? Colors.green : Colors.red)),
              ]),
              const SizedBox(height: 20),
              const Text("📋 Holdings Details", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Expanded(
                child: holdings.isEmpty
                    ? const Center(child: Text("Kuch hold nahi kar rahe", style: TextStyle(color: Colors.grey)))
                    : ListView(
                        children: holdings.keys.map((sym) {
                          Map<String, dynamic> stock = stocks.firstWhere((s) => s['symbol'] == sym, orElse: () => <String, dynamic>{});
                          if (stock.isEmpty) return const SizedBox.shrink();
                          double qty = holdings[sym]!['qty']!;
                          double avg = holdings[sym]!['avg']!;
                          double target = holdings[sym]!['target'] ?? 0;
                          double sl = holdings[sym]!['sl'] ?? 0;
                          double current = stock['price'] ?? 0;
                          double invested = avg * qty;
                          double currentValue = current * qty;
                          double pl = currentValue - invested;
                          double plPercent = invested > 0 ? (pl / invested) * 100 : 0;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(10)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                Text(stock['name'] ?? sym, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                                Text(pl >= 0 ? '+₹${pl.toStringAsFixed(0)}' : '₹${pl.toStringAsFixed(0)}', style: TextStyle(color: pl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold)),
                              ]),
                              const SizedBox(height: 8),
                              Row(children: [
                                Expanded(child: _detailRow('Qty', '$qty units')),
                                Expanded(child: _detailRow('Avg', '₹${avg.toStringAsFixed(0)}')),
                              ]),
                              const SizedBox(height: 5),
                              Row(children: [
                                Expanded(child: _detailRow('Current', '₹${current.toStringAsFixed(0)}')),
                                Expanded(child: _detailRow('P/L %', '${plPercent.toStringAsFixed(1)}%', color: pl >= 0 ? Colors.green : Colors.red)),
                              ]),
                              const SizedBox(height: 5),
                              Row(children: [
                                Expanded(child: _detailRow('Invested', '₹${invested.toStringAsFixed(0)}')),
                                Expanded(child: _detailRow('Value', '₹${currentValue.toStringAsFixed(0)}')),
                              ]),
                              if (target > 0 || sl > 0) const SizedBox(height: 5),
                              if (target > 0 || sl > 0) Row(children: [
                                if (target > 0) Expanded(child: _detailRow('Target', '₹${target.toStringAsFixed(0)}', color: Colors.green)),
                                if (sl > 0) Expanded(child: _detailRow('Stop Loss', '₹${sl.toStringAsFixed(0)}', color: Colors.red)),
                              ]),
                            ]),
                          );
                        }).toList(),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value, {Color? color}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
      Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
    ]);
  }

  void _showWalletDetails() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C212E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[800], borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 20),
              const Text("Portfolio Summary", style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              _summaryRow("Total Cash", "₹${virtualBalance.toStringAsFixed(0)}"),
              const SizedBox(height: 10),
              _summaryRow("Holdings Value", "₹${holdingsValue.toStringAsFixed(0)}"),
              const Divider(color: Colors.grey),
              _summaryRow("Total Value", "₹${(virtualBalance + holdingsValue).toStringAsFixed(0)}", isBold: true),
              _summaryRow("Total P/L", "${totalPL >= 0 ? '+' : ''}₹${totalPL.toStringAsFixed(0)}", color: totalPL >= 0 ? Colors.green : Colors.red, isBold: true),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () { Navigator.pop(ctx); setState(() => _selectedIndex = 3); },
                  icon: const Icon(Icons.smart_toy),
                  label: const Text("Ask AI Assistant"),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black, padding: const EdgeInsets.all(15)),
                ),
              )
            ],
          ),
        );
      },
    );
  }

  Widget _summaryRow(String label, String value, {Color? color, bool isBold = false}) {
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text(label, style: TextStyle(color: Colors.grey, fontSize: 14, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
      Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 16, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
    ]);
  }

  void showMotivationPopup() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C212E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [Icon(Icons.lightbulb, color: Color(0xFFD4AF37), size: 30), SizedBox(width: 10), Text('Market Band Hai!', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold))]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(marketStatus, style: const TextStyle(color: Colors.grey, fontSize: 14)),
          const SizedBox(height: 20),
          Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD4AF37), width: 1)), child: Text(randomMotivation, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500, height: 1.5))),
          const SizedBox(height: 15),
          const Text('⏰ Market Time: 9:15 AM - 3:30 PM (Mon-Fri)', style: TextStyle(color: Colors.grey, fontSize: 12)),
        ]),
        actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black), child: const Text('SAMAJH GAYA! 💪'))],
      ),
    );
  }

  void quickBuy(String stockName, String symbol, double price) {
    if (!isMarketOpen) { showMotivationPopup(); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    double qty = calculateSmartQty(price);
    double total = price * qty;
    if (total > virtualBalance) { showMsg('Wallet me ₹${total.toStringAsFixed(0)} nahi hai!'); return; }
    double targetPercent = getProfitTargetPercent();
    double target = price * (1 + targetPercent / 100);
    double sl = price * 0.997;
    _targetNotified[symbol] = false;
    _slNotified[symbol] = false;
    setState(() {
      virtualBalance -= total;
      holdings[symbol] = {'qty': qty, 'avg': price, 'target': target, 'sl': sl, 'buyTime': DateTime.now().millisecondsSinceEpoch.toDouble()};
      trades.add({'type': 'BUY', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'time': DateTime.now().toString().substring(0, 16), 'note': 'Auto BUY - ${getModeName()}'});
    });
    showMsg('✅ BUY $qty units @ ₹${price.toStringAsFixed(0)} | Target: ₹${target.toStringAsFixed(0)}, SL: ₹${sl.toStringAsFixed(0)}');
    sendNotif('✅ BUY: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\nTarget: ₹${target.toStringAsFixed(0)} | SL: ₹${sl.toStringAsFixed(0)}', 5000 + stocks.indexWhere((s) => s['symbol'] == symbol));
  }

  void quickSell(String stockName, String symbol, double price) {
    if (!isMarketOpen) { showMotivationPopup(); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    double heldQty = holdings[symbol]?['qty'] ?? 0;
    if (heldQty <= 0) { showMsg('⚠️ Tumhare paas $stockName nahi hai!'); return; }
    double avgBuy = holdings[symbol]!['avg']!;
    double profit = (price - avgBuy) * heldQty;
    double total = price * heldQty;
    setState(() {
      virtualBalance += total;
      holdings.remove(symbol);
      trades.add({'type': 'SELL', 'stock': stockName, 'price': price, 'qty': heldQty, 'total': total, 'profit': profit, 'time': DateTime.now().toString().substring(0, 16), 'note': 'Auto SELL - ${getModeName()}'});
    });
    String pText = profit >= 0 ? '📈 PROFIT +₹${profit.toStringAsFixed(0)}' : '📉 LOSS ₹${profit.toStringAsFixed(0)}';
    showMsg('✅ SELL ho gaya! $pText');
    sendNotif(profit >= 0 ? '💰 PROFIT: $stockName' : '📉 LOSS: $stockName', '$heldQty units @ ₹${price.toStringAsFixed(0)}\n$pText', 6000 + stocks.indexWhere((s) => s['symbol'] == symbol));
  }

  void showTradeDialog(String stockName, String symbol, double price, String type) {
    if (!isMarketOpen) { showMotivationPopup(); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    final TextEditingController qtyController = TextEditingController();
    final TextEditingController targetController = TextEditingController();
    final TextEditingController slController = TextEditingController();
    final TextEditingController noteController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C212E),
        title: Text('$type • $stockName', style: const TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Live Price: ₹${price.toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 15),
            TextField(controller: qtyController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Quantity (Units)', hintStyle: TextStyle(color: Colors.grey), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))))),
            const SizedBox(height: 10),
            TextField(controller: targetController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Target Price (Optional)', hintStyle: TextStyle(color: Colors.green), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.green)))),
            const SizedBox(height: 10),
            TextField(controller: slController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Stop Loss (Optional)', hintStyle: TextStyle(color: Colors.red), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.red)))),
            const SizedBox(height: 10),
            TextField(controller: noteController, maxLines: 2, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Trade Reason (Optional)', hintStyle: TextStyle(color: Colors.grey), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL', style: TextStyle(color: Colors.grey))),
          ElevatedButton(onPressed: () {
            double qty = double.tryParse(qtyController.text) ?? 0;
            double target = double.tryParse(targetController.text) ?? 0;
            double sl = double.tryParse(slController.text) ?? 0;
            String note = noteController.text.trim();
            if (qty <= 0) { showMsg('Quantity daalo pehle!'); return; }
            Navigator.pop(ctx);
            executeTrade(stockName, symbol, price, qty, type, target, sl, note);
          }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black), child: const Text('CONFIRM')),
        ],
      ),
    );
  }

  void executeTrade(String stockName, String symbol, double price, double qty, String type, double target, double sl, String note) {
    if (!isMarketOpen) { showMotivationPopup(); return; }
    double total = price * qty;
    if (type == 'BUY') {
      if (total > virtualBalance) { showMsg('Wallet me ₹${total.toStringAsFixed(0)} nahi hai!'); return; }
      _targetNotified[symbol] = false;
      _slNotified[symbol] = false;
      setState(() {
        virtualBalance -= total;
        if (holdings.containsKey(symbol)) {
          double oldQty = holdings[symbol]!['qty']!; double oldAvg = holdings[symbol]!['avg']!;
          double newQty = oldQty + qty; double newAvg = (oldQty * oldAvg + qty * price) / newQty;
          holdings[symbol] = {'qty': newQty, 'avg': newAvg, 'target': target > 0 ? target : (holdings[symbol]!['target'] ?? 0), 'sl': sl > 0 ? sl : (holdings[symbol]!['sl'] ?? 0)};
        } else { holdings[symbol] = {'qty': qty, 'avg': price, 'target': target, 'sl': sl}; }
        trades.add({'type': 'BUY', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'time': DateTime.now().toString().substring(0, 16), 'note': note});
      });
      showMsg('✅ BUY ho gaya! ₹${total.toStringAsFixed(0)} wallet se kata.');
      sendNotif('✅ BUY: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\nTotal: ₹${total.toStringAsFixed(0)}', 5000 + stocks.indexWhere((s) => s['symbol'] == symbol));
    } else {
      double heldQty = holdings[symbol]?['qty'] ?? 0;
      if (heldQty < qty) { showMsg('⚠️ Tumhare paas sirf $heldQty units hain $stockName ke!'); return; }
      double avgBuy = holdings[symbol]!['avg']!;
      double profit = (price - avgBuy) * qty;
      setState(() {
        virtualBalance += total;
        double newQty = heldQty - qty;
        if (newQty <= 0) { holdings.remove(symbol); } else { holdings[symbol] = {'qty': newQty, 'avg': avgBuy, 'target': target > 0 ? target : (holdings[symbol]!['target'] ?? 0), 'sl': sl > 0 ? sl : (holdings[symbol]!['sl'] ?? 0)}; }
        trades.add({'type': 'SELL', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'profit': profit, 'time': DateTime.now().toString().substring(0, 16), 'note': note});
      });
      String pText = profit >= 0 ? '📈 PROFIT +₹${profit.toStringAsFixed(0)}' : '📉 LOSS ₹${profit.toStringAsFixed(0)}';
      showMsg('✅ SELL ho gaya! ₹${total.toStringAsFixed(0)} wallet me aaya. $pText');
      sendNotif(profit >= 0 ? '💰 PROFIT: $stockName' : '📉 LOSS: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\n$pText', 6000 + stocks.indexWhere((s) => s['symbol'] == symbol));
    }
  }

  void showMsg(String text) { if (!mounted) return; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text))); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        elevation: 0,
        title: Row(children: [
          const Icon(Icons.trending_up, color: Color(0xFFD4AF37)),
          const SizedBox(width: 10),
          const Expanded(child: Text('SHARE SAFER PRO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: moodColor.withOpacity(0.2), borderRadius: BorderRadius.circular(10), border: Border.all(color: moodColor)),
            child: Text(marketMood, style: TextStyle(color: moodColor, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
        ]),
      ),
      body: IndexedStack(index: _selectedIndex, children: [_buildHomeTab(), _buildMarketsTab(), _buildTradesTab(), _buildAssistantTab(), _buildSettingsTab()]),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF151A25),
        selectedItemColor: const Color(0xFFD4AF37),
        unselectedItemColor: Colors.grey,
        currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.show_chart), label: 'Markets'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Trades'),
          BottomNavigationBarItem(icon: Icon(Icons.smart_toy), label: 'Assistant'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: _showWalletDetails,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('DEMO WALLET (Cash)', style: TextStyle(color: Color(0xFFD4AF37), letterSpacing: 1)),
                const Icon(Icons.touch_app, color: Colors.grey, size: 20),
              ]),
              const SizedBox(height: 10),
              Text('₹${virtualBalance.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              const Text('Tap for details • Virtual money only', style: TextStyle(color: Colors.grey, fontSize: 12)),
            ]),
          ),
        ),
        const SizedBox(height: 15),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: todayPL >= 0 ? const Color(0xFF0D3320) : const Color(0xFF331414), borderRadius: BorderRadius.circular(15), border: Border.all(color: todayPL >= 0 ? Colors.green : Colors.red, width: 2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.today, color: Color(0xFFD4AF37)), const SizedBox(width: 10), const Text("TODAY'S SESSION", style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold, letterSpacing: 1))]),
            const SizedBox(height: 12),
            Row(children: [Expanded(child: _miniStat('Started With', '₹${sessionStartBalance.toStringAsFixed(0)}')), Expanded(child: _miniStat('Current Value', '₹${(virtualBalance + holdingsValue).toStringAsFixed(0)}'))]),
            const SizedBox(height: 10),
            Row(children: [Expanded(child: _miniStat("Today's P/L", '${todayPL >= 0 ? "+" : ""}₹${todayPL.toStringAsFixed(0)}', color: todayPL >= 0 ? Colors.green : Colors.red)), Expanded(child: _miniStat('Total P/L', '${totalPL >= 0 ? "+" : ""}₹${totalPL.toStringAsFixed(0)}', color: totalPL >= 0 ? Colors.green : Colors.red))]),
            if (sessionStartTime != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Session started: ${sessionStartTime!.toString().substring(0, 16)}', style: const TextStyle(color: Colors.grey, fontSize: 10))),
          ]),
        ),
        const SizedBox(height: 20),
        const Text('Your Holdings (with Target/SL)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (holdings.isEmpty) const Text('Kuch hold nahi kar rahe abhi', style: TextStyle(color: Colors.grey)),
        ...stocks.where((s) => holdings.containsKey(s['symbol'])).map((s) {
          double qty = holdings[s['symbol']]!['qty']!;
          double avg = holdings[s['symbol']]!['avg']!;
          double target = holdings[s['symbol']]!['target'] ?? 0;
          double sl = holdings[s['symbol']]!['sl'] ?? 0;
          double current = s['price'];
          double pl = (current - avg) * qty;
          String statusText = '';
          Color statusColor = Colors.grey;
          if (target > 0 && current >= target) { statusText = '🎯 TARGET HIT!'; statusColor = Colors.green; }
          else if (sl > 0 && current <= sl) { statusText = '🛑 SL HIT!'; statusColor = Colors.red; }
          return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12), border: statusText.isNotEmpty ? Border.all(color: statusColor, width: 2) : null), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text(pl >= 0 ? '+₹${pl.toStringAsFixed(0)}' : '₹${pl.toStringAsFixed(0)}', style: TextStyle(color: pl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 5),
            Text('$qty units @ ₹${avg.toStringAsFixed(0)} (Live: ₹${current.toStringAsFixed(0)})', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            if (target > 0 || sl > 0) const SizedBox(height: 8),
            if (target > 0 || sl > 0) Row(children: [
              if (target > 0) Container(margin: const EdgeInsets.only(right: 10), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.green.withOpacity(0.2), borderRadius: BorderRadius.circular(4)), child: Text('T: ₹${target.toStringAsFixed(0)}', style: const TextStyle(color: Colors.green, fontSize: 12))),
              if (sl > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.red.withOpacity(0.2), borderRadius: BorderRadius.circular(4)), child: Text('SL: ₹${sl.toStringAsFixed(0)}', style: const TextStyle(color: Colors.red, fontSize: 12))),
            ]),
            if (statusText.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(statusText, style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 14))),
          ]));
        }),
        const SizedBox(height: 20),
        const Text('Top Movers (Live)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...stocks.take(4).map((s) => _stockCard(s)),
      ]),
    );
  }

  Widget _miniStat(String label, String value, {Color? color}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
      const SizedBox(height: 4),
      Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
    ]);
  }

  Widget _buildPortfolioChart() {
    double totalValue = virtualBalance + holdingsValue;
    if (totalValue == 0) return const SizedBox.shrink();
    List<double> percentages = [virtualBalance];
    List<String> labels = ['Cash'];
    List<Color> colors = [const Color(0xFFD4AF37)];
    for (var s in stocks) {
      if (holdings.containsKey(s['symbol'])) {
        double val = holdings[s['symbol']]!['qty']! * s['price'];
        percentages.add(val);
        labels.add(s['name']);
        colors.add(Colors.primaries[labels.length % Colors.primaries.length]);
      }
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(children: [
        const Text('Portfolio Allocation', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        SizedBox(height: 150, width: 150, child: CustomPaint(painter: _PieChartPainter(percentages, colors))),
        const SizedBox(height: 15),
        Wrap(spacing: 10, runSpacing: 5, children: List.generate(labels.length, (i) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text('${labels[i]} (${((percentages[i] / totalValue) * 100).toStringAsFixed(0)}%)', style: const TextStyle(color: Colors.grey, fontSize: 10)),
        ]))),
      ]),
    );
  }

  Widget _buildPerformanceAnalytics() {
    List<Map<String, dynamic>> sellTrades = trades.where((t) => t['type'] == 'SELL' && t['profit'] != null).toList();
    int totalSellTrades = sellTrades.length;
    int winningTrades = sellTrades.where((t) => (t['profit'] as double) > 0).length;
    double winRate = totalSellTrades > 0 ? (winningTrades / totalSellTrades) * 100 : 0;
    double totalProfit = sellTrades.fold(0, (sum, t) => sum + (t['profit'] as double));
    double avgProfit = totalSellTrades > 0 ? totalProfit / totalSellTrades : 0;
    double bestTrade = sellTrades.isEmpty ? 0 : sellTrades.map((t) => t['profit'] as double).reduce((a, b) => a > b ? a : b);
    double worstTrade = sellTrades.isEmpty ? 0 : sellTrades.map((t) => t['profit'] as double).reduce((a, b) => a < b ? a : b);
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('📊 Performance Analytics', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        Row(children: [
          Expanded(child: _analyticsBox('Win Rate', '${winRate.toStringAsFixed(0)}%', winRate >= 50 ? Colors.green : Colors.orange)),
          const SizedBox(width: 10),
          Expanded(child: _analyticsBox('Avg Profit', '₹${avgProfit.toStringAsFixed(0)}', avgProfit >= 0 ? Colors.green : Colors.red)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _analyticsBox('Best Trade', '₹${bestTrade.toStringAsFixed(0)}', Colors.green)),
          const SizedBox(width: 10),
          Expanded(child: _analyticsBox('Worst Trade', '₹${worstTrade.toStringAsFixed(0)}', Colors.red)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _analyticsBox('Total Trades', '$totalSellTrades', const Color(0xFFD4AF37))),
          const SizedBox(width: 10),
          Expanded(child: _analyticsBox('Total P/L', '₹${totalProfit.toStringAsFixed(0)}', totalProfit >= 0 ? Colors.green : Colors.red)),
        ]),
      ]),
    );
  }

  Widget _analyticsBox(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
        const SizedBox(height: 5),
        Text(value, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  Widget _buildTradeJournal() {
    List<Map<String, dynamic>> tradesWithNotes = trades.where((t) => t['note'] != null && (t['note'] as String).isNotEmpty).toList();
    if (tradesWithNotes.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('📝 Trade Journal', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...tradesWithNotes.take(5).map((t) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(t['type'] == 'BUY' ? '🟢' : '🔴', style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Expanded(child: Text('${t['stock']} • ${t['time']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12))),
            ]),
            const SizedBox(height: 5),
            Text(t['note'], style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic)),
          ]),
        )),
      ]),
    );
  }

  Widget _buildHoldSection() {
    List<Map<String, dynamic>> holdingStocks = stocks.where((s) => holdings.containsKey(s['symbol'])).toList();
    if (holdingStocks.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text("⏱️ Hold Time Guide (Sirf Tumhare Stocks)", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        ...holdingStocks.map((s) {
          String command = s['command'] ?? '🟡 HOLD';
          double rsi = s['rsi'] ?? 50;
          String advice = getActionAdvice(command, rsi, true);
          Color adviceColor = command.contains('SELL') ? Colors.red : command.contains('BUY') ? Colors.green : Colors.orange;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: adviceColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Icon(adviceColor == Colors.red ? Icons.warning : Icons.access_time, color: adviceColor, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              Expanded(child: Text(advice, style: TextStyle(color: adviceColor, fontWeight: FontWeight.bold, fontSize: 12), textAlign: TextAlign.right)),
            ]),
          );
        }),
      ]),
    );
  }

  Widget _buildAssistantTab() {
    double totalInvested = 0;
    for (var h in holdings.values) { totalInvested += h['qty']! * h['avg']!; }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text("🤖 AI Assistant Pro", style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        const Text("Main tera portfolio analyze karke bataunga ki kya karna chahiye.", style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFD4AF37).withOpacity(0.1), borderRadius: BorderRadius.circular(8)), child: Row(children: [
          const Icon(Icons.shield, color: Color(0xFFD4AF37)),
          const SizedBox(width: 10),
          Expanded(child: Text('Mode: ${getModeName()} | Smart Qty ON | Multi-Timeframe ON', style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold))),
        ])),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: _showPortfolioDetail,
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37), width: 2)),
            child: Row(children: [
              const Icon(Icons.pie_chart, color: Color(0xFFD4AF37), size: 40),
              const SizedBox(width: 15),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('📊 Portfolio', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                SizedBox(height: 5),
                Text('Tap to see details & P/L', style: TextStyle(color: Colors.grey, fontSize: 12)),
              ])),
              const Icon(Icons.arrow_forward_ios, color: Color(0xFFD4AF37)),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        _buildPortfolioChart(),
        if (trades.isNotEmpty) _buildPerformanceAnalytics(),
        _buildTradeJournal(),
        _buildHoldSection(),
        const SizedBox(height: 20),
        const Text("🤖 AI Commands (One-Click Trade)", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 5),
        const Text("⚡ Button blink karega jab action lena ho — box nahi!", style: TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 15),
        ...stocks.map((s) {
          String command = s['command'] ?? 'Loading...';
          Color commandColor = s['commandColor'] ?? Colors.grey;
          String aiReason = s['commandReason'] ?? '';
          String pattern = s['pattern'] ?? '';
          int backtestScore = s['backtestScore'] ?? 0;
          double ma20 = s['ma20'] ?? 0;
          double weeklyRsi = s['weeklyRsi'] ?? 50;
          bool isHolding = holdings.containsKey(s['symbol']);
          bool isSell = command.contains('SELL');
          bool isBuy = command.contains('BUY');
          String holdTime = getActionAdvice(command, s['rsi'] ?? 50, isHolding);
          double smartQty = calculateSmartQty(s['price'] ?? 1);

          return Container(
            margin: const EdgeInsets.only(bottom: 15),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12), border: Border.all(color: commandColor, width: 2)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                Text('₹${(s['price'] as double).toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey)),
              ]),
              const SizedBox(height: 10),
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: commandColor.withOpacity(0.15), borderRadius: BorderRadius.circular(8)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(command, style: TextStyle(color: commandColor, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Text('🧠 $aiReason', style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.4)),
                const SizedBox(height: 5),
                Text('⏱️ $holdTime', style: TextStyle(color: commandColor, fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Row(children: [
                  Text('📊 Pattern: $pattern', style: TextStyle(color: Colors.white70, fontSize: 11)),
                  const SizedBox(width: 10),
                  Text('📈 Weekly RSI: ${weeklyRsi.toStringAsFixed(0)}', style: TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
                const SizedBox(height: 5),
                Row(children: [
                  const Text('RSI: ', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  Text('${(s['rsi'] as double).toStringAsFixed(1)}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  const SizedBox(width: 15),
                  const Text('MA20: ', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  Text('₹${ma20.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  const SizedBox(width: 15),
                  const Text('Safe: ', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  Text('$backtestScore%', style: TextStyle(color: backtestScore >= 70 ? Colors.green : Colors.orange, fontSize: 11)),
                ]),
              ])),
              const SizedBox(height: 8),
              Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.blue.withOpacity(0.1), borderRadius: BorderRadius.circular(6)),
                child: Text('💰 Smart Qty: $smartQty units (2% Risk)', style: const TextStyle(color: Colors.blue, fontSize: 12, fontWeight: FontWeight.bold))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: BlinkBox(
                  shouldBlink: isBuy && !isHolding,
                  child: ElevatedButton.icon(
                    onPressed: isHolding ? null : () => quickBuy(s['name'], s['symbol'], s['price']),
                    icon: const Icon(Icons.shopping_cart, size: 18),
                    label: const Text('BUY', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(backgroundColor: isHolding ? Colors.grey : Colors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                )),
                const SizedBox(width: 10),
                Expanded(child: BlinkBox(
                  shouldBlink: isSell && isHolding,
                  child: ElevatedButton.icon(
                    onPressed: isHolding ? () => quickSell(s['name'], s['symbol'], s['price']) : null,
                    icon: const Icon(Icons.sell, size: 18),
                    label: const Text('SELL', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(backgroundColor: isHolding ? const Color(0xFFD4AF37) : Colors.grey, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                )),
              ]),
              if (isHolding) ...[
                const SizedBox(height: 8),
                Text('Holding: ${holdings[s['symbol']]!['qty']} units @ ₹${holdings[s['symbol']]!['avg']!.toStringAsFixed(0)}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
              ],
            ]),
          );
        }),
      ],
    );
  }

  Widget _buildMarketsTab() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('📊 Candlestick Charts (Last 30 Days)', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 15),
      ...stocks.map((s) => _candleCard(s)),
    ]);
  }

  Widget _candleCard(Map<String, dynamic> s) {
    List<CandleData> candles = s['candles'] ?? [];
    Color sigColor = getSignalColor(s['signal']);
    if (candles.isEmpty) {
      return Container(margin: const EdgeInsets.only(bottom: 15), padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: const Text('Loading candles...', style: TextStyle(color: Colors.grey)));
    }
    double minPrice = candles.map((c) => c.low).reduce((a, b) => a < b ? a : b);
    double maxPrice = candles.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    double range = maxPrice - minPrice;
    if (range == 0) range = 1;
    return Container(margin: const EdgeInsets.only(bottom: 15), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: sigColor, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('₹${(s['price'] as double).toStringAsFixed(2)}', style: TextStyle(color: sigColor)),
          ]),
        ]),
        Text(s['signal'], style: TextStyle(color: sigColor, fontWeight: FontWeight.bold)),
      ]),
      const SizedBox(height: 15),
      SizedBox(height: 150, child: CustomPaint(size: Size.infinite, painter: _CandlePainter(candles, minPrice - range * 0.05, range * 1.1))),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        _actionBtn('BUY', Colors.green, () => showTradeDialog(s['name'], s['symbol'], s['price'], 'BUY')),
        const SizedBox(width: 8),
        _actionBtn('SELL', const Color(0xFFD4AF37), () => showTradeDialog(s['name'], s['symbol'], s['price'], 'SELL')),
      ]),
    ]));
  }

  Widget _buildTradesTab() {
    if (trades.isEmpty) return const Center(child: Text('Koi trade nahi hai abhi', style: TextStyle(color: Colors.grey)));
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: trades.length, itemBuilder: (ctx, i) {
      var t = trades[i];
      bool isBuy = t['type'] == 'BUY';
      return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(isBuy ? Icons.arrow_downward : Icons.arrow_upward, color: isBuy ? Colors.green : Colors.red),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${t['type']} • ${t['stock']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            Text('${t['qty']} units × ₹${(t['price'] as double).toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            Text(t['time'], style: const TextStyle(color: Colors.grey, fontSize: 10)),
            if (t['note'] != null && (t['note'] as String).isNotEmpty) ...[
              const SizedBox(height: 5),
              Text('📝 ${t['note']}', style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic)),
            ],
          ])),
          Text('₹${(t['total'] as double).toStringAsFixed(0)}', style: TextStyle(color: isBuy ? Colors.red : Colors.green, fontWeight: FontWeight.bold)),
        ]),
        if (t['type'] == 'SELL')
          Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: (t['profit'] as double) >= 0 ? const Color(0xFF0D3320) : const Color(0xFF331414), borderRadius: BorderRadius.circular(8)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Trade P/L:', style: TextStyle(color: Colors.grey, fontSize: 12)),
            Text((t['profit'] as double) >= 0 ? '+₹${(t['profit'] as double).toStringAsFixed(0)}' : '₹${(t['profit'] as double).toStringAsFixed(0)}', style: TextStyle(color: (t['profit'] as double) >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 14)),
          ])),
      ]));
    });
  }

  Widget _buildSettingsTab() {
    return SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Settings', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 20),
      _settingTile(Icons.account_balance_wallet, 'Account Mode', 'DEMO • Cash ₹${virtualBalance.toStringAsFixed(0)}'),
      _settingTile(Icons.access_time, 'Market Status', marketStatus),
      _settingTile(Icons.notifications, 'Notifications', 'ON — Phone pe alert aayega 🔔'),
      _settingTile(Icons.shield, 'Safety', 'No real-money trading'),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            sendNotif('🔔 Test Notification', 'Agar ye dikh raha hai toh notification KAAM KAR RAHA hai! ✅', 7777);
            showMsg('Test notification bhej diya — phone check karo! 🔔');
          },
          icon: const Icon(Icons.notifications_active, color: Color(0xFFD4AF37)),
          label: const Text('🔔 Test Notification', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFFD4AF37)), padding: const EdgeInsets.all(15)),
        ),
      ),
      const SizedBox(height: 15),
      const Text('Trading Mode', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      _modeTile('Ultra Safe (1%)', 'Max safety, ₹1+ profit pe SELL', TradingMode.ultraSafe),
      _modeTile('Balanced (2%)', 'Thoda bada profit, safe', TradingMode.balanced),
      _modeTile('Aggressive (3%)', 'Bada profit, thoda risk', TradingMode.aggressive),
      const SizedBox(height: 20),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () {
        setState(() {
          virtualBalance = 50000.00;
          sessionStartBalance = 50000.00;
          sessionStartTime = DateTime.now();
          trades.clear();
          holdings.clear();
          _targetNotified.clear();
          _slNotified.clear();
        });
        showMsg('Demo account reset! Wallet ₹50,000 par aa gaya.');
      }, icon: const Icon(Icons.refresh), label: const Text('Reset Demo Account'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black, padding: const EdgeInsets.all(15)))),
    ]));
  }

  Widget _modeTile(String title, String subtitle, TradingMode mode) {
    bool isSelected = currentMode == mode;
    return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: isSelected ? const Color(0xFFD4AF37).withOpacity(0.2) : const Color(0xFF1C212E), borderRadius: BorderRadius.circular(10), border: Border.all(color: isSelected ? const Color(0xFFD4AF37) : Colors.transparent, width: 2)), child: Row(children: [
      Radio<TradingMode>(value: mode, groupValue: currentMode, activeColor: const Color(0xFFD4AF37), onChanged: (v) => setState(() => currentMode = v!)),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11)),
      ])),
    ]));
  }

  Widget _settingTile(IconData icon, String title, String subtitle) {
    return Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Row(children: [
      Icon(icon, color: const Color(0xFFD4AF37)),
      const SizedBox(width: 15),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ])),
    ]));
  }

  Widget _stockCard(Map<String, dynamic> s) {
    Color sigColor = getSignalColor(s['signal']);
    return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Expanded(child: Row(children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: sigColor, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 4),
          Text('Live • ₹${(s['price'] as double).toStringAsFixed(2)}', style: TextStyle(color: sigColor, fontSize: 12, fontWeight: FontWeight.w600)),
          Text(s['pattern'] ?? '', style: const TextStyle(color: Colors.grey, fontSize: 10)),
        ])),
      ])),
      Row(children: [
        _actionBtn('BUY', Colors.green, () => showTradeDialog(s['name'], s['symbol'], s['price'], 'BUY')),
        const SizedBox(width: 8),
        _actionBtn('SELL', const Color(0xFFD4AF37), () => showTradeDialog(s['name'], s['symbol'], s['price'], 'SELL')),
      ]),
    ]));
  }

  Widget _actionBtn(String text, Color color, VoidCallback onTap) {
    return GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8), decoration: BoxDecoration(color: text == 'BUY' ? color : Colors.transparent, borderRadius: BorderRadius.circular(20), border: Border.all(color: color)), child: Text(text, style: TextStyle(color: text == 'BUY' ? Colors.black : color, fontWeight: FontWeight.bold, fontSize: 12))));
  }
}
