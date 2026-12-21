// lib/app_mode.dart
// Global Stocks / Forex switch. true = Forex mode (whole app changes).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _modeKey = 'share_safer_forex_mode';

final ValueNotifier<bool> forexMode = ValueNotifier<bool>(false);

Future<void> loadAppMode() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    forexMode.value = prefs.getBool(_modeKey) ?? false;
  } catch (e) {
    debugPrint('App mode load failed: $e');
  }
}

Future<void> setAppMode(bool forex) async {
  forexMode.value = forex;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_modeKey, forex);
  } catch (e) {
    debugPrint('App mode save failed: $e');
  }
}

/// Small pill shown in the AppBar of BOTH modes: [📈 | 💱]
class ModeToggle extends StatelessWidget {
  const ModeToggle({super.key});

  static const Color gold = Color(0xFFD4AF37);

  Widget _seg(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? gold : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.grey,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: forexMode,
      builder: (context, isForex, _) {
        return Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFF1C212E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: gold.withOpacity(0.6)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _seg('📈', !isForex, () => setAppMode(false)),
              _seg('💱', isForex, () => setAppMode(true)),
            ],
          ),
        );
      },
    );
  }
}
