# sharesafer-
📈 ShareSafer - AI Powered Share Market Assistant App.  Safe investing, smart analysis, aur market insights ek jagah.  Built for beginners and advanced traders.
# Share Safer AI — Android APK

This repository builds an Android APK using GitHub Actions.

## Included in this first demo build
- ₹50,000 virtual demo wallet
- Global market watch with clearly labelled sample/demo prices
- Manual simulated BUY and SELL orders
- Local trade history and wallet persistence
- AI Strategy Lab placeholder and risk information
- Reset demo account
- GitHub Actions APK build workflow

## Important limitations
This is a paper-trading prototype. It does not connect to a broker, does not place real orders, and does not include live exchange market data or a production AI trading model. Prices are sample values for app testing only. Do not use them for investment decisions.

Live market data requires a properly licensed data provider/API. Real-money trading would require a separate, explicitly approved development phase with broker integration, compliance checks, testing, and risk controls.

## Build APK
1. Upload these files to a GitHub repository named `share-safer-ai`.
2. Open the repository's **Actions** tab.
3. Select **Build Share Safer AI APK** and click **Run workflow**, or push a commit to `main`.
4. Open the completed workflow run.
5. Under **Artifacts**, download `share-safer-ai-apk`.

The APK is generated at:
`build/app/outputs/flutter-apk/app-release.apk`
