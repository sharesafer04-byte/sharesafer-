import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'firebase_options.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_mode.dart';
import 'forex/forex_home.dart';
import 'markets.dart';
import 'screens/notifications_screen.dart';
import 'screens/stock_detail_screen.dart';
import 'services/notification_store.dart';

final FlutterLocalNotificationsPlugin notifPlugin = FlutterLocalNotificationsPlugin();

String? latestFcmToken;
String? fcmBackendStatus;

Future<void> saveAndRegisterFcmToken(String token) async {
  if (token.isEmpty) return;

  // Token is stored locally FIRST, so it is visible/copyable even if
  // Firebase login or Firestore fails.
  latestFcmToken = token;

  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('share_safer_fcm_token', token);
  } catch (e) {
    debugPrint('Local token save failed: $e');
  }

  try {
    // Automatically create anonymous account if needed.
    final user = FirebaseAuth.instance.currentUser ??
        (await FirebaseAuth.instance.signInAnonymously()).user;

    if (user == null) {
      throw Exception('Anonymous account not created');
    }

    // Save FCM token in Firestore.
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('deviceTokens')
        .doc('android')
        .set({
      'token': token,
      'platform': 'android',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    fcmBackendStatus = 'Token saved in Firestore successfully';
    debugPrint('FCM TOKEN SAVED TO FIRESTORE');
  } catch (e, stack) {
    fcmBackendStatus = 'Firestore save failed: $e';
    debugPrint('FCM TOKEN SAVE ERROR: $e');
    debugPrintStack(stackTrace: stack);
  }
}
const AndroidNotificationChannel shareSaferChannel = AndroidNotificationChannel(
  'share_safer_channel',
  'Share Safer AI Alerts',
  description: 'AI signals, paper trades, target, stop-loss and daily reports',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
);

// FCM calls this entry point in a separate isolate when a push arrives in background.
@pragma('vm:entry-point')
Future<void> shareSaferFirebaseBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
  debugPrint('Background FCM received: ${message.messageId}');
  // FCM notification payloads are displayed automatically by Android in background.
  await NotificationStore.instance.addFromRemote(message);
}

Future<void> initNotifications() async {
  try {
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('ic_stat_notification');
    const InitializationSettings settings = InitializationSettings(android: androidSettings);
    await notifPlugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('Local notification tapped: ${response.payload ?? ''}');
      },
    );
    await notifPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(shareSaferChannel);
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }
}

Future<void> requestPermission() async {
  try {
    await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true, provisional: false);
    await notifPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  } catch (e) {
    debugPrint('Permission request failed: $e');
  }
}

Future<void> setupFirebaseMessaging() async {
  try {
    FirebaseMessaging.onBackgroundMessage(
      shareSaferFirebaseBackgroundHandler,
    );

    await requestPermission();

    final messaging = FirebaseMessaging.instance;

    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    // Get FCM device token
    final token = await messaging.getToken();

    if (token != null && token.isNotEmpty) {
      await saveAndRegisterFcmToken(token);
    }

    // Handle refreshed FCM token
    messaging.onTokenRefresh.listen((newToken) async {
      await saveAndRegisterFcmToken(newToken);
    });

    // Foreground notification
    FirebaseMessaging.onMessage.listen((message) async {
      final title = message.notification?.title ??
          message.data['title']?.toString() ??
          'Share Safer AI Alert';

      final body = message.notification?.body ??
          message.data['body']?.toString() ??
          'A new trading alert is available.';

      await NotificationStore.instance.addFromRemote(message);
      await sendNotif(
        title,
        body,
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        save: false,
      );
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      debugPrint('Notification opened: ${message.messageId}');
      unawaited(NotificationStore.instance.addFromRemote(message));
    });

    final initialMessage = await messaging.getInitialMessage();

    if (initialMessage != null) {
      debugPrint('App opened from notification');
      await NotificationStore.instance.addFromRemote(initialMessage);
    }

    debugPrint('Firebase Messaging setup completed');
    unawaited(NotificationStore.instance.startCloudSync());

  } catch (e, stack) {
    debugPrint('Firebase Messaging Error: $e');
    debugPrintStack(stackTrace: stack);
  }
}

String? lastNotificationError;

Future<bool> sendNotif(String title, String body, int id, {bool save = true, String source = 'app'}) async {
  // Every alert is stored inside the app, even if Android notifications are off.
  if (save) unawaited(NotificationStore.instance.add(title, body, source: source));
  const AndroidNotificationDetails details = AndroidNotificationDetails(
    'share_safer_channel',
    'Share Safer AI Alerts',
    channelDescription: 'AI signals, paper trades, target, stop-loss and daily reports',
    icon: 'ic_stat_notification',
    importance: Importance.max,
    priority: Priority.high,
    enableVibration: true,
    playSound: true,
    category: AndroidNotificationCategory.status,
    visibility: NotificationVisibility.public,
  );
  try {
    // Ensure the channel exists before posting (important on Android 8+).
    await notifPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(shareSaferChannel);
    final android = notifPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final enabled = await android?.areNotificationsEnabled();
    if (enabled == false) {
      lastNotificationError = 'Android app notifications are disabled.';
      debugPrint(lastNotificationError);
      return false;
    }
    await notifPlugin.show(id, title, body, NotificationDetails(android: details), payload: title);
    lastNotificationError = null;
    debugPrint('Notification posted successfully: $title');
    return true;
  } catch (e, stack) {
    lastNotificationError = e.toString();
    debugPrint('Notification error: $e');
    debugPrintStack(stackTrace: stack);
    return false;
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

bool firebaseReady = false;
String? firebaseInitError;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.android);

    firebaseReady = true;

    // Create anonymous account only once.
    // Separate try/catch so a sign-in failure never blocks notifications.
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        await FirebaseAuth.instance.signInAnonymously();
      }
    } catch (e) {
      debugPrint('Anonymous sign-in failed: $e');
    }
  } catch (e, stack) {
    firebaseInitError = e.toString();
    debugPrint('Firebase initialization failed: $e');
    debugPrintStack(stackTrace: stack);
  }
  await initNotifications();
  await NotificationStore.instance.load();
  await loadAppMode();
  if (firebaseReady) {
    await setupFirebaseMessaging();
  }
  runApp(const ShareSaferApp());
}

class CandleData {
  final double x, open, close, high, low;
  CandleData({required this.x, required this.open, required this.close, required this.high, required this.low});
}

Map<String, dynamic> newStockEntry(String name, String symbol) => {
      'name': name, 'symbol': symbol, 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0,
      'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey,
      'prevCommand': '', 'pattern': '...', 'aiReason': '',
    };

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
    double total = percentages.fold<double>(0, (a, b) => a + b);
    if (total <= 0) {
      canvas.drawCircle(Offset(size.width / 2, size.height / 2), math.min(size.width, size.height) / 2, Paint()..color = Colors.grey.withOpacity(0.25));
      return;
    }
    double startAngle = -math.pi / 2;
    final double diameter = math.min(size.width, size.height);
    Rect rect = Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: diameter, height: diameter);
    for (int i = 0; i < percentages.length; i++) {
      if (percentages[i] <= 0) continue;
      double sweepAngle = (percentages[i] / total) * 2 * math.pi;
      Paint paint = Paint()..color = colors[i]..style = PaintingStyle.fill;
      canvas.drawArc(rect, startAngle, sweepAngle, true, paint);
      startAngle += sweepAngle;
    }
    // Donut hole: must be SMALLER than the pie radius, otherwise it hides every slice.
    Paint centerPaint = Paint()..color = const Color(0xFF1C212E);
    canvas.drawCircle(Offset(size.width / 2, size.height / 2), diameter * 0.30, centerPaint);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _LineChartPainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  _LineChartPainter(this.values, this.lineColor);
  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    double min = values.reduce((a, b) => a < b ? a : b);
    double max = values.reduce((a, b) => a > b ? a : b);
    double range = max - min;
    if (range == 0) range = 1;
    Paint linePaint = Paint()..color = lineColor..strokeWidth = 2..style = PaintingStyle.stroke;
    Paint fillPaint = Paint()..color = lineColor.withOpacity(0.15)..style = PaintingStyle.fill;
    Path path = Path();
    Path fillPath = Path();
    for (int i = 0; i < values.length; i++) {
      double x = (i / (values.length - 1)) * size.width;
      double y = size.height - ((values[i] - min) / range) * size.height * 0.9 - size.height * 0.05;
      if (i == 0) { path.moveTo(x, y); fillPath.moveTo(x, size.height); fillPath.lineTo(x, y); }
      else { path.lineTo(x, y); fillPath.lineTo(x, y); }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();
    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, linePaint);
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
      home: ValueListenableBuilder<bool>(
        valueListenable: forexMode,
        builder: (context, isForex, _) => isForex ? const ForexHome() : const HomeScreen(),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  double virtualBalance = 50000.00;
  final double startingBalance = 50000.00;
  double sessionStartBalance = 50000.00;
  DateTime? sessionStartTime;
  final Map<String, Map<String, double>> holdings = {};
  final List<Map<String, dynamic>> trades = [];

  String marketMood = 'Checking...';
  Color moodColor = Colors.grey;
  List<double> portfolioHistory = [];
  int _lastEodDay = 0;

  final List<Map<String, dynamic>> stocks = [
    {'name': 'NIFTY 50', 'symbol': '^NSEI', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'BANK NIFTY', 'symbol': '^NSEBANK', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'RELIANCE', 'symbol': 'RELIANCE.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'TCS', 'symbol': 'TCS.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'INFOSYS', 'symbol': 'INFY.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    {'name': 'HDFC BANK', 'symbol': 'HDFCBANK.NS', 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''},
    ...kIntlDefaults.map((e) => newStockEntry(e[0], e[1])),
  ];

  Timer? _timer;
  Timer? _clockTimer;
  bool isMarketOpen = false;
  String marketStatus = 'Checking...';
  String randomMotivation = '';
  TradingMode currentMode = TradingMode.ultraSafe;
  bool _marketOpenNotified = false;
  final Map<String, bool> _targetNotified = {};
  final Map<String, bool> _slNotified = {};
  bool _notifReady = false;
  bool _fetching = false;
  bool _stateLoaded = false;
  final Map<String, int> _lastExitMs = {};
  String _lastCloudSig = '';
  // Phase 4-8: paper-only automation controls. Live broker execution is intentionally absent.
  bool autoDemoEnabled = false;
  bool emergencyStop = false;
  double dailyMaxLossPercent = 2.0;
  double riskPerTradePercent = 0.5;
  int maxOpenPositions = 3;
  DateTime? demoStartAt;
  DateTime? _activeTradingDay;
  double _dayStartEquity = 50000.0;
  final Map<String, int> _lastProcessedFiveMinuteBar = {};
  static const String _storageKey = 'share_safer_demo_state_v2';

  Future<void> _loadSavedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final Map<String, dynamic> data = jsonDecode(raw) as Map<String, dynamic>;
      virtualBalance = (data['virtualBalance'] as num?)?.toDouble() ?? 50000.0;
      sessionStartBalance = (data['sessionStartBalance'] as num?)?.toDouble() ?? virtualBalance;
      sessionStartTime = DateTime.tryParse(data['sessionStartTime']?.toString() ?? '') ?? DateTime.now();
      _lastEodDay = (data['lastEodDay'] as num?)?.toInt() ?? 0;
      autoDemoEnabled = data['autoDemoEnabled'] == true;
      emergencyStop = data['emergencyStop'] == true;
      dailyMaxLossPercent = (data['dailyMaxLossPercent'] as num?)?.toDouble() ?? 2.0;
      riskPerTradePercent = (data['riskPerTradePercent'] as num?)?.toDouble() ?? 0.5;
      maxOpenPositions = (data['maxOpenPositions'] as num?)?.toInt() ?? 3;
      demoStartAt = DateTime.tryParse(data['demoStartAt']?.toString() ?? '') ?? DateTime.now();
      _dayStartEquity = (data['dayStartEquity'] as num?)?.toDouble() ?? virtualBalance;
      _activeTradingDay = DateTime.tryParse(data['activeTradingDay']?.toString() ?? '');
      final processedBars = data['lastProcessedFiveMinuteBar'];
      if (processedBars is Map) {
        _lastProcessedFiveMinuteBar
          ..clear()
          ..addAll(processedBars.map((key, value) => MapEntry(key.toString(), (value as num).toInt())));
      }
      final savedMode = (data['currentMode'] as num?)?.toInt() ?? 0;
      currentMode = TradingMode.values[savedMode.clamp(0, TradingMode.values.length - 1).toInt()];

      final savedHoldings = data['holdings'];
      if (savedHoldings is Map) {
        holdings.clear();
        for (final entry in savedHoldings.entries) {
          if (entry.value is Map) {
            final values = Map<String, dynamic>.from(entry.value as Map);
            holdings[entry.key.toString()] = values.map((key, value) => MapEntry(key, (value as num).toDouble()));
          }
        }
      }
      final savedTrades = data['trades'];
      if (savedTrades is List) {
        trades..clear()..addAll(savedTrades.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
      }
      final history = data['portfolioHistory'];
      if (history is List) {
        portfolioHistory = history.whereType<num>().map((e) => e.toDouble()).toList();
      }
      final savedStocks = data['watchlist'];
      if (savedStocks is List) {
        final savedSymbols = savedStocks.whereType<Map>()
            .map((item) => item['symbol']?.toString() ?? '')
            .where((symbol) => symbol.isNotEmpty).toSet();
        stocks.removeWhere((stock) =>
            !savedSymbols.contains(stock['symbol'].toString()) &&
            !holdings.containsKey(stock['symbol'].toString()));
        final known = stocks.map((e) => e['symbol'].toString()).toSet();
        for (final item in savedStocks.whereType<Map>()) {
          final stock = Map<String, dynamic>.from(item);
          final symbol = stock['symbol']?.toString() ?? '';
          if (symbol.isNotEmpty && !known.contains(symbol)) {
            stocks.add({'name': (stock['name'] ?? symbol).toString(), 'symbol': symbol, 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''});
            known.add(symbol);
          }
        }
      }
      if (((data['watchlistVersion'] as num?)?.toInt() ?? 1) < 2) {
        final knownNow = stocks.map((e) => e['symbol'].toString()).toSet();
        for (final e in kIntlDefaults) {
          if (!knownNow.contains(e[1])) stocks.add(newStockEntry(e[0], e[1]));
        }
      }
      final fxSaved = data['fxCache'];
      if (fxSaved is Map) {
        fxSaved.forEach((k, v) {
          if (v is Map && v['rate'] is num) {
            _fxCache[k.toString()] = {'rate': (v['rate'] as num).toDouble(), 'ts': (v['ts'] as num?)?.toDouble() ?? 0.0};
          }
        });
      }
    } catch (e) {
      debugPrint('Saved state load failed: $e');
    } finally {
      _stateLoaded = true;
    }
  }

  // Copies open positions (target / stop loss) to Firestore so the GitHub backend
  // can send a push even when the app is closed. Only informational, no orders.
  Future<void> _syncHoldingsToCloud() async {
    try {
      if (!firebaseReady) return;
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final Map<String, dynamic> out = {};
      holdings.forEach((sym, h) {
        final stock = stocks.firstWhere((s) => s['symbol'] == sym, orElse: () => <String, dynamic>{});
        out[sym.replaceAll('.', '_').replaceAll('^', 'IDX_')] = {
          'symbol': sym,
          'name': (stock['name'] ?? sym).toString(),
          'qty': (h['qty'] ?? 0).toDouble(),
          'avg': (h['avg'] ?? 0).toDouble(),
          'target': (h['target'] ?? 0).toDouble(),
          'sl': (h['sl'] ?? 0).toDouble(),
          'fx': (stock['fx'] as num?)?.toDouble() ?? 1.0,
        };
      });
      final sig = jsonEncode(out);
      if (sig == _lastCloudSig) return;
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('deviceTokens')
          .doc('android')
          .set({'holdings': out, 'holdingsUpdatedAt': FieldValue.serverTimestamp()}, SetOptions(mergeFields: ['holdings', 'holdingsUpdatedAt']));
      _lastCloudSig = sig;
    } catch (e) {
      debugPrint('Holdings cloud sync failed: $e');
    }
  }

  Future<void> _saveState() async {
    if (!_stateLoaded) return;
    unawaited(_syncHoldingsToCloud());
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'virtualBalance': virtualBalance,
        'sessionStartBalance': sessionStartBalance,
        'sessionStartTime': sessionStartTime?.toIso8601String(),
        'lastEodDay': _lastEodDay,
        'autoDemoEnabled': autoDemoEnabled,
        'emergencyStop': emergencyStop,
        'dailyMaxLossPercent': dailyMaxLossPercent,
        'riskPerTradePercent': riskPerTradePercent,
        'maxOpenPositions': maxOpenPositions,
        'demoStartAt': (demoStartAt ?? DateTime.now()).toIso8601String(),
        'dayStartEquity': _dayStartEquity,
        'activeTradingDay': _activeTradingDay?.toIso8601String(),
        'lastProcessedFiveMinuteBar': _lastProcessedFiveMinuteBar,
        'currentMode': currentMode.index,
        'watchlistVersion': 2,
        'fxCache': _fxCache,
        'holdings': holdings,
        'trades': trades,
        'portfolioHistory': portfolioHistory,
        'watchlist': stocks.map((s) => {'name': s['name'], 'symbol': s['symbol']}).toList(),
      };
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (e) {
      debugPrint('Saved state write failed: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sessionStartTime = DateTime.now();
    randomMotivation = motivationalMessages[DateTime.now().millisecondsSinceEpoch % motivationalMessages.length];
    _notifReady = true;
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    await _loadSavedState();
    if (!mounted) return;
    demoStartAt ??= DateTime.now();
    if (portfolioHistory.isEmpty) portfolioHistory.add(virtualBalance + holdingsValue);
    _safeSetState(() {});
    checkMarketStatus();
    await fetchMarketData();
    checkAutoExit();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _tick());
    // Market open/closed badges refresh every minute.
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) => checkMarketStatus());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the app: refresh alerts and run one full cycle immediately.
    if (state == AppLifecycleState.resumed) {
      unawaited(NotificationStore.instance.load());
      if (_stateLoaded) unawaited(_tick());
    }
  }

  Future<void> _tick() async {
    checkMarketStatus();
    await fetchMarketData();
    checkAutoExit();
    checkAlerts();
    await _saveState();
  }

  void _safeSetState(VoidCallback fn) { if (mounted) setState(fn); }

  void checkAutoExit() {
    for (var s in stocks) {
      String sym = s['symbol'];
      if (holdings.containsKey(sym)) {
        if (!_marketOpenFor(sym)) continue; // never auto-sell on a closed market / stale price
        double current = s['price'];
        double sl = holdings[sym]!['sl'] ?? 0;
        double avg = holdings[sym]!['avg'] ?? 0;
        double qty = holdings[sym]!['qty'] ?? 0;
        double target = holdings[sym]!['target'] ?? 0;
        final bool stopHit = current > 0 && sl > 0 && current <= sl;
        final bool targetHit = current > 0 && target > 0 && current >= target;
        if (stopHit || targetHit) {
          double total = current * qty;
          final double sellCost = total * tradeCostPercent / 100;
          double profit = (current - avg) * qty - sellCost - (holdings[sym]!['buyCost'] ?? 0);
          _safeSetState(() {
            virtualBalance += total - sellCost;
            holdings.remove(sym);
            _lastExitMs[sym] = DateTime.now().millisecondsSinceEpoch;
            trades.add({'type': 'SELL', 'stock': s['name'], 'price': current, 'qty': qty, 'total': total, 'profit': profit, 'time': DateTime.now().toString().substring(0, 16), 'note': stopHit ? '🤖 DEMO AUTO-SELL (STOP LOSS)' : '🤖 DEMO AUTO-SELL (TARGET)'});
          });
          _saveState();
          sendNotif('🤖 DEMO AUTO-SELL: ${s['name']}', '${stopHit ? 'Stop Loss' : 'Target'} triggered. Paper P/L: ${profit >= 0 ? '+' : ''}₹${profit.toStringAsFixed(0)}', 9000 + stocks.indexOf(s));
          if (mounted) showMsg('🤖 AUTO-SELL ${s['name']}: ₹${profit.toStringAsFixed(0)} — paisa safe!');
        }
      }
    }
  }

  double get currentEquity => virtualBalance + holdingsValue;

  bool get dailyLossLimitReached {
    final double limit = _dayStartEquity * dailyMaxLossPercent / 100;
    return (_dayStartEquity - currentEquity) >= limit;
  }

  double _paperQuantity(double price, double stopPrice) {
    if (price <= 0 || stopPrice <= 0 || stopPrice >= price) return 0;
    final double riskCash = currentEquity * riskPerTradePercent / 100;
    final double perUnitRisk = price - stopPrice;
    if (perUnitRisk <= 0) return 0;
    final double byRisk = riskCash / perUnitRisk;
    final double byCash = virtualBalance / price;
    return math.max(0.0, math.min(byRisk, byCash)).floorToDouble();
  }

  // ---- Assistant brain: filters that make the paper strategy more careful ----
  static const double tradeCostPercent = 0.05; // brokerage + taxes + slippage, per side (demo estimate)

  // ---- Per-country market helpers (India, USA, UK, Germany, Japan) ----
  bool _marketOpenFor(String symbol) {
    final code = marketCodeForSymbol(symbol);
    return kMarkets[code]!.isOpenAt(DateTime.now().toUtc()) && _staleMarket[code] != true;
  }

  // No new entries in the first 15 minutes and the last 30 minutes of that market's day.
  bool _entryTimeOkFor(String symbol) => marketForSymbol(symbol).entryWindowAt(DateTime.now().toUtc());

  String _flagOf(String symbol) => marketForSymbol(symbol).flag;

  String _flagForName(dynamic name) {
    final n = name?.toString() ?? '';
    final st = stocks.firstWhere((x) => x['name'] == n, orElse: () => <String, dynamic>{});
    if (st.isEmpty) return '';
    return '${_flagOf(st['symbol'].toString())} ';
  }

  // Shows the local price too for foreign shares, e.g. $230.12 (≈₹19,300).
  String _priceLabel(Map<String, dynamic> s, {int decimals = 2}) {
    final double p = (s['price'] as num?)?.toDouble() ?? 0;
    final String sym = s['symbol'].toString();
    if (sym.startsWith('^') && marketCodeForSymbol(sym) != 'IN') return '${p.toStringAsFixed(decimals)} pts';
    final double native = (s['nativePrice'] as num?)?.toDouble() ?? 0;
    final String cur = s['currency']?.toString() ?? 'INR';
    if (cur != 'INR' && cur != 'pts' && native > 0) return '${currencySymbol(cur)}${native.toStringAsFixed(2)} (≈₹${p.toStringAsFixed(0)})';
    return '₹${p.toStringAsFixed(decimals)}';
  }

  // Block new entries when the benchmark of THAT market is in a clear intraday downtrend.
  bool _marketTrendOkFor(String symbol) {
    final code = marketCodeForSymbol(symbol);
    if (code == 'IN' && marketMood.contains('FEAR')) return false;
    final bench = kMarkets[code]!.benchmark;
    final idx = stocks.firstWhere((s) => s['symbol'] == bench, orElse: () => <String, dynamic>{});
    final closes = (idx['fiveMinuteCloses'] as List<double>? ?? <double>[]);
    if (closes.length < 30) return true;
    final p = closes.last;
    final e9 = calculateEMA(closes, 9);
    final e20 = calculateEMA(closes, 20);
    return !(p < e20 && e9 < e20);
  }

  // ATR-like measure: average absolute move of the last 14 five-minute bars.
  double _atrProxy(List<double> closes) {
    if (closes.length < 15) return 0;
    double sum = 0;
    for (int i = closes.length - 14; i < closes.length; i++) {
      sum += (closes[i] - closes[i - 1]).abs();
    }
    return sum / 14;
  }

  // Last bar volume must be at least the average of the previous 20 bars (skipped when no volume data, e.g. indices).
  bool _volumeConfirmed(List<double> vols) {
    if (vols.length < 22) return true;
    double sum = 0;
    for (int i = vols.length - 21; i < vols.length - 1; i++) {
      sum += vols[i];
    }
    final avg = sum / 20;
    if (avg <= 0) return true;
    return vols.last >= avg;
  }

  // Self-learning: pause a stock when its last auto trades (last 7 days, min 5) won less than 30%.
  bool _symbolPaused(String name) {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    final closed = trades.where((t) {
      if (t['type'] != 'SELL' || t['stock'] != name) return false;
      if (!(t['note']?.toString() ?? '').contains('AUTO')) return false;
      final d = DateTime.tryParse(t['time']?.toString() ?? '');
      return d != null && d.isAfter(cutoff);
    }).toList();
    if (closed.length < 5) return false;
    final recent = closed.length > 10 ? closed.sublist(closed.length - 10) : closed;
    final wins = recent.where((t) => ((t['profit'] as num?)?.toDouble() ?? 0) > 0).length;
    return wins / recent.length < 0.3;
  }

  Future<void> _processFiveMinuteBars(Map<String, dynamic> stock) async {
    final String symbol = stock['symbol'].toString();
    if (!autoDemoEnabled || emergencyStop || !_marketOpenFor(symbol) || dailyLossLimitReached) return;
    final List<double> closes = (stock['fiveMinuteCloses'] as List<double>? ?? <double>[]);
    final List<int> times = (stock['fiveMinuteTimes'] as List<int>? ?? <int>[]);
    if (closes.length < 30 || times.isEmpty) return;
    final int barTime = times.last;
    // Ignore old bars (holiday, delayed or broken data feed): never trade on stale prices.
    if (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - barTime > 30 * 60) return;
    if (_lastProcessedFiveMinuteBar[symbol] == barTime) return;
    _lastProcessedFiveMinuteBar[symbol] = barTime;

    final double price = closes.last;
    final double ema9 = calculateEMA(closes, 9);
    final double ema20 = calculateEMA(closes, 20);
    final double rsi = calculateRSI(closes, 14);
    final bool bullish = price > ema20 && ema9 > ema20 * 1.001 && rsi >= 45 && rsi <= 68;
    // Trend exit only on a clear breakdown (not a tiny dip), so trades are not closed by noise.
    final bool bearish = (price < ema20 * 0.997 && ema9 < ema20) || rsi >= 75;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    if (holdings.containsKey(symbol)) {
      final holding = holdings[symbol]!;
      final double oldSl = (holding['sl'] ?? 0).toDouble();
      final double candidate = price - (holding['risk'] ?? price * 0.005);
      if (candidate > oldSl && candidate < price) holding['sl'] = candidate;
      final double heldMs = nowMs - (holding['buyTime'] ?? 0).toDouble();
      // Minimum 30 minutes hold before a trend exit. Stop Loss still protects the trade.
      if (bearish && heldMs >= 30 * 60 * 1000) {
        _lastExitMs[symbol] = nowMs;
        final double qty = (holding['qty'] ?? 0).toDouble();
        final double avg = (holding['avg'] ?? price).toDouble();
        final double sellCost = price * qty * tradeCostPercent / 100;
        final double pnl = (price - avg) * qty - sellCost - (holding['buyCost'] ?? 0);
        virtualBalance += price * qty - sellCost;
        holdings.remove(symbol);
        trades.add({'type':'SELL','stock':stock['name'],'price':price,'qty':qty,'total':price*qty,'profit':pnl,'time':DateTime.now().toString().substring(0,16),'note':'🤖 5M DEMO AUTO-SELL (trend exit)'});
        await _saveState();
        sendNotif('5M DEMO SELL: ${stock['name']}', 'Paper trade closed. P/L ${pnl >= 0 ? '+' : ''}₹${pnl.toStringAsFixed(0)}', 12000 + stocks.indexOf(stock));
      }
      return;
    }

    // 30 minute cooldown after an exit on the same stock.
    if (nowMs - (_lastExitMs[symbol] ?? 0) < 30 * 60 * 1000) return;
    // Indices cannot be bought (NIFTY 50, S&P 500...). Auto system only enters real shares.
    if (symbol.startsWith('^')) return;
    if (!_entryTimeOkFor(symbol) || !_marketTrendOkFor(symbol) || _symbolPaused(stock['name'].toString())) return;
    if (!_volumeConfirmed((stock['fiveMinuteVolumes'] as List<double>? ?? <double>[]))) return;
    if (!bullish || holdings.length >= maxOpenPositions || trades.where((t) { final d = DateTime.tryParse(t['time']?.toString() ?? ''); final n = DateTime.now(); return t['type'] == 'BUY' && d != null && d.year == n.year && d.month == n.month && d.day == n.day; }).length >= 8) return;
    final double atr = _atrProxy(closes);
    final double risk = (atr > 0 ? atr * 2 : price * 0.01).clamp(price * 0.005, price * 0.015).toDouble();
    final double stop = price - risk;
    final double qty = _paperQuantity(price, stop);
    if (qty < 1) return;
    final double total = qty * price;
    final double buyCost = total * tradeCostPercent / 100;
    if (total + buyCost > virtualBalance) return;
    final double target = price + risk * 2;
    virtualBalance -= total + buyCost;
    holdings[symbol] = {'qty':qty,'avg':price,'target':target,'sl':stop,'buyTime':DateTime.now().millisecondsSinceEpoch.toDouble(),'risk':risk,'buyCost':buyCost};
    trades.add({'type':'BUY','stock':stock['name'],'price':price,'qty':qty,'total':total,'time':DateTime.now().toString().substring(0,16),'note':'🤖 5M DEMO AUTO-BUY • risk sized'});
    await _saveState();
    sendNotif('5M DEMO BUY: ${stock['name']}', '$qty units @ ₹${price.toStringAsFixed(2)} • SL ₹${stop.toStringAsFixed(2)} • Target ₹${target.toStringAsFixed(2)}', 13000 + stocks.indexOf(stock));
  }

  void checkAlerts() {
    for (var s in stocks) {
      String sym = s['symbol'];
      if (holdings.containsKey(sym)) {
        if (!_marketOpenFor(sym)) continue;
        double current = s['price'];
        double target = holdings[sym]!['target'] ?? 0;
        double sl = holdings[sym]!['sl'] ?? 0;
        double avg = holdings[sym]!['avg'] ?? 0;

        if (current > sl && sl > 0) {
          double newSl = current - (holdings[sym]!['risk'] ?? current * 0.005);
          if (newSl > sl) { holdings[sym]!['sl'] = newSl; sl = newSl; }
        }

        if (target > 0 && current >= target && _targetNotified[sym] != true) {
          _targetNotified[sym] = true;
          double profit = (current - avg) * (holdings[sym]!['qty'] ?? 0);
          sendNotif('🎯 TARGET HIT! ${s['name']}', 'Price ₹${current.toStringAsFixed(0)}! Profit: +₹${profit.toStringAsFixed(0)}. Abhi SELL karo!', 1000 + stocks.indexOf(s));
        }
        if (sl > 0 && current <= sl && _slNotified[sym] != true) {
          _slNotified[sym] = true;
          double locked = (sl - avg) * (holdings[sym]!['qty'] ?? 0);
          String msg = locked >= 0
              ? '🔒 Profit LOCKED +₹${locked.toStringAsFixed(0)}! Abhi SELL karo, ye profit pakka hai!'
              : '🛑 SL HIT! Price ₹${current.toStringAsFixed(0)} tak gir gaya. SELL karo, bada loss se bacho!';
          sendNotif('⚡ ${s['name']} - SELL KARO', msg, 2000 + stocks.indexOf(s));
        }
      }
    }
    // Only add a point when equity really changed, so closed-market hours do not flatten the chart.
    final double eqNow = virtualBalance + holdingsValue;
    if (portfolioHistory.isEmpty || (eqNow - portfolioHistory.last).abs() > 0.01) portfolioHistory.add(eqNow);
    if (portfolioHistory.length > 120) portfolioHistory.removeAt(0);
    _saveState();
    _safeSetState(() {});
  }

  Color getSignalColor(String signal) {
    if (signal.contains('BUY')) return Colors.green;
    if (signal.contains('SELL')) return Colors.red;
    if (signal.contains('HOLD')) return Colors.orange;
    return Colors.grey;
  }

  double getProfitTargetPercent() {
    switch (currentMode) { case TradingMode.ultraSafe: return 1.0; case TradingMode.balanced: return 2.0; case TradingMode.aggressive: return 3.0; }
  }
  String getModeName() {
    switch (currentMode) { case TradingMode.ultraSafe: return 'Ultra Safe (1%)'; case TradingMode.balanced: return 'Balanced (2%)'; case TradingMode.aggressive: return 'Aggressive (3%)'; }
  }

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
    if (c.close > c.open && c.close > candles[candles.length - 2].close) return "Green Momentum 🟢";
    if (c.close < c.open && c.close < candles[candles.length - 2].close) return "Red Momentum 🔴";
    return "Normal Candle ➖";
  }

  String generateAiReason(String command, double rsi, double weeklyRsi, String pattern, int score) {
    if (command.contains('BUY')) {
      return "Bhai, RSI ${rsi.toStringAsFixed(0)} (Sasta hai) + Weekly Trend ${weeklyRsi < 50 ? 'Accha' : 'Average'} hai. Pattern: $pattern. Historical test win-rate: $score% (guarantee nahi). Conditions match kar rahi hain; pehle risk check karo.";
    } else if (command.contains('SELL')) {
      return "Bhai, RSI ${rsi.toStringAsFixed(0)} (Mehenga/Gir raha hai). Pattern: $pattern. Risk/weakness ka signal hai. Position aur risk rules check karo; signal guarantee nahi hai.";
    } else {
      return "Bhai, RSI ${rsi.toStringAsFixed(0)} (Normal zone me hai). Pattern: $pattern. Clear confirmation nahi hai. WAIT karna behtar hai.";
    }
  }

  void generateCommand(Map<String, dynamic> stock) {
    final double rsi = (stock['rsi'] as num?)?.toDouble() ?? 50.0;
    final double weeklyRsi = (stock['weeklyRsi'] as num?)?.toDouble() ?? 50.0;
    final double price = (stock['price'] as num?)?.toDouble() ?? 0.0;
    final double ma20 = (stock['ma20'] as num?)?.toDouble() ?? 0.0;
    final double ema9 = (stock['ema9'] as num?)?.toDouble() ?? 0.0;
    final double ema20 = (stock['ema20'] as num?)?.toDouble() ?? 0.0;
    final double ema50 = (stock['ema50'] as num?)?.toDouble() ?? 0.0;
    final double macd = (stock['macd'] as num?)?.toDouble() ?? 0.0;
    final int backtestScore = (stock['backtestScore'] as num?)?.toInt() ?? 0;
    final String pattern = stock['pattern']?.toString() ?? '...';

    String command;
    Color commandColor;
    final bool enoughData = price > 0 && ma20 > 0 && ema50 > 0 && (stock['dataPoints'] ?? 0) >= 50;
    final bool dailyTrendUp = price > ma20 && ema9 > ema20 && ema20 > ema50;
    final bool weeklyTrendUp = weeklyRsi >= 50;
    final bool bullishConfirmation = (pattern.contains('Hammer') || pattern.contains('Green Momentum')) && price > ema9;
    final bool bearishConfirmation = (pattern.contains('Shooting Star') || pattern.contains('Red Momentum')) && price < ema9;

    if (!enoughData) {
      command = '⚪ WAIT - DATA INSUFFICIENT';
      commandColor = Colors.grey;
    } else if (rsi <= 35 && dailyTrendUp && weeklyTrendUp && macd > 0 && bullishConfirmation && backtestScore >= 50) {
      command = '🟢 BUY SETUP';
      commandColor = Colors.green;
    } else if ((rsi >= 70 && bearishConfirmation) || (!dailyTrendUp && price < ma20 && weeklyRsi < 45 && bearishConfirmation)) {
      command = '🔴 SELL / AVOID';
      commandColor = Colors.red;
    } else {
      command = '🟡 HOLD / WAIT';
      commandColor = Colors.orange;
    }

    final String previous = stock['prevCommand']?.toString() ?? '';
    if (previous.isNotEmpty && previous != command && _notifReady) {
      sendNotif('🤖 AI Update: ${stock['name']}', 'Naya command: $command', 3000 + stocks.indexOf(stock));
    }
    stock['command'] = command;
    stock['commandColor'] = commandColor;
    stock['commandReason'] = generateAiReason(command, rsi, weeklyRsi, pattern, backtestScore) +
        ' EMA9: ${ema9.toStringAsFixed(2)}, EMA20: ${ema20.toStringAsFixed(2)}, MACD: ${macd.toStringAsFixed(2)}.';
    stock['prevCommand'] = command;
  }

  int calculateBacktestScore(List<double> closes) {
    if (closes.length < 60) return 0;
    int successCount = 0; int totalSignals = 0;
    // Only score signals that have a complete three-session forward outcome.
    for (int i = 14; i < closes.length - 3; i++) {
      final historicalRsi = calculateRSI(closes.sublist(0, i + 1), 14);
      if (historicalRsi < 30) {
        totalSignals++;
        if (closes[i + 3] > closes[i]) successCount++;
      }
    }
    if (totalSignals < 5) return 0;
    return ((successCount / totalSignals) * 100).round();
  }

  double calculateRSI(List<double> prices, int period) {
    if (period <= 0 || prices.length < period + 1) return 50.0;
    double averageGain = 0;
    double averageLoss = 0;
    for (int i = 1; i <= period; i++) {
      final change = prices[i] - prices[i - 1];
      if (change > 0) averageGain += change; else averageLoss += -change;
    }
    averageGain /= period;
    averageLoss /= period;
    for (int i = period + 1; i < prices.length; i++) {
      final change = prices[i] - prices[i - 1];
      final gain = change > 0 ? change : 0.0;
      final loss = change < 0 ? -change : 0.0;
      averageGain = ((averageGain * (period - 1)) + gain) / period;
      averageLoss = ((averageLoss * (period - 1)) + loss) / period;
    }
    if (averageLoss == 0) return averageGain == 0 ? 50.0 : 100.0;
    if (averageGain == 0) return 0.0;
    final rs = averageGain / averageLoss;
    return 100 - (100 / (1 + rs));
  }

  double calculateEMA(List<double> values, int period) {
    if (values.isEmpty || period <= 0) return 0;
    if (values.length < period) return values.last;
    double ema = values.take(period).reduce((a, b) => a + b) / period;
    final multiplier = 2 / (period + 1);
    for (int i = period; i < values.length; i++) {
      ema = (values[i] - ema) * multiplier + ema;
    }
    return ema;
  }

  double calculateMACD(List<double> closes) {
    if (closes.length < 35) return 0;
    // MACD line = EMA(12) - EMA(26); positive values indicate stronger short-term momentum.
    return calculateEMA(closes, 12) - calculateEMA(closes, 26);
  }

  double calculateMA20(List<double> closes) {
    if (closes.length < 20) return closes.isEmpty ? 0 : closes.last;
    double sum = 0; for (int i = closes.length - 20; i < closes.length; i++) sum += closes[i]; return sum / 20;
  }

  String getActionAdvice(String command, double rsi, bool isHolding) {
    if (command.contains('SELL')) { if (isHolding) return "🔴 ABHI SELL KARO"; return "⚪ Tumhare paas nahi hai - ignore karo"; }
    else if (command.contains('BUY')) { if (isHolding) return "🟢 Pehle SELL karo"; return "🟢 Abhi BUY karo"; }
    else {
      if (!isHolding) return "⚪ Abhi mat kharid - wait kar";
      if (rsi < 30) return "5-7 din hold karo (Sasta hai)";
      if (rsi < 50) return "3-4 din hold karo (Stable)";
      if (rsi < 70) return "1-2 din hold karo (Trend accha)";
      return "🔴 ABHI SELL KARO";
    }
  }

  void checkMarketStatus() {
    DateTime now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final DateTime today = DateTime(now.year, now.month, now.day);
    if (_activeTradingDay == null || _activeTradingDay != today) {
      _activeTradingDay = today;
      _dayStartEquity = currentEquity;
      _saveState();
    }
    int day = now.weekday;
    int totalMinutes = now.hour * 60 + now.minute;
    int openMinutes = 9 * 60 + 15;
    int closeMinutes = 15 * 60 + 30;
    int windowStart = 8 * 60 + 15;
    int windowEnd = 16 * 60 + 30;
    bool wasOpen = isMarketOpen;

    if (day >= 1 && day <= 5 && totalMinutes >= openMinutes && totalMinutes <= closeMinutes) {
      _safeSetState(() { isMarketOpen = true; });
      if (totalMinutes >= windowStart && totalMinutes <= windowEnd) {
        marketStatus = 'Market Open 🟢';
      }
      if (!wasOpen && !_marketOpenNotified && _notifReady) {
        _marketOpenNotified = true;
        sendNotif('📊 Market Khul Gaya!', '9:15 AM — ab trade kar sakte ho. AI commands check karo.', 9999);
      }
    } else {
      _safeSetState(() { isMarketOpen = false; });
      if (day == 6 || day == 7) { marketStatus = 'Weekend - Market Band 🔴'; }
      else if (totalMinutes < windowStart) { marketStatus = 'Assistant Sleep 💤 (8:15 AM)'; }
      else if (totalMinutes < openMinutes) { marketStatus = 'Pre-Market ⏳ (9:15 AM)'; }
      else if (totalMinutes > windowEnd) { marketStatus = 'Assistant Sleep 💤 (4:30 PM)'; }
      else { marketStatus = 'Post-Market 🌙 (3:30 PM)'; }
      if (wasOpen) _marketOpenNotified = false;
    }

    if (day >= 1 && day <= 5 && totalMinutes >= windowStart && totalMinutes < windowStart + 2 && _lastEodDay != now.day + 1000 && _notifReady) {
      sendNotif('🤖 Assistant ON!', '8:15 AM ho gaya. Main live hoon, 4:30 PM tak.', 7000);
      _lastEodDay = now.day + 1000;
    }
    if (day >= 1 && day <= 5 && totalMinutes >= windowEnd && totalMinutes < windowEnd + 5 && _lastEodDay != now.day && _notifReady) {
      _lastEodDay = now.day;
      checkAutoExit();
      int totalTrades = trades.where((t) => t['type'] == 'SELL').length;
      double totalProfit = trades.where((t) => t['type'] == 'SELL').fold<double>(0, (sum, t) => sum + (t['profit'] as double));
      sendNotif('😴 Assistant OFF - EOD Report', 'Trades: $totalTrades | Net P/L: ${totalProfit >= 0 ? "+" : ""}₹${totalProfit.toStringAsFixed(0)} | Wallet: ₹${(virtualBalance + holdingsValue).toStringAsFixed(0)} | Kal 8:15 AM tak main so jaunga 💤', 7001);
    }
    _updateStaleness();
    _safeSetState(() {
      isMarketOpen = _marketOpenFor('^NSEI');
      if (_staleMarket['IN'] == true) marketStatus = 'Holiday / live data nahi aa raha ⚪';
    });
  }

  Future<void> fetchMarketData() async {
    if (_fetching) return;
    _fetching = true;
    try {
      for (var stock in stocks) {
        if (!mounted) return;
        // A closed market does not need a refresh every 5 minutes.
        final int lastFetch = (stock['lastFetchMs'] as num?)?.toInt() ?? 0;
        final bool hasData = ((stock['price'] as num?)?.toDouble() ?? 0) > 0 && lastFetch > 0;
        if (hasData && !marketForSymbol(stock['symbol'].toString()).isOpenAt(DateTime.now().toUtc()) && DateTime.now().millisecondsSinceEpoch - lastFetch < 45 * 60 * 1000) continue;
        try {
          final url = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(stock['symbol'])}?interval=1d&range=6mo');
          final response = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 15));
          if (response.statusCode != 200) {
            if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'Error ❌');
            continue;
          }
          final data = json.decode(response.body);
          final results = data['chart']?['result'];
          if (results is! List || results.isEmpty || results.first == null) {
            if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'No market data');
            continue;
          }
          final result = results.first;
          final quote = result['indicators']['quote'][0];
          final rawPrice = result['meta']?['regularMarketPrice'];
          if (rawPrice is! num || rawPrice <= 0) {
            if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'No valid price');
            continue;
          }
          // Foreign shares are converted to INR so the ₹ demo wallet, risk sizing and P/L all stay consistent.
          final String symbolStr = stock['symbol'].toString();
          final bool isIndex = symbolStr.startsWith('^');
          String cur = (result['meta']?['currency'] ?? 'INR').toString();
          double unit = 1.0;
          if (cur == 'GBp' || cur == 'GBX') { unit = 0.01; cur = 'GBP'; }
          double fxRate = 1.0;
          if (!isIndex && cur != 'INR') {
            fxRate = await _fxToInr(cur);
            if (fxRate <= 0) {
              if (((stock['price'] as num?)?.toDouble() ?? 0) == 0) _safeSetState(() => stock['signal'] = 'FX rate nahi mila');
              continue;
            }
          }
          final double mult = isIndex ? 1.0 : unit * fxRate;
          final double price = rawPrice.toDouble() * mult;
          final List<dynamic> closes = quote['close'] ?? [];
          final List<dynamic> opens = quote['open'] ?? [];
          final List<dynamic> highs = quote['high'] ?? [];
          final List<dynamic> lows = quote['low'] ?? [];
          final List<dynamic> timestamps = (result['timestamp'] as List?) ?? [];
          final List<double> validCloses = closes.whereType<num>().map((e) => e.toDouble() * mult).toList();

          // Build true weekly closing samples from daily timestamps (last trading close per ISO week).
          final Map<String, double> weeklyByKey = {};
          for (int i = 0; i < timestamps.length && i < closes.length; i++) {
            if (timestamps[i] is! num || closes[i] is! num) continue;
            final date = DateTime.fromMillisecondsSinceEpoch((timestamps[i] as num).toInt() * 1000, isUtc: true);
            final thursday = date.add(Duration(days: 4 - (date.weekday == 7 ? 7 : date.weekday)));
            final weekKey = '${thursday.year}-${thursday.month}-${thursday.day}';
            weeklyByKey[weekKey] = (closes[i] as num).toDouble() * mult;
          }
          final List<double> weeklyCloses = weeklyByKey.values.toList();
          final double weeklyRsi = calculateRSI(weeklyCloses, 14);

          final double rsi = calculateRSI(validCloses, 14);
          final double ma20 = calculateMA20(validCloses);
          final double ema9 = calculateEMA(validCloses, 9);
          final double ema20 = calculateEMA(validCloses, 20);
          final double ema50 = calculateEMA(validCloses, 50);
          final double macd = calculateMACD(validCloses);
          final int backtestScore = calculateBacktestScore(validCloses);

          String signal = 'HOLD 🟡';
          if (rsi < 30) signal = 'STRONG BUY 🟢';
          if (rsi > 70) signal = 'STRONG SELL 🔴';

          final List<CandleData> candles = [];
          final int len = closes.length;
          final int start = len > 30 ? len - 30 : 0;
          for (int i = start; i < len; i++) {
            if (closes[i] is num && opens[i] is num && highs[i] is num && lows[i] is num) {
              candles.add(CandleData(x: (i - start).toDouble(), open: (opens[i] as num).toDouble() * mult, close: (closes[i] as num).toDouble() * mult, high: (highs[i] as num).toDouble() * mult, low: (lows[i] as num).toDouble() * mult));
            }
          }

          String pattern = detectPattern(candles);
          double executionPrice = price;

          // Five-minute feed is used only for paper automation; Yahoo is unofficial and may delay/deny it.
          try {
            final intradayUri = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(stock['symbol'])}?interval=5m&range=5d');
            final intradayResponse = await http.get(intradayUri, headers: {'User-Agent':'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
            if (intradayResponse.statusCode == 200) {
              final intradayJson = json.decode(intradayResponse.body);
              final intradayResult = intradayJson['chart']?['result'];
              if (intradayResult is List && intradayResult.isNotEmpty && intradayResult.first != null) {
                final ir = intradayResult.first;
                final iq = ir['indicators']?['quote']?[0];
                final ic = (iq?['close'] as List?) ?? <dynamic>[];
                final it = (ir['timestamp'] as List?) ?? <dynamic>[];
                final iv = (iq?['volume'] as List?) ?? <dynamic>[];
                final List<double> fiveCloses = <double>[];
                final List<int> fiveTimes = <int>[];
                final List<double> fiveVolumes = <double>[];
                for (int j=0; j<ic.length && j<it.length; j++) {
                  if (ic[j] is num && it[j] is num && (ic[j] as num).toDouble() > 0) {
                    final int stamp = (it[j] as num).toInt();
                    final int nowSeconds = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
                    // Ignore the still-forming five-minute candle to avoid look-ahead/partial-bar signals.
                    if (stamp + 300 <= nowSeconds) {
                      fiveCloses.add((ic[j] as num).toDouble() * mult);
                      fiveTimes.add(stamp);
                      fiveVolumes.add(j < iv.length && iv[j] is num ? (iv[j] as num).toDouble() : 0.0);
                    }
                  }
                }
                stock['fiveMinuteCloses'] = fiveCloses;
                stock['fiveMinuteTimes'] = fiveTimes;
                stock['fiveMinuteVolumes'] = fiveVolumes;
                if (fiveCloses.isNotEmpty) { stock['fiveMinutePrice'] = fiveCloses.last; executionPrice = fiveCloses.last; }
              }
            }
          } catch (intradayError) {
            debugPrint('5m data unavailable for ${stock['symbol']}: $intradayError');
          }

          if (stock['symbol'] == '^NSEI' && validCloses.length > 1) {
            double prevClose = validCloses[validCloses.length - 2];
            double changePercent = ((price - prevClose) / prevClose) * 100;
            if (changePercent > 1.0) { marketMood = 'GREED 🟢'; moodColor = Colors.green; }
            else if (changePercent < -1.0) { marketMood = 'FEAR 🔴'; moodColor = Colors.red; }
            else { marketMood = 'NEUTRAL 🟡'; moodColor = Colors.orange; }
          }

          _safeSetState(() {
            stock['price'] = executionPrice;
            stock['nativePrice'] = executionPrice / (mult <= 0 ? 1.0 : mult);
            stock['currency'] = isIndex ? 'pts' : cur;
            stock['fx'] = mult;
            stock['lastTradeSec'] = (result['meta']?['regularMarketTime'] as num?)?.toInt() ?? 0;
            stock['lastFetchMs'] = DateTime.now().millisecondsSinceEpoch;
            stock['rsi'] = rsi; stock['weeklyRsi'] = weeklyRsi;
            stock['ma20'] = ma20; stock['ema9'] = ema9; stock['ema20'] = ema20; stock['ema50'] = ema50; stock['macd'] = macd; stock['dataPoints'] = validCloses.length;
            stock['signal'] = signal; stock['candles'] = candles;
            stock['backtestScore'] = backtestScore; stock['pattern'] = pattern;
            generateCommand(stock);
          });
          _updateStaleness();
          await _processFiveMinuteBars(stock);
        } catch (e) {
          debugPrint('Fetch error ${stock['symbol']}: $e');
          if (stock['price'] == 0.0) _safeSetState(() => stock['signal'] = 'Error ❌');
        }
      }
    } finally { _fetching = false; _updateStaleness(); _safeSetState(() {}); await _saveState(); }
  }

  final Map<String, Map<String, double>> _fxCache = {};
  final Map<String, bool> _staleMarket = {};

  Future<double> _fxToInr(String cur) async {
    final cached = _fxCache[cur];
    final double nowMs = DateTime.now().millisecondsSinceEpoch.toDouble();
    if (cached != null && nowMs - (cached['ts'] ?? 0.0) < 30 * 60 * 1000) return cached['rate'] ?? 0.0;
    try {
      final url = Uri.parse('https://query1.finance.yahoo.com/v8/finance/chart/${cur}INR=X?interval=1d&range=5d');
      final response = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final raw = data['chart']?['result']?[0]?['meta']?['regularMarketPrice'];
        if (raw is num && raw > 0) {
          _fxCache[cur] = {'rate': raw.toDouble(), 'ts': nowMs};
          return raw.toDouble();
        }
      }
    } catch (e) {
      debugPrint('FX fetch failed $cur: $e');
    }
    return cached?['rate'] ?? 0.0; // last known rate if the live one is unavailable
  }

  // A market that SHOULD be open but sends no fresh prices is a holiday (or a data outage): do not trade on it.
  void _updateStaleness() {
    final nowUtc = DateTime.now().toUtc();
    final int nowSec = nowUtc.millisecondsSinceEpoch ~/ 1000;
    for (final code in kMarketOrder) {
      if (!kMarkets[code]!.isOpenAt(nowUtc)) { _staleMarket[code] = false; continue; }
      final times = stocks
          .where((s) => marketCodeForSymbol(s['symbol'].toString()) == code)
          .map((s) => (s['lastTradeSec'] as num?)?.toInt() ?? 0)
          .where((t) => t > 0)
          .toList();
      if (times.isEmpty) { _staleMarket[code] = false; continue; }
      _staleMarket[code] = !times.any((t) => nowSec - t <= 30 * 60);
    }
  }

  String _popupStatus(String? symbol) {
    if (symbol == null) return marketStatus;
    final m = marketForSymbol(symbol);
    final nowUtc = DateTime.now().toUtc();
    if (m.isOpenAt(nowUtc) && _staleMarket[m.code] == true) return '${m.flag} ${m.name}: aaj holiday lag raha hai ya live data nahi aa raha.';
    final next = m.nextOpenUtc(nowUtc);
    return '${m.flag} ${m.name} abhi band hai.${next == null ? '' : '\nAgla open: ${formatIst(next)}'}';
  }

  String _popupHours(String? symbol) {
    if (symbol == null) return '⏰ Market Time: 9:15 AM - 3:30 PM (Mon-Fri)';
    final m = marketForSymbol(symbol);
    return '⏰ ${m.name}: ${m.hoursInIst(DateTime.now().toUtc())} (Mon-Fri)';
  }

  void _showMarketInfo(String code) {
    final m = kMarkets[code]!;
    final nowUtc = DateTime.now().toUtc();
    final bool open = m.isOpenAt(nowUtc);
    final bool stale = open && _staleMarket[code] == true;
    final next = m.nextOpenUtc(nowUtc);
    final String status = stale ? 'Holiday / live data nahi aa raha ⚪' : (open ? 'Open 🟢' : 'Closed 🔴');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C212E),
        title: Text('${m.flag} ${m.name}', style: const TextStyle(color: Colors.white)),
        content: Text(
          'Status: $status\nTiming: ${m.hoursInIst(nowUtc)} (Mon-Fri)\n${open ? '' : 'Agla open: ${next == null ? '-' : formatIst(next)}\n'}\nAuto-trade is market ke shares par sirf tab chalega jab ye market open ho.',
          style: const TextStyle(color: Colors.white70, height: 1.5),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK', style: TextStyle(color: Color(0xFFD4AF37))))],
      ),
    );
  }

  Widget _marketChipsBar() {
    final nowUtc = DateTime.now().toUtc();
    final codes = kMarketOrder.where((c) => stocks.any((s) => marketCodeForSymbol(s['symbol'].toString()) == c)).toList();
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: codes.map((c) {
          final m = kMarkets[c]!;
          final bool scheduled = m.isOpenAt(nowUtc);
          final bool stale = scheduled && _staleMarket[c] == true;
          final bool open = scheduled && !stale;
          final Color color = open ? Colors.green : (stale ? Colors.grey : Colors.red);
          final String label = open ? 'Open 🟢' : (stale ? 'Holiday? ⚪' : 'Closed 🔴');
          return GestureDetector(
            onTap: () => _showMarketInfo(c),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withOpacity(0.7))),
              child: Center(child: Text('${m.flag} ${m.shortName} $label', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold))),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _bellButton() {
    return ValueListenableBuilder<List<AppNotification>>(
      valueListenable: NotificationStore.instance.items,
      builder: (ctx, list, _) {
        final int unread = list.where((n) => !n.read).length;
        return GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.notifications, color: Color(0xFFD4AF37))),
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
            ],
          ),
        );
      },
    );
  }

  double get holdingsValue { double total = 0; for (var stock in stocks) { String sym = stock['symbol']; if (holdings.containsKey(sym)) total += holdings[sym]!['qty']! * stock['price']; } return total; }
  double get totalPL => virtualBalance + holdingsValue - startingBalance;
  double get todayPL => virtualBalance + holdingsValue - sessionStartBalance;

  double calculateSmartQty(double price) {
    if (price <= 0) return 1;
    final double riskPerTrade = virtualBalance * 0.02;
    final double slDistance = price * 0.003;
    if (slDistance <= 0 || riskPerTrade <= 0) return 0;
    final double riskBasedQty = riskPerTrade / slDistance;
    final double capitalBasedQty = virtualBalance / price;
    final double quantity = math.min(riskBasedQty, capitalBasedQty).floorToDouble();
    return quantity >= 1 ? quantity : 0;
  }

  void _showAddStockDialog() {
    final nameController = TextEditingController();
    final symbolController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C212E),
        title: const Text('➕ Add Stock', style: TextStyle(color: Colors.white)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameController, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Naam (jaise: SBI)', hintStyle: TextStyle(color: Colors.grey))),
          const SizedBox(height: 10),
          TextField(controller: symbolController, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Yahoo Symbol (jaise: SBIN.NS ya AAPL)', hintStyle: TextStyle(color: Colors.grey))),
          const SizedBox(height: 8),
          const Text('Tips: .NS = India, .L = UK, .DE = Germany, .T = Japan, bina suffix = USA (AAPL, TSLA)', style: TextStyle(color: Colors.grey, fontSize: 11)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL', style: TextStyle(color: Colors.grey))),
          ElevatedButton(onPressed: () {
            String name = nameController.text.trim();
            String symbol = symbolController.text.trim();
            if (name.isEmpty || symbol.isEmpty) { showMsg('Dono field bharo!'); return; }
            if (stocks.any((s) => s['symbol'] == symbol)) { showMsg('Ye stock pehle se hai!'); return; }
            Navigator.pop(ctx);
            _safeSetState(() {
              stocks.add({'name': name.toUpperCase(), 'symbol': symbol, 'price': 0.0, 'rsi': 50.0, 'weeklyRsi': 50.0, 'ma20': 0.0, 'ema9': 0.0, 'ema20': 0.0, 'ema50': 0.0, 'macd': 0.0, 'dataPoints': 0, 'signal': 'Loading...', 'candles': <CandleData>[], 'backtestScore': 0, 'command': '', 'commandColor': Colors.grey, 'prevCommand': '', 'pattern': '...', 'aiReason': ''});
            });
            showMsg('✅ $name add ho gaya!');
            _saveState();
            fetchMarketData();
          }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black), child: const Text('ADD')),
        ],
      ),
    );
  }

  void _showPortfolioDetail() {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: const Color(0xFF0B0E14),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(20), constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[800], borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 15),
            const Text("📊 Portfolio Details", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            Row(children: [Expanded(child: _miniStat('Invested', '₹${(startingBalance - virtualBalance).toStringAsFixed(0)}')), Expanded(child: _miniStat('Current', '₹${(virtualBalance + holdingsValue).toStringAsFixed(0)}'))]),
            const SizedBox(height: 10),
            Row(children: [Expanded(child: _miniStat('Today P/L', '${todayPL >= 0 ? "+" : ""}₹${todayPL.toStringAsFixed(0)}', color: todayPL >= 0 ? Colors.green : Colors.red)), Expanded(child: _miniStat('Total P/L', '${totalPL >= 0 ? "+" : ""}₹${totalPL.toStringAsFixed(0)}', color: totalPL >= 0 ? Colors.green : Colors.red))]),
            const SizedBox(height: 20),
            const Text("📋 Holdings Details", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Expanded(child: holdings.isEmpty ? const Center(child: Text("Kuch hold nahi kar rahe", style: TextStyle(color: Colors.grey))) : ListView(children: holdings.keys.map((sym) {
              Map<String, dynamic> stock = stocks.firstWhere((s) => s['symbol'] == sym, orElse: () => <String, dynamic>{});
              if (stock.isEmpty) return const SizedBox.shrink();
              double qty = holdings[sym]!['qty']!; double avg = holdings[sym]!['avg']!;
              double target = holdings[sym]!['target'] ?? 0; double sl = holdings[sym]!['sl'] ?? 0;
              double current = stock['price'] ?? 0; double invested = avg * qty;
              double currentValue = current * qty; double pl = currentValue - invested;
              double plPercent = invested > 0 ? (pl / invested) * 100 : 0;
              return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(10)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${_flagOf(sym)} ${stock['name'] ?? sym}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), Text(pl >= 0 ? '+₹${pl.toStringAsFixed(0)}' : '₹${pl.toStringAsFixed(0)}', style: TextStyle(color: pl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold))]),
                  const SizedBox(height: 8),
                  Row(children: [Expanded(child: _detailRow('Qty', '$qty units')), Expanded(child: _detailRow('Avg', '₹${avg.toStringAsFixed(0)}'))]),
                  const SizedBox(height: 5),
                  Row(children: [Expanded(child: _detailRow('Current', '₹${current.toStringAsFixed(0)}')), Expanded(child: _detailRow('P/L %', '${plPercent.toStringAsFixed(1)}%', color: pl >= 0 ? Colors.green : Colors.red))]),
                  const SizedBox(height: 5),
                  Row(children: [Expanded(child: _detailRow('Invested', '₹${invested.toStringAsFixed(0)}')), Expanded(child: _detailRow('Value', '₹${currentValue.toStringAsFixed(0)}'))]),
                  const SizedBox(height: 5),
                  Row(children: [Expanded(child: _detailRow('Target', '₹${target.toStringAsFixed(0)}', color: Colors.green)), Expanded(child: _detailRow('Trailing SL', '₹${sl.toStringAsFixed(0)}', color: Colors.red))]),
                ]));
            }).toList())),
          ]),
        );
      },
    );
  }

  Widget _detailRow(String label, String value, {Color? color}) { return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)), Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 12, fontWeight: FontWeight.bold))]); }

  void _showWalletDetails() {
    showModalBottomSheet(context: context, backgroundColor: const Color(0xFF1C212E), shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Container(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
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
          SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () { Navigator.pop(ctx); setState(() => _selectedIndex = 3); }, icon: const Icon(Icons.smart_toy), label: const Text("Ask AI Assistant"), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black, padding: const EdgeInsets.all(15)))),
        ]));
      },
    );
  }

  Widget _summaryRow(String label, String value, {Color? color, bool isBold = false}) { return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: TextStyle(color: Colors.grey, fontSize: 14, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)), Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 16, fontWeight: isBold ? FontWeight.bold : FontWeight.normal))]); }

  void showMotivationPopup({String? symbol}) {
    showDialog(context: context, builder: (ctx) => AlertDialog(backgroundColor: const Color(0xFF1C212E), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(children: [Icon(Icons.lightbulb, color: Color(0xFFD4AF37), size: 30), SizedBox(width: 10), Text('Market Band Hai!', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold))]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_popupStatus(symbol), style: const TextStyle(color: Colors.grey, fontSize: 14)),
        const SizedBox(height: 20),
        Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD4AF37), width: 1)), child: Text(randomMotivation, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500, height: 1.5))),
        const SizedBox(height: 15),
        Text(_popupHours(symbol), style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ]),
      actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black), child: const Text('SAMAJH GAYA! 💪'))],
    ));
  }

  void quickBuy(String stockName, String symbol, double price) {
    if (!_marketOpenFor(symbol)) { showMotivationPopup(symbol: symbol); return; }
    if (symbol.startsWith('^') && marketCodeForSymbol(symbol) != 'IN') { showMsg('Foreign index me trade nahi hota. Koi share choose karo.'); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    double qty = calculateSmartQty(price);
    if (qty < 1) { showMsg('Risk budget ya available capital ek unit ke liye kaafi nahi hai.'); return; }
    double total = price * qty;
    if (total > virtualBalance) { showMsg('Wallet me ₹${total.toStringAsFixed(0)} nahi hai!'); return; }
    double targetPercent = getProfitTargetPercent();
    double target = price * (1 + targetPercent / 100);
    double sl = price * 0.997;
    _targetNotified[symbol] = false; _slNotified[symbol] = false;
    setState(() {
      virtualBalance -= total;
      holdings[symbol] = {'qty': qty, 'avg': price, 'target': target, 'sl': sl, 'buyTime': DateTime.now().millisecondsSinceEpoch.toDouble()};
      trades.add({'type': 'BUY', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'time': DateTime.now().toString().substring(0, 16), 'note': 'Auto BUY - ${getModeName()}'});
    });
    _saveState();
    showMsg('✅ BUY $qty units @ ₹${price.toStringAsFixed(0)} | Target: ₹${target.toStringAsFixed(0)}, TSL: ₹${sl.toStringAsFixed(0)}');
    sendNotif('✅ BUY: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\nTarget: ₹${target.toStringAsFixed(0)} | Trailing SL: ₹${sl.toStringAsFixed(0)}', 5000 + stocks.indexWhere((s) => s['symbol'] == symbol));
  }

  void quickSell(String stockName, String symbol, double price) {
    if (!_marketOpenFor(symbol)) { showMotivationPopup(symbol: symbol); return; }
    if (symbol.startsWith('^') && marketCodeForSymbol(symbol) != 'IN') { showMsg('Foreign index me trade nahi hota. Koi share choose karo.'); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    double heldQty = holdings[symbol]?['qty'] ?? 0;
    if (heldQty <= 0) { showMsg('⚠️ Tumhare paas $stockName nahi hai!'); return; }
    double avgBuy = holdings[symbol]!['avg']!;
    double profit = (price - avgBuy) * heldQty;
    double total = price * heldQty;
    setState(() { virtualBalance += total; holdings.remove(symbol); trades.add({'type': 'SELL', 'stock': stockName, 'price': price, 'qty': heldQty, 'total': total, 'profit': profit, 'time': DateTime.now().toString().substring(0, 16), 'note': 'Auto SELL - ${getModeName()}'}); });
    _saveState();
    String pText = profit >= 0 ? '📈 PROFIT +₹${profit.toStringAsFixed(0)}' : '📉 LOSS ₹${profit.toStringAsFixed(0)}';
    showMsg('✅ SELL ho gaya! $pText');
    sendNotif(profit >= 0 ? '💰 PROFIT: $stockName' : '📉 LOSS: $stockName', '$heldQty units @ ₹${price.toStringAsFixed(0)}\n$pText', 6000 + stocks.indexWhere((s) => s['symbol'] == symbol));
  }

  void showTradeDialog(String stockName, String symbol, double price, String type) {
    if (!_marketOpenFor(symbol)) { showMotivationPopup(symbol: symbol); return; }
    if (symbol.startsWith('^') && marketCodeForSymbol(symbol) != 'IN') { showMsg('Foreign index me trade nahi hota. Koi share choose karo.'); return; }
    if (price <= 0) { showMsg('Price abhi load nahi hua, thoda wait karo.'); return; }
    final qtyController = TextEditingController(); final targetController = TextEditingController(); final slController = TextEditingController(); final noteController = TextEditingController();
    showDialog(context: context, builder: (ctx) => AlertDialog(backgroundColor: const Color(0xFF1C212E), title: Text('$type • $stockName', style: const TextStyle(color: Colors.white)),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Live Price: ₹${price.toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey)), const SizedBox(height: 15),
        TextField(controller: qtyController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Quantity (Units)', hintStyle: TextStyle(color: Colors.grey), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))))),
        const SizedBox(height: 10),
        TextField(controller: targetController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Target Price (Optional)', hintStyle: TextStyle(color: Colors.green), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.green)))),
        const SizedBox(height: 10),
        TextField(controller: slController, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Stop Loss (Optional)', hintStyle: TextStyle(color: Colors.red), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.red)))),
        const SizedBox(height: 10),
        TextField(controller: noteController, maxLines: 2, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Trade Reason (Optional)', hintStyle: TextStyle(color: Colors.grey), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))))),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL', style: TextStyle(color: Colors.grey))), ElevatedButton(onPressed: () {
        double qty = double.tryParse(qtyController.text) ?? 0; double target = double.tryParse(targetController.text) ?? 0; double sl = double.tryParse(slController.text) ?? 0; String note = noteController.text.trim();
        if (qty <= 0) { showMsg('Quantity daalo pehle!'); return; }
        Navigator.pop(ctx); executeTrade(stockName, symbol, price, qty, type, target, sl, note);
      }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black), child: const Text('CONFIRM'))],
    ));
  }

  void executeTrade(String stockName, String symbol, double price, double qty, String type, double target, double sl, String note) {
    if (!_marketOpenFor(symbol)) { showMotivationPopup(symbol: symbol); return; }
    if (symbol.startsWith('^') && marketCodeForSymbol(symbol) != 'IN') { showMsg('Foreign index me trade nahi hota. Koi share choose karo.'); return; }
    double total = price * qty;
    if (type == 'BUY') {
      if (total > virtualBalance) { showMsg('Wallet me ₹${total.toStringAsFixed(0)} nahi hai!'); return; }
      _targetNotified[symbol] = false; _slNotified[symbol] = false;
      setState(() {
        virtualBalance -= total;
        if (holdings.containsKey(symbol)) { double oldQty = holdings[symbol]!['qty']!; double oldAvg = holdings[symbol]!['avg']!; double newQty = oldQty + qty; double newAvg = (oldQty * oldAvg + qty * price) / newQty; holdings[symbol] = {'qty': newQty, 'avg': newAvg, 'target': target > 0 ? target : (holdings[symbol]!['target'] ?? 0), 'sl': sl > 0 ? sl : (holdings[symbol]!['sl'] ?? 0)}; }
        else { holdings[symbol] = {'qty': qty, 'avg': price, 'target': target, 'sl': sl}; }
        trades.add({'type': 'BUY', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'time': DateTime.now().toString().substring(0, 16), 'note': note});
      });
      showMsg('✅ BUY ho gaya! ₹${total.toStringAsFixed(0)} wallet se kata.');
      sendNotif('✅ BUY: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\nTotal: ₹${total.toStringAsFixed(0)}', 5000 + stocks.indexWhere((s) => s['symbol'] == symbol));
    } else {
      double heldQty = holdings[symbol]?['qty'] ?? 0;
      if (heldQty < qty) { showMsg('⚠️ Tumhare paas sirf $heldQty units hain $stockName ke!'); return; }
      double avgBuy = holdings[symbol]!['avg']!; double profit = (price - avgBuy) * qty;
      setState(() {
        virtualBalance += total; double newQty = heldQty - qty;
        if (newQty <= 0) { holdings.remove(symbol); } else { holdings[symbol] = {'qty': newQty, 'avg': avgBuy, 'target': target > 0 ? target : (holdings[symbol]!['target'] ?? 0), 'sl': sl > 0 ? sl : (holdings[symbol]!['sl'] ?? 0)}; }
        trades.add({'type': 'SELL', 'stock': stockName, 'price': price, 'qty': qty, 'total': total, 'profit': profit, 'time': DateTime.now().toString().substring(0, 16), 'note': note});
      });
      String pText = profit >= 0 ? '📈 PROFIT +₹${profit.toStringAsFixed(0)}' : '📉 LOSS ₹${profit.toStringAsFixed(0)}';
      showMsg('✅ SELL ho gaya! ₹${total.toStringAsFixed(0)} wallet me aaya. $pText');
      sendNotif(profit >= 0 ? '💰 PROFIT: $stockName' : '📉 LOSS: $stockName', '$qty units @ ₹${price.toStringAsFixed(0)}\n$pText', 6000 + stocks.indexWhere((s) => s['symbol'] == symbol));
    }
    _saveState();
  }

  void _openDetail(Map<String, dynamic> s) {
    final sym = s['symbol'].toString();
    final h = holdings[sym];
    DateTime? buyAt;
    if (h != null) {
      final ms = (h['buyTime'] ?? 0).toDouble();
      if (ms > 0) {
        buyAt = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
      } else {
        final b = trades.lastWhere(
            (t) => t['type'] == 'BUY' && t['stock'] == s['name'],
            orElse: () => <String, dynamic>{});
        buyAt = DateTime.tryParse(b['time']?.toString() ?? '');
      }
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => StockDetailScreen(
      stock: s,
      holding: h,
      buyAt: buyAt,
      flag: _flagOf(sym),
      priceLabel: _priceLabel(s),
      marketOpen: _marketOpenFor(sym),
      onBuy: () => quickBuy(s['name'], sym, s['price']),
      onSell: () => quickSell(s['name'], sym, s['price']),
    )));
  }

  void showMsg(String text) { if (!mounted) return; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text))); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: const Color(0xFF0B0E14), elevation: 0, bottom: PreferredSize(preferredSize: const Size.fromHeight(40), child: _marketChipsBar()),
        title: Row(children: [
          const Icon(Icons.trending_up, color: Color(0xFFD4AF37)), const SizedBox(width: 10),
          const Expanded(child: Text('SHARE SAFER PRO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
          _bellButton(), const SizedBox(width: 8),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: moodColor.withOpacity(0.2), borderRadius: BorderRadius.circular(10), border: Border.all(color: moodColor)),
            child: Text(marketMood, style: TextStyle(color: moodColor, fontSize: 10, fontWeight: FontWeight.bold))),
        ]),
        actions: const [ModeToggle(), SizedBox(width: 8)],
      ),
      body: IndexedStack(index: _selectedIndex, children: [_buildHomeTab(), _buildMarketsTab(), _buildTradesTab(), _buildAssistantTab(), _buildSettingsTab()]),
      bottomNavigationBar: BottomNavigationBar(backgroundColor: const Color(0xFF151A25), selectedItemColor: const Color(0xFFD4AF37), unselectedItemColor: Colors.grey, currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        items: const [BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'), BottomNavigationBarItem(icon: Icon(Icons.show_chart), label: 'Markets'), BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Trades'), BottomNavigationBarItem(icon: Icon(Icons.smart_toy), label: 'Assistant'), BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings')],
      ),
    );
  }

  Widget _buildHomeTab() {
    return SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GestureDetector(onTap: _showWalletDetails, child: Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('DEMO WALLET (Cash)', style: TextStyle(color: Color(0xFFD4AF37), letterSpacing: 1)), const Icon(Icons.touch_app, color: Colors.grey, size: 20)]),
          const SizedBox(height: 10), Text('₹${virtualBalance.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5), const Text('Tap for details • Virtual money only', style: TextStyle(color: Colors.grey, fontSize: 12)),
        ]))),
      const SizedBox(height: 15),
      Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: todayPL >= 0 ? const Color(0xFF0D3320) : const Color(0xFF331414), borderRadius: BorderRadius.circular(15), border: Border.all(color: todayPL >= 0 ? Colors.green : Colors.red, width: 2)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Icon(Icons.today, color: Color(0xFFD4AF37)), const SizedBox(width: 10), const Text("TODAY'S SESSION", style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold, letterSpacing: 1))]),
          const SizedBox(height: 12),
          Row(children: [Expanded(child: _miniStat('Started With', '₹${sessionStartBalance.toStringAsFixed(0)}')), Expanded(child: _miniStat('Current Value', '₹${(virtualBalance + holdingsValue).toStringAsFixed(0)}'))]),
          const SizedBox(height: 10),
          Row(children: [Expanded(child: _miniStat("Today's P/L", '${todayPL >= 0 ? "+" : ""}₹${todayPL.toStringAsFixed(0)}', color: todayPL >= 0 ? Colors.green : Colors.red)), Expanded(child: _miniStat('Total P/L', '${totalPL >= 0 ? "+" : ""}₹${totalPL.toStringAsFixed(0)}', color: totalPL >= 0 ? Colors.green : Colors.red))]),
          if (sessionStartTime != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Session started: ${sessionStartTime!.toString().substring(0, 16)}', style: const TextStyle(color: Colors.grey, fontSize: 10))),
        ])),
      const SizedBox(height: 20),
      const Text('📈 Portfolio Growth (Live)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
        child: SizedBox(height: 120, child: portfolioHistory.length > 1 ? CustomPaint(size: Size.infinite, painter: _LineChartPainter(portfolioHistory, portfolioHistory.last >= portfolioHistory.first ? Colors.green : Colors.red)) : const Center(child: Text('Data collect ho raha hai...', style: TextStyle(color: Colors.grey, fontSize: 12)))),
      ),
      const SizedBox(height: 20),
      const Text('Your Holdings (with Target/Trailing SL)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      if (holdings.isEmpty) const Text('Kuch hold nahi kar rahe abhi', style: TextStyle(color: Colors.grey)),
      ...stocks.where((s) => holdings.containsKey(s['symbol'])).map((s) {
        double qty = holdings[s['symbol']]!['qty']!; double avg = holdings[s['symbol']]!['avg']!;
        double target = holdings[s['symbol']]!['target'] ?? 0; double sl = holdings[s['symbol']]!['sl'] ?? 0;
        double current = s['price']; double pl = (current - avg) * qty;
        String statusText = ''; Color statusColor = Colors.grey;
        if (target > 0 && current >= target) { statusText = '🎯 TARGET HIT!'; statusColor = Colors.green; }
        else if (sl > 0 && current <= sl) { statusText = '🔒 SL HIT - SELL KARO!'; statusColor = Colors.red; }
        return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12), border: statusText.isNotEmpty ? Border.all(color: statusColor, width: 2) : null),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${_flagOf(s['symbol'].toString())} ${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), Text(pl >= 0 ? '+₹${pl.toStringAsFixed(0)}' : '₹${pl.toStringAsFixed(0)}', style: TextStyle(color: pl >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold))]),
            const SizedBox(height: 5), Text('$qty units @ ₹${avg.toStringAsFixed(0)} (Live: ₹${current.toStringAsFixed(0)})', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            const SizedBox(height: 8),
            Row(children: [Container(margin: const EdgeInsets.only(right: 10), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.green.withOpacity(0.2), borderRadius: BorderRadius.circular(4)), child: Text('T: ₹${target.toStringAsFixed(0)}', style: const TextStyle(color: Colors.green, fontSize: 12))), Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.red.withOpacity(0.2), borderRadius: BorderRadius.circular(4)), child: Text('TSL: ₹${sl.toStringAsFixed(0)}', style: const TextStyle(color: Colors.red, fontSize: 12)))]),
            if (statusText.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(statusText, style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 14))),
          ]));
      }),
      const SizedBox(height: 20),
      const Text('Top Movers (Live)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 15),
      ...[...stocks.where((s) => s['symbol'].toString().startsWith('^') && marketCodeForSymbol(s['symbol'].toString()) == 'IN').take(2), ...stocks.where((s) => !s['symbol'].toString().startsWith('^')).take(8)].map((s) => _stockCard(s)),
    ]));
  }

  Widget _miniStat(String label, String value, {Color? color}) { return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)), const SizedBox(height: 4), Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 16, fontWeight: FontWeight.bold))]); }

  Widget _buildPortfolioChart() {
    double totalValue = virtualBalance + holdingsValue;
    if (totalValue == 0) return const SizedBox.shrink();
    List<double> percentages = [virtualBalance]; List<String> labels = ['Cash']; List<Color> colors = [const Color(0xFFD4AF37)];
    for (var s in stocks) { if (holdings.containsKey(s['symbol'])) { double val = holdings[s['symbol']]!['qty']! * s['price']; percentages.add(val); labels.add('${_flagOf(s['symbol'].toString())} ${s['name']}'); colors.add(Colors.primaries[labels.length % Colors.primaries.length]); } }
    return Container(margin: const EdgeInsets.only(bottom: 20), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(children: [const Text('Portfolio Allocation', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 15),
        SizedBox(height: 150, width: 150, child: CustomPaint(painter: _PieChartPainter(percentages, colors))), const SizedBox(height: 15),
        Wrap(spacing: 10, runSpacing: 5, children: List.generate(labels.length, (i) => Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 10, height: 10, decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle)), const SizedBox(width: 5), Text('${labels[i]} (${((percentages[i] / totalValue) * 100).toStringAsFixed(0)}%)', style: const TextStyle(color: Colors.grey, fontSize: 10))]))),
      ]));
  }

  Widget _buildWinLossChart() {
    List<Map<String, dynamic>> sellTrades = trades.where((t) => t['type'] == 'SELL' && t['profit'] != null).toList();
    if (sellTrades.isEmpty) return const SizedBox.shrink();
    int wins = sellTrades.where((t) => (t['profit'] as double) > 0).length; int losses = sellTrades.where((t) => (t['profit'] as double) <= 0).length;
    return Container(margin: const EdgeInsets.only(bottom: 20), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(children: [const Text('🏆 Win/Loss Ratio', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 15),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [SizedBox(height: 100, width: 100, child: CustomPaint(painter: _PieChartPainter([wins.toDouble(), losses.toDouble()], [Colors.green, Colors.red]))), const SizedBox(width: 20),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('🟢 Wins: $wins', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)), const SizedBox(height: 5), Text('🔴 Losses: $losses', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold))])]),
      ]));
  }

  Widget _buildPerformanceAnalytics() {
    List<Map<String, dynamic>> sellTrades = trades.where((t) => t['type'] == 'SELL' && t['profit'] != null).toList();
    int totalSellTrades = sellTrades.length; int winningTrades = sellTrades.where((t) => (t['profit'] as double) > 0).length;
    double winRate = totalSellTrades > 0 ? (winningTrades / totalSellTrades) * 100 : 0;
    double totalProfit = sellTrades.fold<double>(0, (sum, t) => sum + (t['profit'] as double));
    double avgProfit = totalSellTrades > 0 ? totalProfit / totalSellTrades : 0;
    double bestTrade = sellTrades.isEmpty ? 0 : sellTrades.map((t) => t['profit'] as double).reduce((a, b) => a > b ? a : b);
    double worstTrade = sellTrades.isEmpty ? 0 : sellTrades.map((t) => t['profit'] as double).reduce((a, b) => a < b ? a : b);
    double peak = portfolioHistory.isEmpty ? startingBalance : portfolioHistory.first;
    double maxDrawdown = 0;
    for (final value in portfolioHistory) {
      if (value > peak) peak = value;
      if (peak > 0) maxDrawdown = math.max(maxDrawdown, ((peak - value) / peak) * 100).toDouble();
    }
    final int demoDays = demoStartAt == null ? 0 : DateTime.now().difference(demoStartAt!).inDays.clamp(0, 30).toInt();
    return Container(margin: const EdgeInsets.only(bottom: 20), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('📊 Performance Analytics', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 15),
        Row(children: [Expanded(child: _analyticsBox('Win Rate', '${winRate.toStringAsFixed(0)}%', winRate >= 50 ? Colors.green : Colors.orange)), const SizedBox(width: 10), Expanded(child: _analyticsBox('Avg Profit', '₹${avgProfit.toStringAsFixed(0)}', avgProfit >= 0 ? Colors.green : Colors.red))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: _analyticsBox('Best Trade', '₹${bestTrade.toStringAsFixed(0)}', Colors.green)), const SizedBox(width: 10), Expanded(child: _analyticsBox('Worst Trade', '₹${worstTrade.toStringAsFixed(0)}', Colors.red))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: _analyticsBox('Total Trades', '$totalSellTrades', const Color(0xFFD4AF37))), const SizedBox(width: 10), Expanded(child: _analyticsBox('Total P/L', '₹${totalProfit.toStringAsFixed(0)}', totalProfit >= 0 ? Colors.green : Colors.red))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: _analyticsBox('Max Drawdown', '${maxDrawdown.toStringAsFixed(2)}%', Colors.orange)), const SizedBox(width: 10), Expanded(child: _analyticsBox('30-Day Test', '$demoDays / 30 days', const Color(0xFFD4AF37)))]),
      ]));
  }

  Widget _analyticsBox(String label, String value, Color color) { return Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(8)), child: Column(children: [Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)), const SizedBox(height: 5), Text(value, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.bold))])); }

  Widget _buildTradeJournal() {
    List<Map<String, dynamic>> tradesWithNotes = trades.reversed.toList(); // newest first, manual trades included
    if (tradesWithNotes.isEmpty) return const SizedBox.shrink();
    return Container(margin: const EdgeInsets.only(bottom: 20), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('📝 Trade Journal', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 15),
        ...tradesWithNotes.take(10).map((t) => Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Text(t['type'] == 'BUY' ? '🟢' : '🔴', style: const TextStyle(fontSize: 16)), const SizedBox(width: 8), Expanded(child: Text('${_flagForName(t['stock'])}${t['stock']} • ${t['time']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)))]), const SizedBox(height: 5), Text((t['note'] ?? '').toString().isEmpty ? (t['type'] == 'BUY' ? 'Manual BUY' : 'Manual SELL') : t['note'].toString(), style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic))]))),
      ]));
  }

  Widget _buildHoldSection() {
    List<Map<String, dynamic>> holdingStocks = stocks.where((s) => holdings.containsKey(s['symbol'])).toList();
    if (holdingStocks.isEmpty) return const SizedBox.shrink();
    return Container(margin: const EdgeInsets.only(bottom: 20), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("⏱️ Hold Time Guide (Sirf Tumhare Stocks)", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
        ...holdingStocks.map((s) { String command = s['command'] ?? '🟡 HOLD'; double rsi = s['rsi'] ?? 50; String advice = getActionAdvice(command, rsi, true); Color adviceColor = command.contains('SELL') ? Colors.red : command.contains('BUY') ? Colors.green : Colors.orange;
          return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: adviceColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [Icon(adviceColor == Colors.red ? Icons.warning : Icons.access_time, color: adviceColor, size: 20), const SizedBox(width: 10), Expanded(child: Text('${_flagOf(s['symbol'].toString())} ${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))), Expanded(child: Text(advice, style: TextStyle(color: adviceColor, fontWeight: FontWeight.bold, fontSize: 12), textAlign: TextAlign.right))]));
        }),
      ]));
  }

  Widget _buildAssistantTab() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text("🤖 AI Assistant Pro", style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
      const Text("Main tera portfolio analyze karke bataunga ki kya karna chahiye.", style: TextStyle(color: Colors.grey)), const SizedBox(height: 10),
      Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFD4AF37).withOpacity(0.1), borderRadius: BorderRadius.circular(8)), child: Row(children: [const Icon(Icons.shield, color: Color(0xFFD4AF37)), const SizedBox(width: 10), Expanded(child: Text('Mode: ${getModeName()} | Smart Qty | Multi-Timeframe | Trailing SL', style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold, fontSize: 12)))])),
      const SizedBox(height: 20),
      GestureDetector(onTap: _showPortfolioDetail, child: Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37), width: 2)),
        child: Row(children: [const Icon(Icons.pie_chart, color: Color(0xFFD4AF37), size: 40), const SizedBox(width: 15), const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('📊 Portfolio', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)), SizedBox(height: 5), Text('Tap to see details & P/L', style: TextStyle(color: Colors.grey, fontSize: 12))])), const Icon(Icons.arrow_forward_ios, color: Color(0xFFD4AF37))]))),
      const SizedBox(height: 20),
      _buildPortfolioChart(), _buildWinLossChart(),
      if (trades.isNotEmpty) _buildPerformanceAnalytics(), _buildTradeJournal(), _buildHoldSection(),
      const SizedBox(height: 20),
      const Text("🤖 AI Commands (One-Click Trade)", style: TextStyle(color: Color(0xFFD4AF37), fontSize: 18, fontWeight: FontWeight.bold)), const SizedBox(height: 5),
      const Text("⚡ Button blink karega jab action lena ho — box nahi!", style: TextStyle(color: Colors.grey, fontSize: 12)), const SizedBox(height: 15),
      ...stocks.map((s) {
        String command = s['command'] ?? 'Loading...'; Color commandColor = s['commandColor'] ?? Colors.grey;
        String aiReason = s['commandReason'] ?? ''; String pattern = s['pattern'] ?? '';
        int backtestScore = s['backtestScore'] ?? 0; double ma20 = s['ma20'] ?? 0; double weeklyRsi = s['weeklyRsi'] ?? 50;
        bool isHolding = holdings.containsKey(s['symbol']); bool isSell = command.contains('SELL'); bool isBuy = command.contains('BUY');
        String holdTime = getActionAdvice(command, s['rsi'] ?? 50, isHolding); double smartQty = calculateSmartQty(s['price'] ?? 1);
        return Container(margin: const EdgeInsets.only(bottom: 15), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12), border: Border.all(color: commandColor, width: 2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${_flagOf(s['symbol'].toString())} ${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), Text(_priceLabel(s), style: const TextStyle(color: Colors.grey))]),
            const SizedBox(height: 10),
            Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: commandColor.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(command, style: TextStyle(color: commandColor, fontSize: 18, fontWeight: FontWeight.bold)), const SizedBox(height: 5),
                Text('🧠 $aiReason', style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.4)), const SizedBox(height: 5),
                Text('⏱️ $holdTime', style: TextStyle(color: commandColor, fontSize: 12, fontWeight: FontWeight.bold)), const SizedBox(height: 5),
                Row(children: [Text('📊 $pattern', style: const TextStyle(color: Colors.white70, fontSize: 11)), const SizedBox(width: 10), Text('📈 Weekly RSI: ${weeklyRsi.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white70, fontSize: 11))]),
                const SizedBox(height: 5),
                Row(children: [const Text('RSI: ', style: TextStyle(color: Colors.grey, fontSize: 11)), Text('${(s['rsi'] as double).toStringAsFixed(1)}', style: const TextStyle(color: Colors.white, fontSize: 11)), const SizedBox(width: 15), const Text('MA20: ', style: TextStyle(color: Colors.grey, fontSize: 11)), Text('₹${ma20.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white, fontSize: 11)), const SizedBox(width: 15), const Text('History: ', style: TextStyle(color: Colors.grey, fontSize: 11)), Text('$backtestScore%', style: TextStyle(color: backtestScore >= 70 ? Colors.green : Colors.orange, fontSize: 11))]),
              ])),
            const SizedBox(height: 8),
            Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.blue.withOpacity(0.1), borderRadius: BorderRadius.circular(6)), child: Text('💰 Smart Qty: $smartQty units (2% Risk)', style: const TextStyle(color: Colors.blue, fontSize: 12, fontWeight: FontWeight.bold))),
            const SizedBox(height: 12),
            Row(children: [Expanded(child: BlinkBox(shouldBlink: isBuy && !isHolding, child: ElevatedButton.icon(onPressed: isHolding ? null : () => quickBuy(s['name'], s['symbol'], s['price']), icon: const Icon(Icons.shopping_cart, size: 18), label: const Text('BUY', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)), style: ElevatedButton.styleFrom(backgroundColor: isHolding ? Colors.grey : Colors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12))))), const SizedBox(width: 10), Expanded(child: BlinkBox(shouldBlink: isSell && isHolding, child: ElevatedButton.icon(onPressed: isHolding ? () => quickSell(s['name'], s['symbol'], s['price']) : null, icon: const Icon(Icons.sell, size: 18), label: const Text('SELL', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)), style: ElevatedButton.styleFrom(backgroundColor: isHolding ? const Color(0xFFD4AF37) : Colors.grey, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)))))]),
            if (isHolding) ...[const SizedBox(height: 8), Text('Holding: ${holdings[s['symbol']]!['qty']} units @ ₹${holdings[s['symbol']]!['avg']!.toStringAsFixed(0)} | TSL: ₹${holdings[s['symbol']]!['sl']!.toStringAsFixed(0)}', style: const TextStyle(color: Colors.grey, fontSize: 11))],
          ]));
      }),
    ]);
  }

  Widget _buildMarketsTab() { return ListView(padding: const EdgeInsets.all(16), children: [const Text('📊 Candlestick Charts (Last 30 Days)', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 15), ...stocks.map((s) => _candleCard(s))]); }

  Widget _candleCard(Map<String, dynamic> s) {
    List<CandleData> candles = s['candles'] ?? []; Color sigColor = getSignalColor(s['signal']);
    if (candles.isEmpty) return Container(margin: const EdgeInsets.only(bottom: 15), padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: const Text('Loading candles...', style: TextStyle(color: Colors.grey)));
    double minPrice = candles.map((c) => c.low).reduce((a, b) => a < b ? a : b); double maxPrice = candles.map((c) => c.high).reduce((a, b) => a > b ? a : b); double range = maxPrice - minPrice;
    if (range == 0) range = 1;
    return GestureDetector(onTap: () => _openDetail(s), child: Container(margin: const EdgeInsets.only(bottom: 15), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Row(children: [Container(width: 10, height: 10, decoration: BoxDecoration(color: sigColor, shape: BoxShape.circle)), const SizedBox(width: 8), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${_flagOf(s['symbol'].toString())} ${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), Text(_priceLabel(s), style: TextStyle(color: sigColor))])]), Text(s['signal'], style: TextStyle(color: sigColor, fontWeight: FontWeight.bold))]),
        const SizedBox(height: 15), SizedBox(height: 150, child: CustomPaint(size: Size.infinite, painter: _CandlePainter(candles, minPrice - range * 0.05, range * 1.1))), const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_actionBtn('BUY', Colors.green, () => showTradeDialog(s['name'], s['symbol'], s['price'], 'BUY')), const SizedBox(width: 8), _actionBtn('SELL', const Color(0xFFD4AF37), () => showTradeDialog(s['name'], s['symbol'], s['price'], 'SELL'))]),
      ])));
  }

  Widget _buildTradesTab() {
    if (trades.isEmpty) return const Center(child: Text('Koi trade nahi hai abhi', style: TextStyle(color: Colors.grey)));
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: trades.length, itemBuilder: (ctx, i) {
      var t = trades[trades.length - 1 - i]; bool isBuy = t['type'] == 'BUY';
      return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(isBuy ? Icons.arrow_downward : Icons.arrow_upward, color: isBuy ? Colors.green : Colors.red), const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${t['type']} • ${_flagForName(t['stock'])}${t['stock']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), Text('${t['qty']} units × ₹${(t['price'] as double).toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey, fontSize: 12)), Text(t['time'], style: const TextStyle(color: Colors.grey, fontSize: 10)), if (t['note'] != null && (t['note'] as String).isNotEmpty) ...[const SizedBox(height: 5), Text('📝 ${t['note']}', style: const TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic))]])),
            Text('₹${(t['total'] as double).toStringAsFixed(0)}', style: TextStyle(color: isBuy ? Colors.red : Colors.green, fontWeight: FontWeight.bold))]),
          if (t['type'] == 'SELL') Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: (t['profit'] as double) >= 0 ? const Color(0xFF0D3320) : const Color(0xFF331414), borderRadius: BorderRadius.circular(8)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Trade P/L:', style: TextStyle(color: Colors.grey, fontSize: 12)), Text((t['profit'] as double) >= 0 ? '+₹${(t['profit'] as double).toStringAsFixed(0)}' : '₹${(t['profit'] as double).toStringAsFixed(0)}', style: TextStyle(color: (t['profit'] as double) >= 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 14))])),
        ]));
    });
  }

  Widget _buildSettingsTab() {
    return SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Settings', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 20),
      _settingTile(Icons.account_balance_wallet, 'Account Mode', 'DEMO • Cash ₹${virtualBalance.toStringAsFixed(0)}'),
      _settingTile(Icons.access_time, 'Market Status', marketStatus),
      _settingTile(Icons.notifications, 'Notifications', 'Channel ON — Phone pe alert aayega 🔔'),
      GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())), child: _settingTile(Icons.history, 'Notification History', 'Saari alerts app me save hain • tap to open')),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF1C212E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFD4AF37),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'FCM DEVICE TOKEN',
              style: TextStyle(
                color: Color(0xFFD4AF37),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            SelectableText(
              latestFcmToken ?? 'Token not available',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: latestFcmToken == null
                    ? null
                    : () {
                        Clipboard.setData(
                          ClipboardData(text: latestFcmToken!),
                        );
                        showMsg('FCM Token copied!');
                      },
                icon: const Icon(Icons.copy),
                label: const Text('COPY FCM TOKEN'),
              ),
            ),
            Text(
              fcmBackendStatus ?? 'Backend registration pending',
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
      _settingTile(Icons.shield, 'Safety', 'DEMO ONLY • Broker execution is not connected'),
      _settingTile(Icons.cloud_off, 'Cloud Automation', 'Not configured • App must be open and online'),
      _settingTile(Icons.timer, 'Strategy Timeframe', '5-minute candles • Data provider may delay'),
      SwitchListTile(
        value: autoDemoEnabled,
        activeColor: const Color(0xFFD4AF37),
        title: const Text('Automatic Demo Trading', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        subtitle: const Text('Paper orders only • Off by default', style: TextStyle(color: Colors.grey, fontSize: 12)),
        onChanged: (value) { setState(() => autoDemoEnabled = value && !emergencyStop); _saveState(); },
      ),
      SwitchListTile(
        value: emergencyStop,
        activeColor: Colors.red,
        title: const Text('Emergency Stop', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        subtitle: const Text('Immediately blocks new automatic demo entries', style: TextStyle(color: Colors.grey, fontSize: 12)),
        onChanged: (value) { setState(() { emergencyStop = value; if (value) autoDemoEnabled = false; }); _saveState(); },
      ),
      _settingTile(Icons.security, 'Risk per trade', '${riskPerTradePercent.toStringAsFixed(1)}% of current demo equity'),
      Slider(value: riskPerTradePercent, min: 0.25, max: 1.0, divisions: 3, activeColor: const Color(0xFFD4AF37), label: '${riskPerTradePercent.toStringAsFixed(2)}%', onChanged: (v) { setState(() => riskPerTradePercent = v); _saveState(); }),
      _settingTile(Icons.warning_amber, 'Daily loss limit', '${dailyMaxLossPercent.toStringAsFixed(1)}% • ${dailyLossLimitReached ? 'LIMIT REACHED' : 'Within limit'}'),
      Slider(value: dailyMaxLossPercent, min: 1, max: 5, divisions: 4, activeColor: const Color(0xFFD4AF37), label: '${dailyMaxLossPercent.toStringAsFixed(1)}%', onChanged: (v) { setState(() => dailyMaxLossPercent = v); _saveState(); }),
      _settingTile(Icons.stacked_line_chart, 'Maximum open positions', '$maxOpenPositions'),
      Slider(value: maxOpenPositions.toDouble(), min: 1, max: 5, divisions: 4, activeColor: const Color(0xFFD4AF37), label: '$maxOpenPositions', onChanged: (v) { setState(() => maxOpenPositions = v.round()); _saveState(); }),
      _settingTile(Icons.calendar_month, 'Demo test duration', '${demoStartAt == null ? 0 : DateTime.now().difference(demoStartAt!).inDays} / 30 days elapsed'),
      const SizedBox(height: 10),
      SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () async { final ok = await sendNotif('🔔 Share Safer AI Test', 'Test successful! Notifications are working on this phone. ✅', 7777); if (!mounted) return; showMsg(ok ? 'Notification post ho gaya. Notification shade check karo. 🔔' : 'Notification FAILED: ${lastNotificationError ?? 'Unknown error'}. App notification settings check karo.'); }, icon: const Icon(Icons.notifications_active, color: Color(0xFFD4AF37)), label: const Text('🔔 Test Notification', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)), style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFFD4AF37)), padding: const EdgeInsets.all(15)))),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () { showMsg('📱 Phone ki Settings → Apps → Share Safer AI → Notifications → Allow karo 🔔'); }, icon: const Icon(Icons.settings_suggest, color: Colors.orange), label: const Text('🔧 Notification Settings Guide', style: TextStyle(color: Colors.orange)), style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.orange), padding: const EdgeInsets.all(12)))),
      const SizedBox(height: 15),
      const Text('📋 My Watchlist', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
      ...stocks.map((s) => Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(8)),
        child: Row(children: [Expanded(child: Text('${_flagOf(s['symbol'].toString())} ${s['name']}  (${s['symbol']})', style: const TextStyle(color: Colors.white, fontSize: 12))), if (!holdings.containsKey(s['symbol']) && stocks.length > 1) InkWell(onTap: () { setState(() { stocks.remove(s); }); _saveState(); showMsg('${s['name']} hat gaya'); }, child: const Icon(Icons.close, color: Colors.red, size: 18))]))),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: _showAddStockDialog, icon: const Icon(Icons.add), label: const Text('➕ Add Stock to Watchlist'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black, padding: const EdgeInsets.all(12)))),
      const SizedBox(height: 15),
      const Text('Trading Mode', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
      _modeTile('Ultra Safe (1%)', 'Max safety, ₹1+ profit pe SELL', TradingMode.ultraSafe),
      _modeTile('Balanced (2%)', 'Thoda bada profit, safe', TradingMode.balanced),
      _modeTile('Aggressive (3%)', 'Bada profit, thoda risk', TradingMode.aggressive),
      const SizedBox(height: 20),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () { setState(() { virtualBalance = 50000.00; sessionStartBalance = 50000.00; sessionStartTime = DateTime.now(); demoStartAt = DateTime.now(); _dayStartEquity = 50000; autoDemoEnabled = false; emergencyStop = false; trades.clear(); holdings.clear(); _lastProcessedFiveMinuteBar.clear(); portfolioHistory.clear(); portfolioHistory.add(50000.0); _targetNotified.clear(); _slNotified.clear(); }); _saveState(); showMsg('Demo account reset! Wallet ₹50,000 par aa gaya.'); }, icon: const Icon(Icons.refresh), label: const Text('Reset Demo Account'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: Colors.black, padding: const EdgeInsets.all(15)))),
    ]));
  }

  Widget _modeTile(String title, String subtitle, TradingMode mode) { bool isSelected = currentMode == mode; return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: isSelected ? const Color(0xFFD4AF37).withOpacity(0.2) : const Color(0xFF1C212E), borderRadius: BorderRadius.circular(10), border: Border.all(color: isSelected ? const Color(0xFFD4AF37) : Colors.transparent, width: 2)), child: Row(children: [Radio<TradingMode>(value: mode, groupValue: currentMode, activeColor: const Color(0xFFD4AF37), onChanged: (v) { setState(() => currentMode = v!); _saveState(); }), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11))]))])); }
  Widget _settingTile(IconData icon, String title, String subtitle) { return Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Row(children: [Icon(icon, color: const Color(0xFFD4AF37)), const SizedBox(width: 15), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12))]))])); }
  Widget _stockCard(Map<String, dynamic> s) { Color sigColor = getSignalColor(s['signal']); return GestureDetector(onTap: () => _openDetail(s), child: Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Row(children: [Container(width: 12, height: 12, decoration: BoxDecoration(color: sigColor, shape: BoxShape.circle)), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${_flagOf(s['symbol'].toString())} ${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), const SizedBox(height: 4), Text('Live • ${_priceLabel(s)}', style: TextStyle(color: sigColor, fontSize: 12, fontWeight: FontWeight.w600)), Text(s['pattern'] ?? '', style: const TextStyle(color: Colors.grey, fontSize: 10))]))])), Row(children: [_actionBtn('BUY', Colors.green, () => showTradeDialog(s['name'], s['symbol'], s['price'], 'BUY')), const SizedBox(width: 8), _actionBtn('SELL', const Color(0xFFD4AF37), () => showTradeDialog(s['name'], s['symbol'], s['price'], 'SELL'))])]))); }
  Widget _actionBtn(String text, Color color, VoidCallback onTap) { return GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8), decoration: BoxDecoration(color: text == 'BUY' ? color : Colors.transparent, borderRadius: BorderRadius.circular(20), border: Border.all(color: color)), child: Text(text, style: TextStyle(color: text == 'BUY' ? Colors.black : color, fontWeight: FontWeight.bold, fontSize: 12)))); }
}
