import 'package:flutter/services.dart';

/// Native bridge for the SMS receiver and pairing state. The device token stays
/// inside native SharedPreferences and is never passed to the Flutter UI.
class MobileOtpBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.lafanga.lafanga_app/mobile_otp',
  );

  static void setMethodCallHandler(
    Future<Object?> Function(MethodCall call)? handler,
  ) {
    _channel.setMethodCallHandler(handler);
  }

  static Future<MobileState> getState() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getState');
    return MobileState.fromMap(raw);
  }

  static Future<String?> takePendingLink() =>
      _channel.invokeMethod<String>('getPendingLink');

  static Future<PairingPreview> previewLink(String link) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'previewPairingLink',
      {'link': link},
    );
    return PairingPreview.fromMap(raw);
  }

  static Future<PairOutcome> pair(String link, {String? deviceName}) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('pair', {
      'link': link,
      if (deviceName != null && deviceName.trim().isNotEmpty)
        'deviceName': deviceName.trim(),
    });
    return PairOutcome.fromMap(raw);
  }

  static Future<ConnectionResult> testConnection({bool manual = false}) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'testConnection',
      {'manual': manual},
    );
    return ConnectionResult.fromMap(raw);
  }

  static Future<MobileState> disconnect() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('disconnect');
    return MobileState.fromMap(raw);
  }

  static Future<MobileState> setEnabled(bool enabled) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'setEnabled',
      {'enabled': enabled},
    );
    return MobileState.fromMap(raw);
  }

  static Future<MobileState> setDeviceName(String name) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'setDeviceName',
      {'name': name},
    );
    return MobileState.fromMap(raw);
  }

  static Future<MobileState> requestPermissions() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'requestPermissions',
    );
    return MobileState.fromMap(raw);
  }

  static Future<void> openSettings() =>
      _channel.invokeMethod<void>('openSettings');

  static Future<MobileState> clearLogs() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('clearLogs');
    return MobileState.fromMap(raw);
  }

  static Future<MobileState> clearOtpTrace() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'clearOtpTrace',
    );
    return MobileState.fromMap(raw);
  }

  static Future<void> playTone(String kind) async {
    try {
      await _channel.invokeMethod<void>('playTone', {'kind': kind});
    } catch (_) {
      // Sound feedback is optional; ignore channel errors.
    }
  }
}

class ActivityLog {
  const ActivityLog({required this.at, required this.ok, required this.text});

  final DateTime? at;
  final bool ok;
  final String text;

  factory ActivityLog.fromMap(Map<Object?, Object?> map) {
    return ActivityLog(
      at: DateTime.tryParse('${map['at'] ?? ''}')?.toLocal(),
      ok: map['ok'] == true,
      text: '${map['text'] ?? ''}',
    );
  }
}

class OtpTraceEntry {
  const OtpTraceEntry({
    required this.id,
    required this.at,
    required this.code,
    required this.purpose,
    required this.channel,
    required this.simLabel,
    required this.forwarded,
    required this.status,
    required this.detail,
  });

  final int id;
  final DateTime? at;
  final String code;
  final String? purpose;
  final String? channel;
  final String simLabel;
  final bool forwarded;
  final String status;
  final String detail;

  factory OtpTraceEntry.fromMap(Map<Object?, Object?> map) {
    String? optionalText(Object? value) {
      final text = '${value ?? ''}'.trim();
      return text.isEmpty ? null : text;
    }

    return OtpTraceEntry(
      id: (map['id'] as num?)?.toInt() ?? 0,
      at: DateTime.tryParse('${map['at'] ?? ''}')?.toLocal(),
      code: '${map['code'] ?? ''}',
      purpose: optionalText(map['purpose']),
      channel: optionalText(map['channel']),
      simLabel: '${map['simLabel'] ?? ''}',
      forwarded: map['forwarded'] == true,
      status: '${map['status'] ?? ''}',
      detail: '${map['detail'] ?? ''}',
    );
  }
}

class MobileState {
  const MobileState({
    required this.paired,
    required this.enabled,
    required this.relayMode,
    required this.serverUrl,
    required this.profileId,
    required this.deviceId,
    required this.deviceName,
    required this.phoneIp,
    required this.networkType,
    required this.smsPermission,
    required this.notificationPermission,
    required this.localNetworkPermission,
    required this.logs,
    this.otpTrace = const [],
  });

  static const empty = MobileState(
    paired: false,
    enabled: false,
    relayMode: false,
    serverUrl: '',
    profileId: '',
    deviceId: '',
    deviceName: '',
    phoneIp: '',
    networkType: '',
    smsPermission: false,
    notificationPermission: false,
    localNetworkPermission: false,
    logs: [],
    otpTrace: [],
  );

  final bool paired;
  final bool enabled;
  final bool relayMode;
  final String serverUrl;
  final String profileId;
  final String deviceId;
  final String deviceName;
  final String phoneIp;
  final String networkType;
  final bool smsPermission;
  final bool notificationPermission;
  final bool localNetworkPermission;
  final List<ActivityLog> logs;
  final List<OtpTraceEntry> otpTrace;

  factory MobileState.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return empty;
    final rawLogs = map['logs'];
    final logs = <ActivityLog>[];
    if (rawLogs is List) {
      for (final item in rawLogs) {
        if (item is Map<Object?, Object?>) {
          logs.add(ActivityLog.fromMap(item));
        } else if (item is Map) {
          logs.add(ActivityLog.fromMap(Map<Object?, Object?>.from(item)));
        }
      }
    }
    final rawTrace = map['otpTrace'];
    final otpTrace = <OtpTraceEntry>[];
    if (rawTrace is List) {
      for (final item in rawTrace) {
        if (item is Map<Object?, Object?>) {
          otpTrace.add(OtpTraceEntry.fromMap(item));
        } else if (item is Map) {
          otpTrace.add(
            OtpTraceEntry.fromMap(Map<Object?, Object?>.from(item)),
          );
        }
      }
    }
    return MobileState(
      paired: map['paired'] == true,
      enabled: map['enabled'] == true,
      relayMode: map['relayMode'] == true,
      serverUrl: '${map['serverUrl'] ?? ''}',
      profileId: '${map['profileId'] ?? ''}',
      deviceId: '${map['deviceId'] ?? ''}',
      deviceName: '${map['deviceName'] ?? ''}',
      phoneIp: '${map['phoneIp'] ?? ''}',
      networkType: '${map['networkType'] ?? ''}',
      smsPermission: map['smsPermission'] == true,
      notificationPermission: map['notificationPermission'] == true,
      localNetworkPermission: map['localNetworkPermission'] == true,
      logs: logs,
      otpTrace: otpTrace,
    );
  }
}

class PairingPreview {
  const PairingPreview({
    required this.ok,
    required this.relayMode,
    required this.serverUrl,
    required this.profileId,
    required this.tokenLength,
    required this.error,
  });

  final bool ok;
  final bool relayMode;
  final String serverUrl;
  final String profileId;
  final int tokenLength;
  final String error;

  factory PairingPreview.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const PairingPreview(
        ok: false,
        relayMode: false,
        serverUrl: '',
        profileId: '',
        tokenLength: 0,
        error: 'Invalid pairing link.',
      );
    }
    return PairingPreview(
      ok: map['ok'] == true,
      relayMode: map['relayMode'] == true,
      serverUrl: '${map['serverUrl'] ?? ''}',
      profileId: '${map['profileId'] ?? ''}',
      tokenLength: (map['tokenLength'] as num?)?.toInt() ?? 0,
      error: '${map['error'] ?? ''}',
    );
  }
}

class PairOutcome {
  const PairOutcome({
    required this.ok,
    required this.error,
    required this.state,
    required this.connected,
    required this.bridgeError,
  });

  final bool ok;
  final String error;
  final MobileState? state;
  final bool connected;
  final String bridgeError;

  factory PairOutcome.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const PairOutcome(
        ok: false,
        error: 'Pairing failed.',
        state: null,
        connected: false,
        bridgeError: '',
      );
    }
    final rawState = map['state'];
    return PairOutcome(
      ok: map['ok'] == true,
      error: '${map['error'] ?? ''}',
      state: rawState is Map
          ? MobileState.fromMap(Map<Object?, Object?>.from(rawState))
          : null,
      connected: map['connected'] == true,
      bridgeError: '${map['bridgeError'] ?? ''}',
    );
  }
}

class ConnectionResult {
  const ConnectionResult({
    required this.ok,
    required this.httpCode,
    required this.pendingPurpose,
    required this.pendingChannel,
    required this.runActive,
    required this.error,
    required this.serverUrl,
    required this.phoneIp,
    required this.networkType,
  });

  final bool ok;
  final int httpCode;
  final String? pendingPurpose;
  final String? pendingChannel;
  final bool runActive;
  final String? error;
  final String serverUrl;
  final String phoneIp;
  final String networkType;

  factory ConnectionResult.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const ConnectionResult(
        ok: false,
        httpCode: 0,
        pendingPurpose: null,
        pendingChannel: null,
        runActive: false,
        error: 'No response from the app.',
        serverUrl: '',
        phoneIp: '',
        networkType: '',
      );
    }
    final purpose = '${map['pendingPurpose'] ?? ''}';
    final channel = '${map['pendingChannel'] ?? ''}';
    final serverUrl = '${map['serverUrl'] ?? ''}'.trim();
    final phoneIp = '${map['phoneIp'] ?? ''}'.trim();
    final networkType = '${map['networkType'] ?? ''}'.trim();
    return ConnectionResult(
      ok: map['ok'] == true,
      httpCode: (map['httpCode'] as num?)?.toInt() ?? 0,
      pendingPurpose: purpose.isEmpty ? null : purpose,
      pendingChannel: channel.isEmpty ? null : channel,
      runActive: map['runActive'] == true,
      error: (map['error'] as String?)?.trim().isEmpty == true
          ? null
          : map['error'] as String?,
      serverUrl: serverUrl,
      phoneIp: phoneIp,
      networkType: networkType,
    );
  }
}
