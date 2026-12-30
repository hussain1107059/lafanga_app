# Lafanga Auto OTP (Android app)

Alada Flutter project — phone-er SMS theke **IVAC login OTP** ar **bKash / Nagad / Rocket / DBBL / Upay / SureCash / Tap payment OTP** automatically apnar PC-r Lafanga bridge-e pathay.

Direct APK download (64-bit phones, most Android phones): [lafanga-auto-otp.apk](https://github.com/hussain1107059/lafanga_app/releases/latest/download/lafanga-auto-otp.apk) (extension popup-er **Download Android app (APK)** link o eta-i, ~23 MB).

Purono 32-bit phone-er jonno: [lafanga-auto-otp-armeabi-v7a.apk](https://github.com/hussain1107059/lafanga_app/releases/latest/download/lafanga-auto-otp-armeabi-v7a.apk) (~19 MB).

Ei repo ta Lafanga extension/bridge project theke **sompurno alada**: `https://github.com/hussain1107059/lafanga_app`. Extension/bridge repo (`https://github.com/hussain1107059/Lafanga`) te pairing QR, LAN OTP listener (port `4791`) ar auto-submit support ache; ei app ta shudhu phone-er dike SMS dhore bridge-e pathay.

VS Code e ei folder ta alada window hishebe khulun (`File → Open Folder… → D:\BadhonByte\lafanga_app`), tahole Lafanga extension repo-r sathe mix hobe na.

## Ki kore

- Manifest-declared native Kotlin `SmsReceiver` (`SMS_RECEIVED`) SMS receive kore, app background/closed thakleo.
- Proti SMS-e age strict OTP parser chale. OTP na thakle ba SMS OTP-related na hole kichui kore na. Sender/route detection `phone_sms_provider` ar `visa_automation` er niyom follow kore: wallet sender/shortcode age, tarpor IVAC login; unsupported sender ba unrecognized purpose kokhono forward hoy na (pending OTP thakleo na). Tap sender only `tap`/`tapbd`/`trustaxiata`; `dutchbangla`/`dbbl` channel `rocket`.
- SMS ashar por bridge-ke `POST /api/mobile/heartbeat` diye jiggesh kore bridge oi profile-er jonno OTP wait korche kina, purpose (`login` / `payment`) ki ar payment wallet channel (`bkash`/`rocket`/`nagad`/`upay`/`tap`/`surecash`) ki.
- Wait na thakle, purpose/channel na mille ba duplicate SMS hole phone kichui pathay na.
- Match korle `POST /api/mobile/otp` diye code, purpose ar channel bridge-e pathay; bridge pending request-er sathe purpose/channel miliye `submitOtp(...)` kore login/payment OTP field fill kore.
- OTP code phone-er log/preferences-e **kothao save hoy na**; activity log-e shudhu success/failure status text thake.
- App-er **OTP RECEIVED & FORWARDED** card-e last kichu SMS-er **received code** ar **forwarded code** (ba `--` + reason) dekhay, sathe purpose (Login / wallet Payment), **kon SIM-e SMS esheche** (`SIM 1` / `SIM 2`; permission thakle carrier name), ar forwarded/ignored/failed status. Ei OTP trace shudhu memory-te thake; app restart ba Disconnect korlei muche jay, kothao save/log hoy na.

## Pairing

1. Bridge-er Cloudflare relay configure thakle phone+PC same WiFi-te thaka lagbe na. Relay URL set na thakle duita **same WiFi**-te thakbe.
2. Chrome extension popup → **Live** tab → **Mobile Auto OTP** → **Pair phone**. 5-minute-er one-time QR + pairing link dekhay.
3. Phone app khulun → **Scan QR code** (ba pairing link paste korun) → **Pair phone**. Ek Chrome profile-e **max 2 ta phone** pair kora jay (jemon login-er phone ar payment-er phone alada); 3rd phone add korte age extension popup theke ekta phone Remove korte hobe.
4. SMS permission allow korun. Notification permission optional (delivery alert-er jonno).
5. App **PAIRED** dekhale `Test connection` chele bridge reachable kina dekhte paren.
6. LAN mode-e Windows Firewall prompt ashle **Private networks**-e allow korun. Manual rule (admin PowerShell):
   ```powershell
   New-NetFirewallRule -DisplayName "Lafanga Mobile OTP" -Direction Inbound -Protocol TCP -LocalPort 4791 -Profile Private -Action Allow
   ```

Pairing link format: LAN mode `lafanga://pair?url=http://<PC-LAN-IP>:4791&token=<oneTimeToken>&profileId=<profileId>`; encrypted relay mode also includes a private `key` parameter in the scanned QR/link.
Token one-time; phone eta `POST /api/mobile/pair` diye persistent device token-e exchange kore. Persistent token shudhu phone-er native `SharedPreferences`-e thake; UI/Dart layer-e kokhono pathano hoy na. Bridge-e token-er SHA-256 hash `.data/mobile-devices.json`-e save hoy.

Phone theke pair remove: app-er **Disconnect** local key muche dey ar bridge reachable thakle phone-ta bridge theke-o unpair kore dey; extension popup-er device list theke **Remove** / **Remove all phones** bridge-e token revoke kore.

## Build

Requirements: Flutter 3.44+ (Dart 3.12+), Android SDK 37, Java 17.

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

APK output (per-phone CPU architecture, tai size kom):

- 64-bit (main release asset `lafanga-auto-otp.apk`): `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (~23 MB)
- 32-bit (asset `lafanga-auto-otp-armeabi-v7a.apk`): `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` (~19 MB)

`--split-per-abi` na diye universal `flutter build apk --release` korle sob CPU architecture ek APK-te jome ~62 MB hoy; tai release-er jonno split build-i use korun. Split korleo QR scanner-er ML Kit model bundled thake (fully offline scan), kono feature kom hoy na.

Notun build publish korte: GitHub-e notun release (jemon `v1.0.7`) koro ar `lafanga-auto-otp.apk` + `lafanga-auto-otp-armeabi-v7a.apk` asset upload koro; popup-er `releases/latest/download/...` link automatically notun release-e jabe.

Release build default-e debug signing key use kore so install kora jay; store-e publish korar age nijer keystore configure korun.

> Note: `android/gradle.properties`-e `kotlin.incremental=false` deya ache. Windows-e project folder ar Pub cache alada drive/root-e thakle Kotlin 2.3 incremental cache `different roots` error dey; eta bondho korle build thik chole.

## Project structure

```text
lafanga_app/
├─ lib/
│  ├─ main.dart            # Flutter UI (pairing, permissions, status, activity)
│  ├─ mobile_bridge.dart   # MethodChannel wrapper + state models
│  └─ scanner_page.dart    # mobile_scanner QR scanner
├─ android/app/src/main/
│  ├─ AndroidManifest.xml  # permissions, SMS receiver, lafanga:// deep link, cleartext LAN
│  └─ kotlin/com/lafanga/lafanga_app/
│     ├─ MainActivity.kt   # MethodChannel, deep link, pairing, permissions
│     ├─ SmsReceiver.kt    # background SMS receiver + heartbeat/forward logic
│     ├─ OtpParser.kt      # strict OTP extraction + login/payment purpose detection
│     ├─ MobileApi.kt      # HttpURLConnection client (pair/heartbeat/otp)
│     ├─ MobileOtpStore.kt # SharedPreferences + non-secret activity log
│     └─ OtpNotification.kt# native status notifications
├─ test/widget_test.dart
└─ pubspec.yaml
```

## Android permissions

| Permission | Keno |
|---|---|
| `RECEIVE_SMS` | Incoming OTP SMS catch korte |
| `INTERNET`, `ACCESS_NETWORK_STATE` | Local bridge-e LAN HTTP call |
| `ACCESS_LOCAL_NETWORK` | Android 17 (API 37)-te local bridge connection allow korte |
| `POST_NOTIFICATIONS` | Delivery/error status notification (optional) |
| `CAMERA` | Pairing QR scan (optional — manual paste fallback ache) |

`android:usesCleartextTraffic="true"` deya ache karon bridge LAN HTTP (`http://192.168.x.x:4791`) use kore.

## Security notes

- OTP code kothao log, notification, history ba SharedPreferences-e save hoy na.
- Persisted data shudhu: bridge URL, profileId, deviceId, device token (phone-only), device name, enabled flag, non-secret activity log, ar duplicate-SMS-er SHA-256 fingerprint (code/body nei, sirf timestamp+sender+code-length hash).
- LAN pairing `http://` local network-e; bridge-er main control API (`4789`) loopback-only thake. Encrypted relay pairing uses HTTPS and keeps the relay key only in native phone preferences and the local bridge pairing file; Cloudflare sees route, random channel/request IDs, and timing metadata, not request/response plaintext.
- Extension theke phone remove korle phone-er token sathe sathe invalid hoy.

## Troubleshooting

- **Extension/bridge theke phone remove korar por Scan QR option ashe na**: app-ta bridge-er sathe check kore; extension theke remove kora phone er token 401 pele app nijei local stale pairing muche **Scan QR code** option abar dey (app khule/resume korlei auto check hoy). Tarpor extension theke **Pair phone** cheye notun QR scan korun.
- **App theke Test connection click korle extension-e visual**: phone theke manual test heartbeat gele extension popup-er phone row-e **test OK** badge/pulse ar niche **Connection test OK: <phone> - just now** line dekhay, sathe ekbar toast ashe. Shudhu bridge reachability test; kono OTP code dekhay na.
- **QR scan hoy na**: camera permission check korun; manual paste option ache (extension-er "Copy pairing link" button theke copy kore paste korun).
- **Pairing failed / 401**: QR 5 minute-e expire hoy ba agei use hoy geche — extension theke abar **Pair phone** chele notun QR nin.
- **Bridge unreachable**: LAN mode-e phone ar PC same WiFi-e ache kina, PC-r LAN IP `http://<IP>:4791/health` phone browser-e khule dekhun, Windows Firewall-e TCP 4791 allow ache kina dekhun. Relay mode-e check Cloudflare Worker health at `<relay-url>/health`, and confirm bridge relay URL config is installed. Android 17-e direct LAN mode-er jonno **Local network access** permission din.
- **OTP auto submit hocche na**: popup-e device **online** ache kina, phone-e SMS permission granted kina, ar bridge oi somoy OTP wait korche kina dekhe activity log dekhabe. Manual OTP box shob somoy fallback hishebe ache.
- **PC-r IP/port badle**: abar pair korte hobe (bridge URL phone-e save thake).
