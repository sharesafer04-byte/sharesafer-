import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const ShareSaferApp());
}

class ShareSaferApp extends StatelessWidget {
  const ShareSaferApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Share Safer AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0B0E14),
        primaryColor: const Color(0xFFD4AF37),
        fontFamily: 'Roboto',
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}

// Splash Screen with Logo
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // 3 second baad Home Screen par jayega
    Future.delayed(const Duration(seconds: 3), () {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const HomeScreen()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Logo yahan dikhega
            Image.asset(
              'assets/logo.png',
              width: 200,
              height: 200,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 30),
            const Text(
              'Share Safer AI',
              style: TextStyle(
                color: Color(0xFFD4AF37),
                fontSize: 32,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Smart Trading Assistant',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 16,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 50),
            const CircularProgressIndicator(
              color: Color(0xFFD4AF37),
            ),
          ],
        ),
      ),
    );
  }
}

// Home Screen
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  
  // Virtual Wallet Data
  double virtualBalance = 50000.00;
  int totalTrades = 1;
  double demoPL = -24500.00;

  // Real Market Stocks
  final List<Map<String, String>> stocks = [
    {'name': 'NIFTY 50', 'symbol': '^NSEI', 'price': 'Loading...'},
    {'name': 'BANK NIFTY', 'symbol': '^NSEBANK', 'price': 'Loading...'},
    {'name': 'RELIANCE', 'symbol': 'RELIANCE.NS', 'price': 'Loading...'},
    {'name': 'TCS', 'symbol': 'TCS.NS', 'price': 'Loading...'},
    {'name': 'S&P 500', 'symbol': '^GSPC', 'price': 'Loading...'},
    {'name': 'NASDAQ 100', 'symbol': '^NDX', 'price': 'Loading...'},
  ];

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    fetchMarketData();
    _timer = Timer.periodic(const Duration(seconds: 10), (timer) {
      fetchMarketData();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> fetchMarketData() async {
    for (var stock in stocks) {
      try {
        final url = Uri.parse(
          'https://query1.finance.yahoo.com/v8/finance/chart/${stock['symbol']}?interval=1d&range=1d'
        );
        
        final response = await http.get(url, headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
        });

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          double price = data['chart']['result'][0]['meta']['regularMarketPrice'].toDouble();
          
          setState(() {
            stock['price'] = price.toStringAsFixed(2);
          });
        } else {
          setState(() { stock['price'] = 'Error'; });
        }
      } catch (e) {
        setState(() { stock['price'] = 'Offline'; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        title: Row(
          children: [
            // Chhota logo AppBar me
            Image.asset('assets/logo.png', width: 35, height: 35),
            const SizedBox(width: 10),
            const Text(
              'SHARE SAFER AI',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        elevation: 0,
      ),
      body: _selectedIndex == 0 ? _buildHomeBody() : _buildPlaceholder(),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF151A25),
        selectedItemColor: const Color(0xFFD4AF37),
        unselectedItemColor: Colors.grey,
        currentIndex: _selectedIndex,
        onTap: (index) {
          setState(() { _selectedIndex = index; });
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.show_chart), label: 'Markets'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Trades'),
          BottomNavigationBarItem(icon: Icon(Icons.psychology), label: 'AI'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomeBody() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Virtual Wallet Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1C212E),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: const Color(0xFFD4AF37), width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('DEMO WALLET', style: TextStyle(color: Color(0xFFD4AF37), fontSize: 14, letterSpacing: 1)),
                const SizedBox(height: 10),
                Text('₹${virtualBalance.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                const Text('Virtual money only • No real orders', style: TextStyle(color: Colors.grey, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Stats Row
          Row(
            children: [
              Expanded(
                child: _buildStatCard('Trades', totalTrades.toString(), Icons.swap_horiz),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildStatCard('Demo P/L', '₹${demoPL.toStringAsFixed(0)}', Icons.account_balance_wallet, isNegative: true),
              ),
            ],
          ),
          const SizedBox(height: 25),

          // Global Market Watch
          const Text('Global Market Watch (Live)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 15),
          
          ...stocks.map((stock) => _buildStockCard(stock['name']!, stock['price']!)).toList(),
        ],
      ),
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, {bool isNegative = false}) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF1C212E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFFD4AF37)),
          const SizedBox(height: 10),
          Text(value, style: TextStyle(color: isNegative ? Colors.redAccent : Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          Text(title, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildStockCard(String name, String price) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF1C212E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(color: Color(0xFF2A3040), shape: BoxShape.circle),
                child: const Icon(Icons.trending_up, color: Color(0xFFD4AF37), size: 20),
              ),
              const SizedBox(width: 15),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('Live • ₹$price', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
            ],
          ),
          Row(
            children: [
              _buildActionBtn('BUY', Colors.green),
              const SizedBox(width: 10),
              _buildActionBtn('SELL', Colors.transparent, isOutline: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionBtn(String text, Color color, {bool isOutline = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: isOutline ? Colors.transparent : color,
        borderRadius: BorderRadius.circular(20),
        border: isOutline ? Border.all(color: const Color(0xFFD4AF37)) : null,
      ),
      child: Text(text, style: TextStyle(color: isOutline ? const Color(0xFFD4AF37) : Colors.black, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }

  Widget _buildPlaceholder() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset('assets/logo.png', width: 150, height: 150, opacity: const AlwaysStoppedAnimation(0.3)),
          const SizedBox(height: 20),
          const Text('Ye tab jald hi update hoga!', style: TextStyle(color: Colors.grey, fontSize: 16)),
        ],
      ),
    );
  }
}
