import 'package:flutter_test/flutter_test.dart';
import 'package:lafanga_app/main.dart';
import 'package:lafanga_app/mobile_bridge.dart';
import 'package:lafanga_app/scanner_page.dart';

void main() {
  test('MobileState parses native state without exposing a token', () {
    final state = MobileState.fromMap({
      'paired': true,
      'enabled': true,
      'serverUrl': 'http://192.168.0.10:4791',
      'profileId': 'p-profile',
      'deviceId': 'phone-1',
      'deviceName': 'Pixel',
      'phoneIp': '192.168.0.57',
      'networkType': 'wifi',
      'smsPermission': true,
      'notificationPermission': false,
      'logs': [
        {
          'at': '2026-12-29T10:00:00.000Z',
          'ok': true,
          'text': 'Login OTP delivered to bridge',
        },
      ],
    });
    expect(state.paired, isTrue);
    expect(state.enabled, isTrue);
    expect(state.serverUrl, 'http://192.168.0.10:4791');
    expect(state.deviceName, 'Pixel');
    expect(state.phoneIp, '192.168.0.57');
    expect(state.networkType, 'wifi');
    expect(state.smsPermission, isTrue);
    expect(state.notificationPermission, isFalse);
    expect(state.logs, hasLength(1));
    expect(state.logs.first.ok, isTrue);
  });

  test('ConnectionResult carries the pending wallet channel', () {
    final result = ConnectionResult.fromMap({
      'ok': true,
      'httpCode': 200,
      'pendingPurpose': 'payment',
      'pendingChannel': 'bkash',
      'runActive': true,
      'serverUrl': 'http://192.168.0.101:4791',
      'phoneIp': '192.168.0.57',
      'networkType': 'wifi',
    });
    expect(result.pendingPurpose, 'payment');
    expect(result.pendingChannel, 'bkash');
    expect(result.serverUrl, 'http://192.168.0.101:4791');
    expect(result.phoneIp, '192.168.0.57');
    expect(result.networkType, 'wifi');
  });

  test('Scanner accepts only Lafanga pairing QR links', () {
    const link =
        'lafanga://pair?url=http%3A%2F%2F192.168.0.10%3A4791&token=abc1234567&profileId=p-1';
    expect(isLafangaPairingLink(link), isTrue);
    expect(isLafangaPairingLink('  $link\n'), isTrue);
    expect(
      isLafangaPairingLink(
        'lafanga%3A%2F%2Fpair%3Furl%3Dhttp%253A%252F%252F192.168.0.10%253A4791%26token%3Dabc1234567',
      ),
      isTrue,
    );
    expect(isLafangaPairingLink('https://example.com'), isFalse);
    expect(isLafangaPairingLink('lafanga://other'), isFalse);
    expect(normalizeScannedPairingLink('  $link\n'), link);
  });

  testWidgets('Home screen renders the pairing UI', (tester) async {
    await tester.pumpWidget(const LafangaApp());
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Lafanga Auto OTP'), findsWidgets);
    expect(find.text('Scan QR code'), findsOneWidget);
    expect(find.text('Pair this phone'), findsOneWidget);
    expect(find.text('Receive SMS'), findsOneWidget);
  });
}
