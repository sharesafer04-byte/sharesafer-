// lib/services/notification_store.dart
import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppNotification {
  final String id;
  final String title;
  final String body;
  final String source;
  final DateTime time;
  bool read;

  AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.source,
    required this.time,
    this.read = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'source': source,
        'time': time.toIso8601String(),
        'read': read,
      };

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
        title: j['title']?.toString() ?? '',
        body: j['body']?.toString() ?? '',
        source: j['source']?.toString() ?? 'app',
        time: DateTime.tryParse(j['time']?.toString() ?? '') ?? DateTime.now(),
        read: j['read'] == true,
      );
}

class NotificationStore {
  NotificationStore._();
  static final NotificationStore instance = NotificationStore._();

  static const String _key = 'share_safer_notifications_v1';
  static const int _max = 200;

  final ValueNotifier<List<AppNotification>> items = ValueNotifier<List<AppNotification>>(<AppNotification>[]);
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _cloudSub;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload(); // background isolate may have written new alerts
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) {
        items.value = <AppNotification>[];
        return;
      }
      final list = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => b.time.compareTo(a.time));
      items.value = list;
    } catch (e) {
      debugPrint('NotificationStore load failed: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(items.value.map((e) => e.toJson()).toList()));
    } catch (e) {
      debugPrint('NotificationStore save failed: $e');
    }
  }

  bool _isDuplicate(List<AppNotification> list, String id, String title, String body, DateTime time) {
    for (final n in list) {
      if (n.id == id) return true;
      if (n.title == title && n.body == body && n.time.difference(time).abs().inMinutes < 2) return true;
    }
    return false;
  }

  Future<void> _insert(String id, String title, String body, String source, DateTime time, {bool read = false}) async {
    final list = List<AppNotification>.from(items.value);
    if (_isDuplicate(list, id, title, body, time)) return;
    list.add(AppNotification(id: id, title: title, body: body, source: source, time: time, read: read));
    list.sort((a, b) => b.time.compareTo(a.time));
    items.value = list.length > _max ? list.sublist(0, _max) : list;
    await _persist();
  }

  Future<void> add(String title, String body, {String source = 'app'}) async {
    final now = DateTime.now();
    await _insert('local_${now.microsecondsSinceEpoch}', title, body, source, now);
  }

  Future<void> addFromRemote(RemoteMessage message) async {
    await load(); // fresh isolate / stale cache safe
    final title = message.notification?.title ?? message.data['title']?.toString() ?? 'Share Safer AI Alert';
    final body = message.notification?.body ?? message.data['body']?.toString() ?? '';
    final id = message.messageId ?? 'push_${DateTime.now().microsecondsSinceEpoch}';
    await _insert(id, title, body, 'push', message.sentTime ?? DateTime.now());
  }

  /// Optional: if the backend also writes alerts to users/{uid}/notifications,
  /// they show up here even when the push was missed.
  Future<void> startCloudSync() async {
    if (_cloudSub != null) return;
    try {
      final user = FirebaseAuth.instance.currentUser ?? (await FirebaseAuth.instance.signInAnonymously()).user;
      if (user == null) return;
      _cloudSub = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('notifications')
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots()
          .listen((snap) async {
        for (final change in snap.docChanges) {
          if (change.type != DocumentChangeType.added) continue;
          final d = change.doc.data();
          if (d == null) continue;
          final created = d['createdAt'];
          final time = created is Timestamp ? created.toDate() : DateTime.now();
          final old = DateTime.now().difference(time).inHours >= 24;
          await _insert(
            'cloud_${change.doc.id}',
            d['title']?.toString() ?? 'Share Safer AI Alert',
            d['body']?.toString() ?? '',
            'cloud',
            time,
            read: old,
          );
        }
      }, onError: (e) => debugPrint('Cloud notification sync error: $e'));
    } catch (e) {
      debugPrint('startCloudSync failed: $e');
    }
  }

  Future<void> markAllRead() async {
    final list = items.value;
    if (!list.any((n) => !n.read)) return;
    items.value = list.map((n) => AppNotification(id: n.id, title: n.title, body: n.body, source: n.source, time: n.time, read: true)).toList();
    await _persist();
  }

  Future<void> remove(String id) async {
    items.value = items.value.where((n) => n.id != id).toList();
    await _persist();
  }

  Future<void> clear() async {
    items.value = <AppNotification>[];
    await _persist();
  }
}
