import 'package:face_detection_lock/face_detection_lock.dart';
import 'package:flutter/material.dart';

import 'system.dart';
import 'widgets.dart';

/// Full-screen face check shown over a locked app.
///
/// In [testMode] it just pops when verified instead of unlocking an app.
class LockPage extends StatefulWidget {
  const LockPage({
    super.key,
    required this.targetPackage,
    required this.targetLabel,
    this.testMode = false,
  });

  final String targetPackage;
  final String targetLabel;
  final bool testMode;

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> with WidgetsBindingObserver {
  late final FaceDetectionController _controller;
  bool _hasPin = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = FaceDetectionController(
      verificationProvider: faceProvider,
      detectionInterval: const Duration(milliseconds: 300),
      lockDelay: Duration.zero,
    )..initializeCamera();
    _controller.addListener(_onState);
    PinStore.hasPin().then((v) {
      if (mounted) setState(() => _hasPin = v);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.resume();
    } else if (state == AppLifecycleState.paused) {
      _controller.pause();
    }
  }

  void _onState() {
    if (_controller.state is FaceDetectionSuccess) _unlock();
  }

  Future<void> _unlock() async {
    if (_done) return;
    _done = true;
    await _controller.close();
    if (widget.testMode) {
      if (mounted) Navigator.of(context).pop(true);
    } else {
      await LockSystem.unlocked(widget.targetPackage);
    }
  }

  Future<void> _usePin() async {
    final pin = await askPin(context, title: 'Enter backup PIN');
    if (pin == null) return;
    if (await PinStore.check(pin)) {
      await _unlock();
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Wrong PIN')));
    }
  }

  void _leave() {
    if (widget.testMode) {
      Navigator.of(context).pop(false);
    } else {
      LockSystem.goHome();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onState);
    if (!_done) _controller.close();
    super.dispose();
  }

  String _message(FaceDetectionState state) => switch (state) {
        FaceDetectionInitial() => 'Starting camera...',
        FaceDetectionSuccess() => 'Unlocked',
        FaceDetectionNoFace() => 'Look at the camera',
        FaceDetectionUnverified() => 'Face not recognized',
        FaceDetectionTooManyFaces() => 'Only one face, please',
        FaceDetectionPaused() => 'Paused',
        FaceDetectionPermissionDenied() => 'Camera permission denied',
        FaceDetectionNoCameraOnDevice() => 'No front camera',
        FaceDetectionInitializationFailed(message: final m) => 'Error: $m',
      };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF101418),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                final state = _controller.state;
                final failed = state is FaceDetectionUnverified;
                return Column(
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: IconButton(
                        onPressed: _leave,
                        icon: const Icon(Icons.close, color: Colors.white70),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      failed ? Icons.lock : Icons.lock_outline,
                      color: failed ? Colors.redAccent : Colors.white,
                      size: 40,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${widget.targetLabel} is locked',
                      style: const TextStyle(color: Colors.white, fontSize: 22),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    FacePreview(controller: _controller, size: 240),
                    const SizedBox(height: 24),
                    Text(
                      _message(state),
                      style: TextStyle(
                        color: failed ? Colors.redAccent : Colors.white70,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DefaultTextStyle.merge(
                      style: const TextStyle(color: Colors.white38),
                      child: DetectionDiagnostics(controller: _controller),
                    ),
                    const Spacer(),
                    if (_hasPin)
                      TextButton.icon(
                        onPressed: _usePin,
                        icon: const Icon(Icons.dialpad),
                        label: const Text('Use backup PIN'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
