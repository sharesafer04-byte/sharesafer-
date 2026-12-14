
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance =
      NotificationService._();

  final FirebaseMessaging _messaging =
      FirebaseMessaging.instance;

  String? fcmToken;

  Future<void> initialize() async {
    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      debugPrint(
        'Notification permission: ${settings.authorizationStatus}',
      );

      if (Platform.isAndroid) {
        await _messaging.setAutoInitEnabled(true);
      }

      fcmToken = await _messaging.getToken();

      if (fcmToken != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'share_safer_fcm_token',
          fcmToken!,
        );
        debugPrint('FCM TOKEN: $fcmToken');
      }

      _messaging.onTokenRefresh.listen((token) async {
        fcmToken = token;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'share_safer_fcm_token',
          token,
        );

        debugPrint('FCM TOKEN UPDATED');
      });

      FirebaseMessaging.onMessage.listen((message) {
        debugPrint(
          'FCM RECEIVED: ${message.notification?.title}',
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        debugPrint('Notification opened');
      });

      debugPrint('NotificationService initialized');
    } catch (e) {
      debugPrint('Notification initialization error: $e');
    }
  }
}
