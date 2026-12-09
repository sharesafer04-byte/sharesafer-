import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() => runApp(const ShareSaferApp());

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
        useMaterial3: true,
      ),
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
  List<Map<String, dynamic>> trades = [];
  DateTime? lastResetTime;

  final List<Map<String, String>> stocks = [
    {'name': 'NIFTY 50', 'symbol': '^NSEI', 'price': '0'},
    {'name': 'BANK NIFTY', 'symbol': '^NSEBANK', 'price': '0'},
    {'name': 'RELIANCE', 'symbol': 'RELIANCE.NS', 'price': '0'},
    {'name': 'TCS', 'symbol': 'TCS.NS', 'price': '0'},
    {'name': 'INFOSYS', 'symbol': 'INFY.NS', 'price': '0'},
    {'name': 'HDFC BANK', 'symbol': 'HDFCBANK.NS', 'price': '0'},
    {'name': 'S&P 500', 'symbol': '^GSPC', 'price': '0'},
    {'name': 'NASDAQ 100', 'symbol': '^NDX', 'price': '0'},
  ];

  Timer? _timer;
  Timer? _autoResetTimer;

  @override
  void initState() {
    super.initState();
    fetchMarketData();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => fetchMarketData());
    
    // Auto-reset har 24 ghante baad
    _autoResetTimer = Timer.periodic(const Duration(hours: 24), (_) {
      _autoResetWallet();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _autoResetTimer?.cancel();
    super.dispose();
  }

  void _autoResetWallet() {
    setState(() {
      virtualBalance = 50000.00;
      trades.clear();
      lastResetTime = DateTime.now();
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Auto-reset: Wallet ₹50,000 par reset ho gaya!')),
      );
    }
  }

  Future<void> fetchMarketData() async {
    for (var stock in stocks) {
      try {
        final url = Uri.parse(
            'https://query1.finance.yahoo.com/v8/finance/chart/${stock['symbol']}?interval=1d&range=1d');
        final response = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'});
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          double price = data['chart']['result'][0]['meta']['regularMarketPrice'].toDouble();
          setState(() => stock['price'] = price.toStringAsFixed(2));
        }
      } catch (e) {
        setState(() => stock['price'] = 'Offline');
      }
    }
  }

  void executeTrade(String stockName, double price, String type) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C212E),
        title: Text('$type $stockName', style: const TextStyle(color: Colors.white)),
        content: TextField(
          style: const TextStyle(color: Colors.white),
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: 'Quantity (1 unit = ₹$price)',
            hintStyle: const TextStyle(color: Colors.grey),
            enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))),
          ),
          onSubmitted: (qty) {
            double quantity = double.tryParse(qty) ?? 1.0;
            double total = price * quantity;
            if (type == 'BUY' && total > virtualBalance) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Wallet balance kam hai!')),
              );
              Navigator.pop(ctx);
              return;
            }
            setState(() {
              if (type == 'BUY') {
                virtualBalance -= total;
              } else {
                virtualBalance += total;
              }
              trades.add({
                'type': type,
                'stock': stockName,
                'price': price,
                'qty': quantity,
                'total': total,
                'time': DateTime.now().toString(),
              });
            });
            Navigator.pop(ctx);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('$type executed! ₹${total.toStringAsFixed(2)}')),
            );
          },
        ),
      ),
    );
  }

  double calculatePL() {
    double pl = 0;
    for (var t in trades) {
      if (t['type'] == 'BUY') pl -= t['total'];
      if (t['type'] == 'SELL') pl += t['total'];
    }
    return pl;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        title: const Row(children: [
          Icon(Icons.trending_up, color: Color(0xFFD4AF37)),
          SizedBox(width: 10),
          Text('SHARE SAFER AI', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ]),
        elevation: 0,
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _buildHomeTab(),
          _buildMarketsTab(),
          _buildTradesTab(),
          _buildAITab(),
          _buildSettingsTab(),
        ],
      ),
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
          BottomNavigationBarItem(icon: Icon(Icons.psychology), label: 'AI'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    double pl = calculatePL();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1C212E),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFFD4AF37)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('DEMO WALLET', style: TextStyle(color: Color(0xFFD4AF37), letterSpacing: 1)),
            const SizedBox(height: 10),
            Text('₹${virtualBalance.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
            const SizedBox(height: 5),
            const Text('Virtual money only • No real orders', style: TextStyle(color: Colors.grey, fontSize: 12)),
            if (lastResetTime != null) ...[
              const SizedBox(height: 5),
              Text('Last reset: ${lastResetTime!.toString().substring(0, 16)}',
                  style: const TextStyle(color: Colors.grey, fontSize: 10)),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: _statCard('Trades', trades.length.toString(), Icons.swap_horiz)),
          const SizedBox(width: 15),
          Expanded(child: _statCard('Demo P/L', '₹${pl.toStringAsFixed(0)}', Icons.account_balance_wallet,
              isNegative: pl < 0)),
        ]),
        const SizedBox(height: 25),
        const Text('Top Movers (Live)',
            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...stocks.take(4).map((s) => _stockCard(s['name']!, s['price']!)),
      ]),
    );
  }

  Widget _buildMarketsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('All Markets (Live)',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...stocks.map((s) => _stockCard(s['name']!, s['price']!)),
      ],
    );
  }

  Widget _buildTradesTab() {
    return trades.isEmpty
        ? const Center(
            child: Text('Koi trade nahi hai abhi', style: TextStyle(color: Colors.grey)))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: trades.length,
            itemBuilder: (ctx, i) {
              var t = trades[i];
              bool isBuy = t['type'] == 'BUY';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                    color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Icon(isBuy ? Icons.arrow_downward : Icons.arrow_upward,
                      color: isBuy ? Colors.green : Colors.red),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${t['type']} • ${t['stock']}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      Text('${t['qty']} units × ₹${t['price']}',
                          style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      Text(t['time'], style: const TextStyle(color: Colors.grey, fontSize: 10)),
                    ]),
                  ),
                  Text('₹${t['total'].toStringAsFixed(0)}',
                      style: TextStyle(
                          color: isBuy ? Colors.red : Colors.green, fontWeight: FontWeight.bold)),
                ]),
              );
            },
          );
  }

  Widget _buildAITab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('AI Strategy Lab',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...stocks.take(6).map((s) {
          double price = double.tryParse(s['price']!) ?? 0;
          String signal = price == 0 ? 'Loading...' : (price > 20000 ? 'BULLISH 📈' : 'NEUTRAL ➡️');
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
                color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(s['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              Text('AI: $signal',
                  style: TextStyle(
                      color: signal.contains('BULL') ? Colors.green : Colors.orange,
                      fontWeight: FontWeight.bold)),
            ]),
          );
        }),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
              color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Risk Controls',
                style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)),
            SizedBox(height: 10),
            Text('• Demo wallet alag hai real paisa se', style: TextStyle(color: Colors.grey, fontSize: 12)),
            Text('• Broker connection nahi hai', style: TextStyle(color: Colors.grey, fontSize: 12)),
            Text('• Sample signals investment advice nahi', style: TextStyle(color: Colors.grey, fontSize: 12)),
            Text('• Auto-reset har 24 ghante baad', style: TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }

  Widget _buildSettingsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Settings',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        _settingTile(Icons.account_balance_wallet, 'Account Mode', 'DEMO • ₹${virtualBalance.toStringAsFixed(0)} balance'),
        _settingTile(Icons.language, 'Market Data', 'Connected • Live prices (Yahoo)'),
        _settingTile(Icons.shield, 'Safety', 'No real-money trading'),
        _settingTile(Icons.refresh, 'Auto-Reset', 'Har 24 ghante baad wallet reset'),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () {
              setState(() {
                virtualBalance = 50000.00;
                trades.clear();
                lastResetTime = DateTime.now();
              });
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Demo account reset ho gaya!')));
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Reset Demo Account'),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.all(15)),
          ),
        ),
        const SizedBox(height: 20),
        const Center(
            child: Text('Share Safer AI • Version 1.0.0',
                style: TextStyle(color: Colors.grey, fontSize: 12))),
      ]),
    );
  }

  Widget _settingTile(IconData icon, String title, String subtitle) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(icon, color: const Color(0xFFD4AF37)),
        const SizedBox(width: 15),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }

  Widget _statCard(String title, String value, IconData icon, {bool isNegative = false}) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: const Color(0xFFD4AF37)),
        const SizedBox(height: 10),
        Text(value,
            style: TextStyle(
                color: isNegative ? Colors.redAccent : Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 5),
        Text(title, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ]),
    );
  }

  Widget _stockCard(String name, String price) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Live • ₹$price', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
        ),
        Row(children: [
          _actionBtn('BUY', Colors.green, () => executeTrade(name, double.tryParse(price) ?? 0, 'BUY')),
          const SizedBox(width: 8),
          _actionBtn('SELL', const Color(0xFFD4AF37), () => executeTrade(name, double.tryParse(price) ?? 0, 'SELL')),
        ]),
      ]),
    );
  }

  Widget _actionBtn(String text, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
            color: text == 'BUY' ? color : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color)),
        child: Text(text,
            style: TextStyle(
                color: text == 'BUY' ? Colors.black : color,
                fontWeight: FontWeight.bold,
                fontSize: 12)),
      ),
    );
  }
}
