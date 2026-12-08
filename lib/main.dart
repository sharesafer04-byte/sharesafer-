import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ShareSaferApp());
}

const gold = Color(0xFFD6AD55);
const bg = Color(0xFF090B10);
const panel = Color(0xFF151923);

class ShareSaferApp extends StatelessWidget {
  const ShareSaferApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Share Safer AI',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark),
        appBarTheme: const AppBarTheme(backgroundColor: bg, foregroundColor: Colors.white),
        useMaterial3: true,
      ),
      home: const MainShell(),
    );
  }
}

class Trade {
  final String symbol;
  final String side;
  final double quantity;
  final double price;
  final DateTime time;
  Trade(this.symbol, this.side, this.quantity, this.price, this.time);
  Map<String, dynamic> toJson() => {
    'symbol': symbol, 'side': side, 'quantity': quantity,
    'price': price, 'time': time.toIso8601String()
  };
  factory Trade.fromJson(Map<String, dynamic> j) => Trade(
    j['symbol'], j['side'], (j['quantity'] as num).toDouble(),
    (j['price'] as num).toDouble(), DateTime.parse(j['time']));
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int tab = 0;
  double wallet = 50000;
  final Map<String, double> prices = {
    'NIFTY 50 (Demo)': 24500,
    'S&P 500 (Demo)': 6100,
    'NASDAQ 100 (Demo)': 21800,
    'DAX (Demo)': 23200,
    'NIKKEI 225 (Demo)': 39000,
    'FTSE 100 (Demo)': 8700,
    'HANG SENG (Demo)': 23500,
  };
  final List<Trade> trades = [];
  bool autoDemo = false;
  bool loaded = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      wallet = p.getDouble('wallet') ?? 50000;
      autoDemo = p.getBool('autoDemo') ?? false;
      final raw = p.getString('trades');
      if (raw != null) {
        trades
          ..clear()
          ..addAll((jsonDecode(raw) as List).map((e) => Trade.fromJson(e)));
      }
      loaded = true;
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('wallet', wallet);
    await p.setBool('autoDemo', autoDemo);
    await p.setString('trades', jsonEncode(trades.map((e) => e.toJson()).toList()));
  }

  double get invested => trades.where((t) => t.side == 'BUY')
      .fold(0.0, (s, t) => s + t.quantity * t.price);
  double get demoPnl => trades.where((t) => t.side == 'SELL')
      .fold(0.0, (s, t) => s + t.quantity * t.price) -
      trades.where((t) => t.side == 'BUY')
      .fold(0.0, (s, t) => s + t.quantity * t.price);

  Future<void> _trade(String symbol, String side, double qty) async {
    final price = prices[symbol]!;
    final amount = price * qty;
    if (side == 'BUY' && amount > wallet) {
      _message('Demo wallet mein itna balance nahi hai.');
      return;
    }
    final held = trades.where((t) => t.symbol == symbol).fold<double>(
      0, (sum, t) => sum + (t.side == 'BUY' ? t.quantity : -t.quantity));
    if (side == 'SELL' && qty > held) {
      _message('Aapke paas is stock ke itne Demo units nahi hain.');
      return;
    }
    if (side == 'BUY') {
      wallet -= amount;
    } else {
      wallet += amount;
    }
    trades.insert(0, Trade(symbol, side, qty, price, DateTime.now()));
    await _save();
    setState(() {});
    _message('$side Demo order complete: $symbol');
  }

  void _message(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _tradeDialog(String symbol, String side) async {
    final controller = TextEditingController(text: '1');
    await showDialog(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: panel,
      title: Text('$side $symbol'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Demo price: ${prices[symbol]!.toStringAsFixed(2)}'),
        const SizedBox(height: 12),
        TextField(controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        const Text('Yeh sirf virtual Demo order hai.', style: TextStyle(color: gold)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final q = double.tryParse(controller.text.trim());
          if (q == null || q <= 0) return;
          Navigator.pop(ctx);
          _trade(symbol, side, q);
        }, child: Text('Confirm $side')),
      ],
    ));
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Reset Demo Account?'),
      content: const Text('Wallet ₹50,000 par reset hoga aur trade history delete hogi.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
      ],
    ));
    if (ok == true) {
      wallet = 50000; trades.clear(); autoDemo = false;
      await _save(); setState(() {}); _message('Demo account reset ho gaya.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final pages = [
      _home(), _markets(), _history(), _ai(), _settings(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Row(children: const [
          Icon(Icons.trending_up, color: gold), SizedBox(width: 8),
          Text('SHARE SAFER AI', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1)),
        ]),
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        backgroundColor: panel,
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Markets'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Trades'),
          NavigationDestination(icon: Icon(Icons.psychology_alt), label: 'AI'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _home() => ListView(padding: const EdgeInsets.all(16), children: [
    Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF292316), Color(0xFF151923)]),
        borderRadius: BorderRadius.circular(20), border: Border.all(color: gold.withOpacity(.6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('DEMO WALLET', style: TextStyle(color: gold, letterSpacing: 1.5)),
        const SizedBox(height: 8),
        Text('₹${wallet.toStringAsFixed(2)}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Virtual money only • No real orders', style: TextStyle(color: Colors.white70)),
      ]),
    ),
    const SizedBox(height: 18),
    Row(children: [
      Expanded(child: _stat('Trades', '${trades.length}', Icons.swap_horiz)),
      const SizedBox(width: 10),
      Expanded(child: _stat('Demo P/L', '₹${demoPnl.toStringAsFixed(0)}', Icons.account_balance_wallet)),
    ]),
    const SizedBox(height: 20),
    const Text('Global Market Watch', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 10),
    ...prices.entries.take(4).map((e) => _marketTile(e.key, e.value)),
    const SizedBox(height: 14),
    const Text('Important: Prices shown in this first build are sample Demo values, not live exchange prices.',
      style: TextStyle(color: Colors.orangeAccent)),
  ]);

  Widget _stat(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: gold), const SizedBox(height: 8),
      Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      Text(label, style: const TextStyle(color: Colors.white60)),
    ]),
  );

  Widget _markets() => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Global Markets', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    const Text('Sample prices for testing only. Live market data is not connected.', style: TextStyle(color: Colors.orangeAccent)),
    const SizedBox(height: 12),
    ...prices.entries.map((e) => _marketTile(e.key, e.value)),
  ]);

  Widget _marketTile(String symbol, double price) => Card(
    color: panel, child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
      const CircleAvatar(backgroundColor: Color(0xFF302817), child: Icon(Icons.show_chart, color: gold)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('Demo quote • ${price.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white60)),
      ])),
      Column(children: [
        SizedBox(height: 34, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF176B4A), padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: () => _tradeDialog(symbol, 'BUY'), child: const Text('BUY'))),
        const SizedBox(height: 4),
        SizedBox(height: 30, child: OutlinedButton(
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
          onPressed: () => _tradeDialog(symbol, 'SELL'), child: const Text('SELL'))),
      ]),
    ])),
  );

  Widget _history() => trades.isEmpty
      ? const Center(child: Text('Abhi koi Demo Trade nahi hai. Markets se BUY/SELL karein.'))
      : ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Trade History', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          ...trades.map((t) => Card(color: panel, child: ListTile(
            leading: Icon(t.side == 'BUY' ? Icons.arrow_downward : Icons.arrow_upward,
              color: t.side == 'BUY' ? Colors.greenAccent : Colors.orangeAccent),
            title: Text('${t.side} • ${t.symbol}'),
            subtitle: Text('${t.quantity} units × ${t.price.toStringAsFixed(2)}\n${t.time.toLocal()}'),
            isThreeLine: true,
            trailing: Text('₹${(t.quantity * t.price).toStringAsFixed(0)}'),
          ))),
        ]);

  Widget _ai() => ListView(padding: const EdgeInsets.all(16), children: [
    const Icon(Icons.psychology_alt, color: gold, size: 54),
    const SizedBox(height: 12),
    const Text('AI Strategy Lab', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    Card(color: panel, child: SwitchListTile(
      value: autoDemo,
      activeColor: gold,
      title: const Text('Auto Demo Mode'),
      subtitle: const Text('Future strategy automation placeholder. No trades are automatically placed in this build.'),
      onChanged: (v) async { setState(() => autoDemo = v); await _save(); },
    )),
    const SizedBox(height: 12),
    const Card(color: panel, child: Padding(padding: EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Risk Controls', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: gold)),
        SizedBox(height: 8),
        Text('• Demo wallet is separate from real money.'),
        Text('• No broker connection or live order endpoint.'),
        Text('• Sample quotes are not suitable for investment decisions.'),
        Text('• Risk controls cannot guarantee profit or remove market risk.'),
      ],
    ))),
  ]);

  Widget _settings() => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Settings', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
    const ListTile(leading: Icon(Icons.account_balance_wallet, color: gold),
      title: Text('Account Mode'), subtitle: Text('DEMO • ₹50,000 virtual starting balance')),
    const ListTile(leading: Icon(Icons.public, color: gold),
      title: Text('Market Data'), subtitle: Text('Not connected • Sample prices only')),
    const ListTile(leading: Icon(Icons.shield_outlined, color: gold),
      title: Text('Safety'), subtitle: Text('No real-money trading in this version')),
    const SizedBox(height: 14),
    FilledButton.icon(onPressed: _reset, icon: const Icon(Icons.restart_alt), label: const Text('Reset Demo Account')),
    const SizedBox(height: 12),
    const Center(child: Text('Share Safer AI • Version 1.0.0', style: TextStyle(color: Colors.white54))),
  ]);
}
