import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'mobile_bridge.dart';

/// Normalizes text returned by the QR scanner. Some scanners percent-encode
/// the whole payload, so decode it before looking for the pairing scheme.
String normalizeScannedPairingLink(String value) {
  final trimmed = value.trim();
  if (trimmed.toLowerCase().startsWith('lafanga%3a')) {
    try {
      return Uri.decodeComponent(trimmed);
    } catch (_) {
      return trimmed;
    }
  }
  return trimmed;
}

/// True when scanned text looks like a Lafanga pairing link.
bool isLafangaPairingLink(String value) {
  return normalizeScannedPairingLink(value)
      .toLowerCase()
      .contains('lafanga://pair');
}

/// Full-screen QR scanner for the pairing link shown in the Lafanga popup.
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  static Future<String?> open(BuildContext context) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScannerPage()),
    );
  }

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
  );
  bool _handled = false;
  bool _torchOn = false;
  bool _restarting = false;
  String? _notice;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noticeTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _handled) return;
    // Returning from Android Settings after granting camera permission should
    // restart the preview automatically.
    if (_controller.value.error != null) {
      unawaited(_restartCamera());
    }
  }

  Future<void> _restartCamera() async {
    if (_restarting || _handled) return;
    _restarting = true;
    try {
      try {
        await _controller.stop();
      } catch (_) {
        // The controller may not have started successfully yet.
      }
      await _controller.start();
      if (!mounted) return;
      setState(() => _notice = null);
    } catch (_) {
      // The errorBuilder widget shows the actionable error state.
    } finally {
      _restarting = false;
    }
  }

  void _showNotice(String message) {
    _noticeTimer?.cancel();
    if (mounted) {
      setState(() => _notice = message);
    }
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _notice = null);
      }
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;
      if (!isLafangaPairingLink(raw)) {
        _showNotice(
          'This is not a Lafanga pairing QR. Show the QR from the extension popup.',
        );
        continue;
      }
      final link = normalizeScannedPairingLink(raw);
      _handled = true;
      Navigator.of(context).pop(link);
      return;
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (!mounted) return;
      setState(() => _torchOn = !_torchOn);
    } catch (_) {
      // Some devices/cameras have no torch; ignore.
    }
  }

  void _openSettings() {
    unawaited(MobileOtpBridge.openSettings());
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan pairing QR'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            placeholderBuilder: (context) => const _ScannerPlaceholder(),
            errorBuilder: (context, error) => _ScannerError(
              error: error,
              onOpenSettings: _openSettings,
              onRetry: _restartCamera,
            ),
          ),
          const _ScannerOverlay(),
          if (notice != null)
            Positioned(
              left: 18,
              right: 18,
              top: 14,
              child: _ScannerNotice(message: notice),
            ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 28,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Scan the QR shown in the Lafanga extension popup.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Phone and PC must be on the same WiFi network. If the camera cannot open, paste the pairing link on the previous screen instead.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12.2,
                    shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _toggleTorch,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                    backgroundColor: Colors.black38,
                  ),
                  icon: Icon(
                    _torchOn
                        ? Icons.flashlight_off_rounded
                        : Icons.flashlight_on_rounded,
                    size: 18,
                  ),
                  label: Text(_torchOn ? 'Torch off' : 'Torch on'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerPlaceholder extends StatelessWidget {
  const _ScannerPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF2DD4BF), strokeWidth: 2.5),
            SizedBox(height: 12),
            Text(
              'Starting camera…',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScannerError extends StatelessWidget {
  const _ScannerError({
    required this.error,
    required this.onOpenSettings,
    required this.onRetry,
  });

  final MobileScannerException error;
  final VoidCallback onOpenSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final denied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    final title = denied ? 'Camera permission needed' : 'Could not open camera';
    final detail = denied
        ? 'Allow Camera access for Lafanga Auto OTP in Android Settings, then come back and tap Try again. You can also paste the pairing link on the previous screen.'
        : '${error.errorCode.message}${error.errorDetails?.message == null ? '' : '\n${error.errorDetails!.message}'}';
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 140),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_rounded,
                color: Colors.white70,
                size: 46,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              if (denied) ...[
                FilledButton.icon(
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.settings_rounded, size: 18),
                  label: const Text('Open app settings'),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannerNotice extends StatelessWidget {
  const _ScannerNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xE61B3B47),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x662DD4BF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFF2DD4BF),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 250,
          height: 250,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF2DD4BF), width: 3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x662DD4BF),
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
