# Share Safer AI — Notification update 1.4.1

## App-side changes included
- Firebase Cloud Messaging (FCM) initialization after Firebase Core.
- FCM notification permission request (Android 13+).
- FCM device-token generation and local persistence in SharedPreferences.
- FCM token refresh handling.
- Foreground FCM messages are shown through the local notification channel.
- Background FCM entry point and Android default notification channel metadata.
- Existing in-app paper-trading alerts (AI signal changes, BUY/SELL, Target, Stop Loss, market open and EOD report) are retained.
- Google Services Gradle plugin is now applied; google-services.json package must match `com.example.sharesafer`.

## Important limitation
FCM is a delivery service, not a market-monitoring service. When Android has stopped/suspended the app, its five-minute Dart timer cannot reliably fetch market prices or evaluate Target/Stop Loss. For alerts while the app is closed, a trusted backend must monitor market data and send FCM messages to the saved device token. No backend credentials or Firebase Admin service-account key may be placed in this APK or committed to GitHub.

The app currently stores the generated FCM token locally as `share_safer_fcm_token` and prints it to Android debug logs. This project update does not deploy a push-sending backend. Until that backend is deployed and configured, FCM pushes from a server will not be generated automatically.

## Build
GitHub Actions uses Flutter 3.24.0. Push the complete project to the `main` branch, then download the `share-safer-ai-apk` artifact from the successful Actions run. Install the new APK over the existing app.

## Verify
1. Open Share Safer AI and allow notifications.
2. Open Settings and tap **Test Notification**. This tests local notification delivery.
3. For FCM delivery testing, send a test notification from Firebase Console > Messaging to the app's FCM registration token. Foreground messages are converted to local notifications; background notification payloads are displayed by Android.
4. Test BUY/SELL/Target/Stop Loss only with paper trades and market data. These are informational alerts, not broker orders.
