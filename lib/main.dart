import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mobile_bridge.dart';
import 'scanner_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LafangaApp());
}

const _bgTop = Color(0xFF081C24);
const _bgBottom = Color(0xFF061217);
const _surface = Color(0xFF0E242E);
const _surfaceHigh = Color(0xFF13303C);
const _border = Color(0xFF1D424F);
const _teal = Color(0xFF14B8A6);
const _tealBright = Color(0xFF2DD4BF);
const _tealDeep = Color(0xFF0F766E);
const _ink = Color(0xFFEAF7FA);
const _muted = Color(0xFF9BB7C4);
const _amber = Color(0xFFFBBF24);
const _rose = Color(0xFFFB7185);
const _green = Color(0xFF34D399);

class LafangaApp extends StatelessWidget {
  const LafangaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _teal,
      brightness: Brightness.dark,
      surface: _surface,
    );
    return MaterialApp(
      title: 'Lafanga Auto OTP',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme.copyWith(
          primary: _tealBright,
          onPrimary: const Color(0xFF03251F),
          secondary: _teal,
          surface: _surface,
          onSurface: _ink,
          error: _rose,
        ),
        scaffoldBackgroundColor: _bgBottom,
        appBarTheme: const AppBarTheme(
          backgroundColor: _bgTop,
          foregroundColor: _ink,
          elevation: 0,
          centerTitle: false,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: _surfaceHigh,
          contentTextStyle: TextStyle(color: _ink),
          behavior: SnackBarBehavior.floating,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0A1C24),
          hintStyle: const TextStyle(color: Color(0xFF6F8B98), fontSize: 12.5),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _tealBright, width: 1.4),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _tealBright,
            foregroundColor: const Color(0xFF03251F),
            disabledBackgroundColor: const Color(0xFF1B3B44),
            disabledForegroundColor: const Color(0xFF79939E),
            minimumSize: const Size(0, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: const BorderSide(color: _border),
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  MobileState _state = MobileState.empty;
  bool _loading = true;
  bool _pairing = false;
  bool _testing = false;
  bool _verifyingPairing = false;
  String _pairError = '';
  ConnectionResult? _connection;
  Timer? _heartbeatTimer;
  bool _heartbeatInFlight = false;

  final TextEditingController _linkController = TextEditingController();
  Timer? _previewDebounce;
  PairingPreview? _preview;
  bool _previewLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MobileOtpBridge.setMethodCallHandler(_handleNativeCall);
    _linkController.addListener(_onLinkChanged);
    _startHeartbeat();
    _refresh();
    _checkPendingLink();
  }

  @override
  void dispose() {
    _stopHeartbeat();
    WidgetsBinding.instance.removeObserver(this);
    MobileOtpBridge.setMethodCallHandler(null);
    _previewDebounce?.cancel();
    _linkController.removeListener(_onLinkChanged);
    _linkController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startHeartbeat();
      _refresh();
      _checkPendingLink();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _stopHeartbeat();
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _backgroundHeartbeat(),
    );
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (!mounted) return null;
    switch (call.method) {
      case 'pairingLink':
        final link = '${call.arguments ?? ''}'.trim();
        if (link.isNotEmpty) {
          await _presentScannedLink(link);
        }
        break;
      case 'permissionsChanged':
        final args = call.arguments;
        if (args is Map) {
          setState(() {
            _state = MobileState.fromMap(Map<Object?, Object?>.from(args));
          });
        } else {
          await _refresh();
        }
        break;
      case 'otpTraceChanged':
        final args = call.arguments;
        if (args is Map) {
          setState(() {
            _state = MobileState.fromMap(Map<Object?, Object?>.from(args));
          });
        } else {
          await _refresh();
        }
        break;
      case 'nativeError':
        _showSnack('${call.arguments ?? 'Unexpected app error'}', error: true);
        break;
    }
    return null;
  }

  Future<void> _refresh() async {
    try {
      final next = await MobileOtpBridge.getState();
      if (!mounted) return;
      setState(() {
        _state = next;
        _loading = false;
      });
      if (next.paired) {
        unawaited(_verifyPairedWithBridge());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String get _effectivePhoneIp =>
      _connection != null ? _connection!.phoneIp : _state.phoneIp;
  String get _effectiveNetworkType =>
      _connection != null ? _connection!.networkType : _state.networkType;
  String get _effectiveServerUrl {
    final fromConnection = _connection?.serverUrl.trim() ?? '';
    return fromConnection.isNotEmpty ? fromConnection : _state.serverUrl.trim();
  }

  String _networkName(String type) {
    switch (type) {
      case 'wifi':
        return 'WiFi';
      case 'ethernet':
        return 'Ethernet';
      case 'mobile':
        return 'Mobile data';
      case 'offline':
        return 'Offline';
      default:
        return '';
    }
  }

  String _phoneIpDisplay(String ip, String type) {
    if (ip.isNotEmpty) {
      final label = _networkName(type);
      return label.isEmpty ? ip : '$ip ($label)';
    }
    switch (type) {
      case 'mobile':
        return 'No WiFi IP (mobile data)';
      case 'offline':
        return 'No connection';
      case 'wifi':
      case 'ethernet':
        return '${_networkName(type)} - waiting for IPv4';
      default:
        return 'Not available';
    }
  }

  String _endpointLabel(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return '-';
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.host.isNotEmpty) {
      if (uri.pathSegments.length >= 2 &&
          uri.pathSegments[0] == 'relay' &&
          uri.pathSegments[1] == 'v1') {
        return 'Encrypted relay';
      }
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return raw
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
  }

  String? _networkChangeMessage(
    String beforePhoneIp,
    String beforeServerUrl,
    String beforeNetworkType,
    ConnectionResult result,
  ) {
    final afterPhoneIp = result.phoneIp.trim();
    final afterServerUrl = result.serverUrl.trim();
    final afterNetworkType = result.networkType.trim();
    final ipChanged = beforePhoneIp.isNotEmpty && beforePhoneIp != afterPhoneIp;
    final typeChanged = beforeNetworkType.isNotEmpty &&
        afterNetworkType.isNotEmpty &&
        beforeNetworkType != afterNetworkType;
    final beforeHost = _endpointLabel(beforeServerUrl);
    final afterHost = _endpointLabel(afterServerUrl);
    final bridgeChanged = beforeHost.isNotEmpty &&
        afterHost.isNotEmpty &&
        beforeHost != afterHost;
    if (!ipChanged && !typeChanged && !bridgeChanged) return null;
    final details = <String>[];
    if (afterPhoneIp.isNotEmpty) {
      details.add('Phone IP $afterPhoneIp');
    } else {
      details.add('Phone: ${_phoneIpDisplay('', afterNetworkType)}');
    }
    if (afterHost.isNotEmpty && afterHost != '-') {
      details.add('PC $afterHost');
    }
    final status = result.ok ? 'Connected' : 'Bridge unreachable';
    return 'Network changed - $status. ${details.join(' - ')}';
  }

  Future<void> _handlePairingRemoved({bool showMessage = true}) async {
    final wasPaired = _state.paired;
    final next = await MobileOtpBridge.disconnect();
    if (!mounted) return;
    setState(() {
      _state = next;
      _connection = null;
      _pairError =
          'Phone pairing was removed on the bridge. Scan a new QR from the extension.';
    });
    if (wasPaired) {
      unawaited(MobileOtpBridge.playTone('disconnected'));
    }
    if (showMessage) {
      _showSnack(_pairError, error: true);
    }
  }

  Future<void> _backgroundHeartbeat() async {
    if (_heartbeatInFlight ||
        _pairing ||
        _verifyingPairing ||
        _testing ||
        !_state.paired) {
      return;
    }
    _heartbeatInFlight = true;
    final beforePhoneIp = _effectivePhoneIp;
    final beforeServerUrl = _effectiveServerUrl;
    final beforeNetworkType = _effectiveNetworkType;
    try {
      final result = await MobileOtpBridge.testConnection();
      if (!mounted || !_state.paired) return;
      if (result.httpCode == 401) {
        await _handlePairingRemoved(showMessage: false);
        return;
      }
      final networkMessage = _networkChangeMessage(
        beforePhoneIp,
        beforeServerUrl,
        beforeNetworkType,
        result,
      );
      setState(() => _connection = result);
      if (networkMessage != null) {
        unawaited(MobileOtpBridge.playTone('network'));
        _showSnack(networkMessage, error: !result.ok);
      }
    } catch (_) {
      // Keep the previous state on transient errors; the next tick retries.
    } finally {
      _heartbeatInFlight = false;
    }
  }

  /// Checks whether the bridge still knows this phone. If the phone was
  /// removed from the extension/bridge, clear the stale local pairing so the
  /// "Scan QR code" option appears again automatically.
  Future<void> _verifyPairedWithBridge() async {
    if (_verifyingPairing || _pairing) return;
    _verifyingPairing = true;
    final beforePhoneIp = _effectivePhoneIp;
    final beforeServerUrl = _effectiveServerUrl;
    final beforeNetworkType = _effectiveNetworkType;
    try {
      final result = await MobileOtpBridge.testConnection();
      if (!mounted) return;
      if (result.httpCode == 401) {
        await _handlePairingRemoved();
      } else {
        final networkMessage = _networkChangeMessage(
          beforePhoneIp,
          beforeServerUrl,
          beforeNetworkType,
          result,
        );
        setState(() => _connection = result);
        if (networkMessage != null) {
          unawaited(MobileOtpBridge.playTone('network'));
          _showSnack(networkMessage, error: !result.ok);
        }
      }
    } catch (_) {
      // Bridge may be offline; keep the local pairing until reachable.
    } finally {
      _verifyingPairing = false;
    }
  }

  Future<void> _checkPendingLink() async {
    try {
      final link = await MobileOtpBridge.takePendingLink();
      if (!mounted || link == null || link.trim().isEmpty) return;
      await _presentScannedLink(link.trim());
    } catch (_) {
      // Ignore; deep link is optional.
    }
  }

  Future<void> _presentScannedLink(String link) async {
    _linkController.clear();
    final preview = await MobileOtpBridge.previewLink(link);
    if (!mounted) return;
    setState(() => _preview = preview);
    if (!preview.ok) {
      _showSnack(preview.error, error: true);
      return;
    }
    final confirmed = await _confirmPairing(preview);
    if (confirmed && mounted) {
      await _pairWithLink(link);
    }
  }

  Future<bool> _confirmPairing(PairingPreview preview) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Pair this phone?',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              preview.relayMode
                  ? 'This phone will send login and payment OTP SMS to this PC bridge through the encrypted relay.'
                  : 'This phone will send login and payment OTP SMS to this PC bridge over local WiFi.',
              style: const TextStyle(
                color: _muted,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            _InfoLine(
              label: 'Bridge',
              value: preview.relayMode ? 'Encrypted relay' : preview.serverUrl,
            ),
            if (preview.profileId.isNotEmpty) ...[
              const SizedBox(height: 8),
              _InfoLine(label: 'Profile', value: preview.profileId),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(foregroundColor: _muted),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Pair phone'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _onLinkChanged() {
    _previewDebounce?.cancel();
    final link = _linkController.text.trim();
    if (link.isEmpty) {
      if (_preview != null || _previewLoading) {
        setState(() {
          _preview = null;
          _previewLoading = false;
        });
      }
      return;
    }
    _previewDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      final requested = link;
      setState(() => _previewLoading = true);
      final preview = await MobileOtpBridge.previewLink(requested);
      if (!mounted || _linkController.text.trim() != requested) return;
      setState(() {
        _preview = preview;
        _previewLoading = false;
      });
    });
  }

  Future<void> _scanQr() async {
    final link = await ScannerPage.open(context);
    if (!mounted || link == null || link.trim().isEmpty) return;
    await _presentScannedLink(link.trim());
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        _showSnack('Clipboard is empty.', error: true);
        return;
      }
      _linkController.text = text;
      _linkController.selection = TextSelection.collapsed(offset: text.length);
    } catch (_) {
      _showSnack('Could not read the clipboard.', error: true);
    }
  }

  Future<void> _pairWithLink(String link) async {
    setState(() {
      _pairing = true;
      _pairError = '';
    });
    final outcome = await MobileOtpBridge.pair(link);
    if (!mounted) return;
    setState(() {
      _pairing = false;
      if (outcome.state != null) _state = outcome.state!;
      if (outcome.ok) {
        _linkController.clear();
        _preview = null;
        _connection = null;
      } else {
        _pairError = outcome.error.isEmpty
            ? 'Pairing failed. Try again.'
            : outcome.error;
      }
    });
    if (!outcome.ok) {
      _showSnack(_pairError, error: true);
      return;
    }
    unawaited(MobileOtpBridge.playTone('paired'));
    _showSnack('Phone paired with the Lafanga bridge.');
    if (outcome.connected) {
      await _testConnection(silent: true);
    } else if (outcome.bridgeError.isNotEmpty) {
      _showSnack(
        'Paired, but the bridge is not reachable right now: ${outcome.bridgeError}',
        error: true,
      );
    }
  }

  Future<void> _testConnection({bool silent = false}) async {
    if (_testing) return;
    final beforePhoneIp = _effectivePhoneIp;
    final beforeServerUrl = _effectiveServerUrl;
    final beforeNetworkType = _effectiveNetworkType;
    setState(() => _testing = true);
    final result = await MobileOtpBridge.testConnection(manual: !silent);
    if (!mounted) return;
    if (result.httpCode == 401) {
      if (mounted) setState(() => _testing = false);
      await _handlePairingRemoved(showMessage: !silent);
      return;
    }
    final networkMessage = _networkChangeMessage(
      beforePhoneIp,
      beforeServerUrl,
      beforeNetworkType,
      result,
    );
    setState(() {
      _testing = false;
      _connection = result;
    });
    if (networkMessage != null) {
      unawaited(MobileOtpBridge.playTone('network'));
      _showSnack(networkMessage, error: !result.ok);
    } else if (!result.ok && !silent) {
      _showSnack(
        result.error ?? 'Could not reach the bridge.',
        error: true,
      );
    }
  }

  Future<void> _requestPermissions() async {
    final next = await MobileOtpBridge.requestPermissions();
    if (!mounted) return;
    setState(() => _state = next);
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Disconnect phone?',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        content: const Text(
          'The phone key will be removed from this device. To pair again, start a new pairing QR from the extension.',
          style: TextStyle(color: _muted, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(foregroundColor: _muted),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: _rose,
              foregroundColor: const Color(0xFF2B0710),
            ),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final next = await MobileOtpBridge.disconnect();
    if (!mounted) return;
    setState(() {
      _state = next;
      _connection = null;
      _pairError = '';
    });
    unawaited(MobileOtpBridge.playTone('disconnected'));
    _showSnack('Phone disconnected from this device.');
  }

  Future<void> _toggleEnabled(bool value) async {
    final next = await MobileOtpBridge.setEnabled(value);
    if (!mounted) return;
    setState(() => _state = next);
  }

  Future<void> _clearLogs() async {
    final next = await MobileOtpBridge.clearLogs();
    if (!mounted) return;
    setState(() => _state = next);
  }

  Future<void> _clearOtpTrace() async {
    final next = await MobileOtpBridge.clearOtpTrace();
    if (!mounted) return;
    setState(() => _state = next);
  }

  void _showSnack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                error ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                color: error ? _rose : _green,
                size: 19,
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(message)),
            ],
          ),
          duration: Duration(seconds: error ? 5 : 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_bgTop, _bgBottom],
          ),
        ),
        child: SafeArea(
          child: RefreshIndicator(
            color: _tealBright,
            backgroundColor: _surface,
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                _buildHeader(),
                const SizedBox(height: 16),
                _buildStatusCard(state),
                const SizedBox(height: 14),
                _buildPermissionsCard(state),
                const SizedBox(height: 14),
                if (!state.paired) _buildPairCard() else _buildPairedHint(),
                const SizedBox(height: 14),
                _buildHowItWorksCard(),
                if (state.otpTrace.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildOtpTraceCard(state),
                ],
                if (state.logs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildActivityCard(state),
                ],
                const SizedBox(height: 18),
                const Center(
                  child: Text(
                    'Lafanga Auto OTP  ·  stays on your local WiFi',
                    style: TextStyle(
                      color: Color(0xFF5F7C89),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_tealBright, _tealDeep],
            ),
            boxShadow: [
              BoxShadow(
                color: _teal.withValues(alpha: 0.32),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            Icons.sms_rounded,
            color: Color(0xFF03251F),
            size: 25,
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lafanga Auto OTP',
                style: TextStyle(
                  color: _ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Phone SMS → PC bridge  ·  login & payment',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard(MobileState state) {
    final paired = state.paired;
    final paused = paired && !state.enabled;
    final statusLabel = !paired
        ? 'NOT PAIRED'
        : paused
            ? 'PAUSED'
            : 'PAIRED';
    final statusColor = !paired
        ? _muted
        : paused
            ? _amber
            : _green;
    return _Panel(
      glow: paired ? _teal.withValues(alpha: 0.12) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor.withValues(alpha: 0.14),
                  border: Border.all(color: statusColor.withValues(alpha: 0.45)),
                ),
                child: Icon(
                  paired
                      ? (paused
                          ? Icons.pause_rounded
                          : Icons.phonelink_ring_rounded)
                      : Icons.phone_android_rounded,
                  color: statusColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      paired
                          ? (state.deviceName.isEmpty
                              ? 'Android phone'
                              : state.deviceName)
                          : 'Connect this phone to your PC bridge',
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (_loading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _tealBright,
                  ),
                ),
            ],
          ),
          if (paired) ...[
            const SizedBox(height: 12),
            _InfoLine(
              label: 'Phone IP',
              value: _phoneIpDisplay(
                _effectivePhoneIp,
                _effectiveNetworkType,
              ),
            ),
            const SizedBox(height: 7),
            _InfoLine(
              label: 'PC IP',
              value: _endpointLabel(_effectiveServerUrl),
            ),
            const SizedBox(height: 7),
            _InfoLine(
              label: 'Profile',
              value: state.profileId.isEmpty ? '-' : state.profileId,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _testing ? null : () => _testConnection(),
                    icon: _testing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF79939E),
                            ),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text(_testing ? 'Checking…' : 'Test connection'),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: _disconnect,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _rose,
                    side: BorderSide(color: _rose.withValues(alpha: 0.4)),
                  ),
                  child: const Text('Disconnect'),
                ),
              ],
            ),
            if (_connection != null) ...[
              const SizedBox(height: 10),
              _buildConnectionBanner(_connection!),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1C24),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Auto-forward SMS OTP',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'When off, incoming SMS is ignored until turned back on.',
                          style: TextStyle(color: _muted, fontSize: 11.2),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.enabled,
                    onChanged: _toggleEnabled,
                    activeThumbColor: const Color(0xFF03251F),
                    activeTrackColor: _tealBright,
                    inactiveThumbColor: const Color(0xFF8FA8B4),
                    inactiveTrackColor: const Color(0xFF17333E),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            const Text(
              'Install the Lafanga extension in Chrome, open its popup Live tab, then tap Pair phone to show a 5-minute QR code.',
              style: TextStyle(color: _muted, fontSize: 12.5, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }

  String? _walletLabel(String? channel) {
    switch (channel) {
      case 'bkash':
        return 'bKash';
      case 'rocket':
        return 'Rocket';
      case 'nagad':
        return 'Nagad';
      case 'upay':
        return 'Upay';
      case 'tap':
        return 'Tap';
      case 'surecash':
        return 'SureCash';
      default:
        return null;
    }
  }

  Widget _buildConnectionBanner(ConnectionResult result) {
    final ok = result.ok;
    final color = ok ? _green : _rose;
    String message;
    if (ok) {
      if (result.pendingPurpose == 'payment') {
        final wallet = _walletLabel(result.pendingChannel);
        message =
            'Bridge reachable  ·  waiting for ${wallet == null ? 'Payment' : '$wallet Payment'} OTP now';
      } else if (result.pendingPurpose == 'login') {
        message = 'Bridge reachable  ·  waiting for Login OTP now';
      } else if (result.runActive) {
        message = 'Bridge reachable  ·  run active, no OTP request yet';
      } else {
        message = 'Bridge reachable  ·  no OTP request right now';
      }
    } else if (result.httpCode == 401) {
      message =
          'Phone pairing was removed on the bridge. Disconnect and pair again from the extension.';
    } else {
      message = result.error ?? 'Could not reach the bridge.';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            color: color,
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: ok ? const Color(0xFFA7F3D0) : const Color(0xFFFECDD3),
                fontSize: 11.8,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionsCard(MobileState state) {
    final smsOk = state.smsPermission;
    final notifOk = state.notificationPermission;
    final localNetworkOk =
        state.relayMode || state.localNetworkPermission;
    final allOk = smsOk &&
        notifOk &&
        (state.relayMode || !state.paired || localNetworkOk);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionLabel(text: 'PHONE PERMISSIONS'),
          const SizedBox(height: 10),
          _PermissionRow(
            icon: Icons.mark_email_unread_rounded,
            title: 'Receive SMS',
            subtitle: 'Required to catch OTP codes automatically',
            granted: smsOk,
            requiredPermission: true,
          ),
          const SizedBox(height: 9),
          _PermissionRow(
            icon: Icons.notifications_active_rounded,
            title: 'OTP status notifications',
            subtitle: 'Shows delivery and pairing alerts',
            granted: notifOk,
            requiredPermission: false,
          ),
          const SizedBox(height: 9),
          _PermissionRow(
            icon: Icons.wifi_tethering_rounded,
            title: 'Local network access',
            subtitle: state.relayMode
                ? 'Not needed while using the encrypted relay'
                : 'Needed for direct LAN pairing on Android 17; relay pairing does not need it',
            granted: localNetworkOk,
            requiredPermission: state.paired && !state.relayMode,
          ),
          if (!allOk) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _requestPermissions,
                    style: FilledButton.styleFrom(
                      backgroundColor: _teal.withValues(alpha: 0.16),
                      foregroundColor: _tealBright,
                      minimumSize: const Size(0, 42),
                    ),
                    icon: const Icon(Icons.verified_user_rounded, size: 17),
                    label: const Text(
                      'Allow permissions',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: MobileOtpBridge.openSettings,
                  style: TextButton.styleFrom(foregroundColor: _muted),
                  child: const Text('App settings'),
                ),
              ],
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 9),
              child: Row(
                children: [
                  Icon(Icons.verified_rounded, color: _green, size: 15),
                  SizedBox(width: 6),
                  Text(
                    'Permissions ready',
                    style: TextStyle(
                      color: _green,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPairCard() {
    final preview = _preview;
    final linkText = _linkController.text.trim();
    final canPair =
        preview?.ok == true && !_pairing && linkText.isNotEmpty;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionLabel(text: 'PAIR PHONE'),
          const SizedBox(height: 8),
          const Text(
            'Pair with the Lafanga extension',
            style: TextStyle(
              color: _ink,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Open Chrome → Lafanga popup → Live tab → Mobile Auto OTP → Pair phone, then scan the QR.',
            style: TextStyle(color: _muted, fontSize: 12.3, height: 1.45),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _pairing ? null : _scanQr,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
            label: const Text('Scan QR code'),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(child: Divider(color: _border, height: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'or paste pairing link',
                  style: TextStyle(
                    color: _muted.withValues(alpha: 0.85),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: _border, height: 1)),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _linkController,
            enabled: !_pairing,
            maxLines: 2,
            minLines: 1,
            style: const TextStyle(color: _ink, fontSize: 12.3),
            decoration: InputDecoration(
              hintText: 'lafanga://pair?url=http://192.168.x.x:4791&token=…',
              suffixIcon: IconButton(
                tooltip: 'Paste from clipboard',
                onPressed: _pairing ? null : _pasteFromClipboard,
                icon: const Icon(
                  Icons.content_paste_rounded,
                  color: _muted,
                  size: 18,
                ),
              ),
            ),
          ),
          if (_previewLoading)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _tealBright,
                    ),
                  ),
                  SizedBox(width: 7),
                  Text(
                    'Checking pairing link…',
                    style: TextStyle(color: _muted, fontSize: 11.5),
                  ),
                ],
              ),
            )
          else if (preview != null) ...[
            const SizedBox(height: 8),
            if (preview.ok)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: _teal.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _teal.withValues(alpha: 0.28)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoLine(
                      label: 'Bridge',
                      value: preview.relayMode
                          ? 'Encrypted relay'
                          : preview.serverUrl,
                    ),
                    if (preview.profileId.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      _InfoLine(label: 'Profile', value: preview.profileId),
                    ],
                  ],
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, color: _amber, size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      preview.error.isEmpty
                          ? 'Invalid pairing link.'
                          : preview.error,
                      style: const TextStyle(color: _amber, fontSize: 11.5),
                    ),
                  ),
                ],
              ),
          ],
          if (_pairError.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: _rose.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _rose.withValues(alpha: 0.35)),
              ),
              child: Text(
                _pairError,
                style: const TextStyle(
                  color: Color(0xFFFECDD3),
                  fontSize: 11.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: canPair ? () => _pairWithLink(linkText) : null,
            icon: _pairing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF79939E),
                    ),
                  )
                : const Icon(Icons.link_rounded, size: 19),
            label: Text(_pairing ? 'Pairing…' : 'Pair this phone'),
          ),
          const SizedBox(height: 7),
          const Text(
            'The pairing link contains a one-time code valid for 5 minutes. It is exchanged for a private key stored only on this phone.',
            style: TextStyle(color: Color(0xFF7E9BA8), fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildPairedHint() {
    return _Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: _teal.withValues(alpha: 0.13),
            ),
            child: const Icon(
              Icons.autorenew_rounded,
              color: _tealBright,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Keep this app installed and the PC bridge running. Incoming OTP SMS is forwarded only while the bridge is waiting for a login or payment code.',
              style: TextStyle(color: _muted, fontSize: 12, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHowItWorksCard() {
    const steps = [
      (
        Icons.qr_code_2_rounded,
        'Pair once',
        'Extension shows a one-time QR while both devices are on the same WiFi.',
      ),
      (
        Icons.sms_rounded,
        'SMS arrives on phone',
        'The app checks the bridge before sending anything, so unrelated SMS is ignored.',
      ),
      (
        Icons.verified_user_rounded,
        'OTP fills automatically',
        'IVAC login and bKash / Nagad / Rocket payment OTPs are submitted by the bridge. Codes are never stored or logged.',
      ),
    ];
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionLabel(text: 'HOW IT WORKS'),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: _teal.withValues(alpha: 0.11),
                    border: Border.all(color: _teal.withValues(alpha: 0.22)),
                  ),
                  child: Icon(steps[i].$1, color: _tealBright, size: 16),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        steps[i].$2,
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        steps[i].$3,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (i != steps.length - 1) const SizedBox(height: 11),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _amber.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _amber.withValues(alpha: 0.25)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, color: _amber, size: 15),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Use only on your own PC and private WiFi. If Windows Firewall asks, allow the bridge on Private networks.',
                    style: TextStyle(
                      color: Color(0xFFFDE68A),
                      fontSize: 11,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _otpPurposeLabel(OtpTraceEntry entry) {
    final purpose = entry.purpose?.toLowerCase();
    if (purpose == 'login') return 'Login OTP';
    if (purpose == 'payment') {
      final wallet = _walletLabel(entry.channel?.toLowerCase());
      return wallet == null ? 'Payment OTP' : '$wallet Payment OTP';
    }
    final channel = _walletLabel(entry.channel?.toLowerCase());
    if (channel != null) return '$channel SMS';
    return 'OTP SMS';
  }

  Widget _buildOtpTraceCard(MobileState state) {
    final entries = state.otpTrace.take(6).toList();
    return _Panel(
      glow: _teal.withValues(alpha: 0.08),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: _SectionLabel(text: 'OTP RECEIVED & FORWARDED'),
              ),
              TextButton(
                onPressed: _clearOtpTrace,
                style: TextButton.styleFrom(
                  foregroundColor: _muted,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Clear',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          for (var index = 0; index < entries.length; index++) ...[
            _buildOtpTraceEntry(entries[index], latest: index == 0),
            if (index != entries.length - 1)
              const Divider(color: _border, height: 20),
          ],
          const SizedBox(height: 4),
          const Text(
            'OTP codes are shown only in memory and are never saved or logged. They clear when the app restarts or the phone disconnects.',
            style: TextStyle(color: Color(0xFF6F8B98), fontSize: 10.5, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpTraceEntry(OtpTraceEntry entry, {required bool latest}) {
    final forwarded = entry.forwarded;
    final failed = entry.status == 'failed';
    final color = forwarded ? _green : (failed ? _rose : _amber);
    final statusText = forwarded ? 'FORWARDED' : (failed ? 'FAILED' : 'IGNORED');
    final sim = entry.simLabel.trim();
    final simLabel =
        sim.isEmpty || sim == 'SIM ?' ? 'SIM unknown' : sim;
    final code = entry.code.trim().isEmpty ? '-' : entry.code.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                latest ? 'Latest SMS on this phone' : 'Earlier SMS',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: color.withValues(alpha: 0.4)),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  color: color,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _formatTime(entry.at),
              style: const TextStyle(color: _muted, fontSize: 10.5),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          '${_otpPurposeLabel(entry)}  |  Received on $simLabel',
          style: const TextStyle(
            color: Color(0xFFC7E3EA),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _OtpCodeBox(
                label: 'RECEIVED',
                value: code,
                color: _tealBright,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Icon(
                forwarded ? Icons.arrow_forward_rounded : Icons.block_rounded,
                color: forwarded ? _green : color,
                size: 18,
              ),
            ),
            Expanded(
              child: _OtpCodeBox(
                label: 'FORWARDED',
                value: forwarded ? code : '--',
                color: forwarded ? _green : color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              forwarded
                  ? Icons.check_circle_rounded
                  : (failed
                      ? Icons.error_outline_rounded
                      : Icons.info_outline_rounded),
              color: color,
              size: 15,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                entry.detail.isEmpty
                    ? (forwarded ? 'Sent to PC bridge' : 'Not forwarded')
                    : entry.detail,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11.2,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActivityCard(MobileState state) {
    final logs = state.logs.take(8).toList();
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: _SectionLabel(text: 'RECENT ACTIVITY')),
              TextButton(
                onPressed: _clearLogs,
                style: TextButton.styleFrom(
                  foregroundColor: _muted,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Clear',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final log in logs) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    log.ok
                        ? Icons.check_circle_rounded
                        : Icons.error_outline_rounded,
                    color: log.ok ? _green : _amber,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      log.text,
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatTime(log.at),
                    style: const TextStyle(color: _muted, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          const Text(
            'OTP codes are never stored in this activity list.',
            style: TextStyle(color: Color(0xFF6F8B98), fontSize: 10.5),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime? at) {
    if (at == null) return '';
    final diff = DateTime.now().difference(at);
    if (diff.inSeconds < 10) return 'just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}';
  }
}

class _OtpCodeBox extends StatelessWidget {
  const _OtpCodeBox({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1C24),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          SelectableText(
            value,
            style: const TextStyle(
              color: _ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              fontFamily: 'monospace',
              letterSpacing: 2.2,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.glow});

  final Widget child;
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
        boxShadow: glow == null
            ? null
            : [
                BoxShadow(
                  color: glow!,
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      padding: const EdgeInsets.all(15),
      child: child,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: _tealBright,
        fontSize: 10.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.1,
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFF7E9BA8),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.5,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Color(0xFFC7E3EA),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.4,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.requiredPermission,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final bool requiredPermission;

  @override
  Widget build(BuildContext context) {
    final color = granted ? _green : (requiredPermission ? _amber : _muted);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: const TextStyle(color: _muted, fontSize: 11.2),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Text(
            granted ? 'Allowed' : (requiredPermission ? 'Needed' : 'Optional'),
            style: TextStyle(
              color: color,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }
}
