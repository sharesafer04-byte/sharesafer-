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

  // Stocks list with AI data
  final List<Map<String, dynamic>> stocks = [
    {'name': 'NIFTY 50', 'symbol': '^NSEI', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
    {'name': 'BANK NIFTY', 'symbol': '^NSEBANK', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
    {'name': 'RELIANCE', 'symbol': 'RELIANCE.NS', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
    {'name': 'TCS', 'symbol': 'TCS.NS', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
    {'name': 'INFOSYS', 'symbol': 'INFY.NS', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
    {'name': 'HDFC BANK', 'symbol': 'HDFCBANK.NS', 'price': 0.0, 'rsi': 0.0, 'volume': 0, 'signal': 'Loading...'},
  ];

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    fetchMarketData();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => fetchMarketData()); // 30 sec me update
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Asli Data Lane aur RSI Calculate Karne Ka Function
  Future<void> fetchMarketData() async {
    for (var stock in stocks) {
      try {
        // 3 mahine ka data mangenge (range=3mo) taaki RSI calculate ho sake
        final url = Uri.parse(
            'https://query1.finance.yahoo.com/v8/finance/chart/${stock['symbol']}?interval=1d&range=3mo');
        final response = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'});
        
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final result = data['chart']['result'][0];
          
          // Current Price
          double price = result['meta']['regularMarketPrice'].toDouble();
          
          // Historical Closing Prices (RSI ke liye)
          List<dynamic> closes = result['indicators']['quote'][0]['close'];
          List<double> validCloses = closes.whereType<double>().toList();
          
          // Volume
          List<dynamic> volumes = result['indicators']['quote'][0]['volume'];
          int currentVolume = volumes.lastWhere((v) => v != null, orElse: () => 0) ?? 0;

          // RSI Calculate karo
          double rsi = calculateRSI(validCloses, 14);

          // Smart AI Signal Logic
          String signal = 'HOLD 🟡';
          if (rsi < 30) {
            signal = 'STRONG BUY 🟢'; // Oversold
          } else if (rsi > 70) {
            signal = 'STRONG SELL 🔴'; // Overbought
          }

          setState(() {
            stock['price'] = price;
            stock['rsi'] = rsi;
            stock['volume'] = currentVolume;
            stock['signal'] = signal;
          });
        }
      } catch (e) {
        setState(() => stock['signal'] = 'Error ❌');
      }
    }
  }

  // 14-Day RSI Calculate Karne Ka Asli Formula
  double calculateRSI(List<double> prices, int period) {
    if (prices.length < period + 1) return 50.0; // Data kam ho toh 50 dikhao
    
    double gainSum = 0;
    double lossSum = 0;

    for (int i = prices.length - period; i < prices.length; i++) {
      double change = prices[i] - prices[i - 1];
      if (change > 0) {
        gainSum += change;
      } else {
        lossSum += change.abs();
      }
    }

    double avgGain = gainSum / period;
    double avgLoss = lossSum / period;

    if (avgLoss == 0) return 100.0;
    
    double rs = avgGain / avgLoss;
    return 100 - (100 / (1 + rs));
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
            hintText: 'Quantity (1 unit = ₹${price.toStringAsFixed(0)})',
            hintStyle: const TextStyle(color: Colors.grey),
            enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))),
          ),
          onSubmitted: (qty) {
            double quantity = double.tryParse(qty) ?? 1.0;
            double total = price * quantity;
            if (type == 'BUY' && total > virtualBalance) {
              ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Wallet balance kam hai!')));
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
                'type': type, 'stock': stockName, 'price': price,
                'qty': quantity, 'total': total, 'time': DateTime.now().toString().substring(0, 16),
              });
            });
            Navigator.pop(ctx);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        title: const Row(children: [
          Icon(Icons.smart_toy, color: Color(0xFFD4AF37)),
          SizedBox(width: 10),
          Text('SHARE SAFER AI', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ]),
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [_buildHomeTab(), _buildAITab(), _buildTradesTab(), _buildSettingsTab()],
      ),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF151A25),
        selectedItemColor: const Color(0xFFD4AF37),
        unselectedItemColor: Colors.grey,
        currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.psychology), label: 'AI Lab'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Trades'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFD4AF37))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('DEMO WALLET', style: TextStyle(color: Color(0xFFD4AF37))),
            const SizedBox(height: 10),
            Text('₹${virtualBalance.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
          ]),
        ),
        const SizedBox(height: 20),
        const Text('Live Market (Yahoo Finance)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        ...stocks.map((s) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text('₹${(s['price'] as double).toStringAsFixed(2)}', style: const TextStyle(color: Colors.grey)),
            ]),
            Row(children: [
              _btn('BUY', Colors.green, () => executeTrade(s['name'], s['price'], 'BUY')),
              const SizedBox(width: 8),
              _btn('SELL', const Color(0xFFD4AF37), () => executeTrade(s['name'], s['price'], 'SELL')),
            ]),
          ]),
        )),
      ]),
    );
  }

  // NAYA AI LAB TAB WITH REAL RSI
  Widget _buildAITab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('🤖 AI Strategy Lab (Real RSI)', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        const Text('RSI < 30 = Sasta (BUY) | RSI > 70 = Mehenga (SELL)', style: TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 20),
        ...stocks.map((s) {
          double rsi = s['rsi'];
          String signal = s['signal'];
          Color signalColor = Colors.orange;
          if (signal.contains('BUY')) signalColor = Colors.green;
          if (signal.contains('SELL')) signalColor = Colors.red;

          return Container(
            margin: const EdgeInsets.only(bottom: 15),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(s['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                Text(signal, style: TextStyle(color: signalColor, fontWeight: FontWeight.bold, fontSize: 16)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _indicatorBox('RSI (14)', rsi.toStringAsFixed(1))),
                const SizedBox(width: 10),
                Expanded(child: _indicatorBox('Volume', (s['volume'] / 100000).toStringAsFixed(1) + 'L')),
              ]),
            ]),
          );
        }),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: const Color(0xFF1C212E), borderRadius: BorderRadius.circular(12)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('⚠️ Risk Controls', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)),
            SizedBox(height: 10),
            Text('• Ye 100% Demo/Virtual trading hai.', style: TextStyle(color: Colors.grey)),
            Text('• RSI signals sirf educational purpose ke liye hain.', style: TextStyle(color: Colors.grey)),
          ]),
        ),
      ],
    );
  }

  Widget _indicatorBox(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFF0B0E14), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        Text(title, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 5),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
      ]),
    );
  }

  Widget _buildTradesTab() {
    return trades.isEmpty ? const Center(child: Text('Koi trade nahi hai', style: TextStyle(color: Colors.grey)))
        : ListView.builder(padding: const EdgeInsets.all(16), itemCount: trades.length, itemBuilder: (ctx, i) {
            var t = trades[i];
            return ListTile(
              tileColor: const Color(0xFF1C212E),
              title: Text('${t['type']} ${t['stock']}', style: const TextStyle(color: Colors.white)),
              subtitle: Text('${t['qty']} units @ ₹${t['price']} • ${t['time']}', style: const TextStyle(color: Colors.grey)),
              trailing: Text('₹${t['total'].toStringAsFixed(0)}', style: TextStyle(color: t['type'] == 'BUY' ? Colors.red : Colors.green, fontWeight: FontWeight.bold)),
            );
          });
  }

  Widget _buildSettingsTab() {
    return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Text('Settings', style: TextStyle(color: Colors.white, fontSize: 24)),
      const SizedBox(height: 20),
      ElevatedButton(
        onPressed: () => setState(() { virtualBalance = 50000.00; trades.clear(); }),
        child: const Text('Reset Demo Wallet to ₹50,000'),
      )
    ]));
  }

  Widget _btn(String text, Color color, VoidCallback onTap) {
    return GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8), decoration: BoxDecoration(color: text == 'BUY' ? color : Colors.transparent, borderRadius: BorderRadius.circular(20), border: Border.all(color: color)), child: Text(text, style: TextStyle(color: text == 'BUY' ? Colors.black : color, fontWeight: FontWeight.bold))));
  }
}
