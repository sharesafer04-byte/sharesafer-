// lib/screens/notifications_screen.dart
import 'package:flutter/material.dart';
import '../services/notification_store.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    NotificationStore.instance.load();
    // Opening the screen marks everything as read (badge on the bell goes away).
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted) NotificationStore.instance.markAllRead();
    });
  }

  String _fmt(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'abhi';
    if (d.inMinutes < 60) return '${d.inMinutes} min pehle';
    if (d.inHours < 24) return '${d.inHours} ghante pehle';
    return t.toString().substring(0, 16);
  }

  IconData _icon(String source) {
    switch (source) {
      case 'push':
      case 'cloud':
        return Icons.cloud_done;
      default:
        return Icons.notifications;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        iconTheme: const IconThemeData(color: Color(0xFFD4AF37)),
        title: const Text('Notification History', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Clear all',
            icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: const Color(0xFF1C212E),
                  title: const Text('Sab clear karein?', style: TextStyle(color: Colors.white)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL', style: TextStyle(color: Colors.grey))),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('CLEAR', style: TextStyle(color: Colors.redAccent))),
                  ],
                ),
              );
              if (ok == true) await NotificationStore.instance.clear();
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<List<AppNotification>>(
        valueListenable: NotificationStore.instance.items,
        builder: (ctx, list, _) {
          if (list.isEmpty) {
            return const Center(child: Text('Abhi koi alert nahi hai', style: TextStyle(color: Colors.grey)));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (ctx, i) {
              final n = list[i];
              return Dismissible(
                key: ValueKey(n.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(color: Colors.red.withOpacity(0.3), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                onDismissed: (_) => NotificationStore.instance.remove(n.id),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C212E),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: n.read ? Colors.transparent : const Color(0xFFD4AF37)),
                  ),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(_icon(n.source), color: const Color(0xFFD4AF37), size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                        if (n.body.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(n.body, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
                        ],
                        const SizedBox(height: 6),
                        Text(_fmt(n.time), style: const TextStyle(color: Colors.grey, fontSize: 10)),
                      ]),
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
