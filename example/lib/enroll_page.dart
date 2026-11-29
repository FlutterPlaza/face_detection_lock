import 'dart:async';

import 'package:flutter/material.dart';

import 'system.dart';
import 'widgets.dart';

/// Registers the owner's face. Pops `true` when done.
class EnrollPage extends StatefulWidget {
  const EnrollPage({super.key});

  @override
  State<EnrollPage> createState() => _EnrollPageState();
}

class _EnrollPageState extends State<EnrollPage> with WidgetsBindingObserver {
  StreamSubscription<EngineFrame>? _sub;
  EngineFrame? _last;
  String? _cameraProblem;
  Timer? _noFrameTimer;
  int _progress = 0;
  int _total = 15;
  String? _error;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _begin();
  }

  Future<void> _begin() async {
    setState(() => _cameraProblem = null);
    if (!await FaceEngine.ensureCamera()) {
      if (mounted) {
        setState(() => _cameraProblem =
            'Camera permission is needed. Tap "App settings" > Permissions '
                '> Camera > Allow, then "Try again".');
      }
      return;
    }
    _listen();
    await FaceEngine.startEnroll();
  }

  void _listen() {
    _sub ??= FaceEngine.frames().listen(_onFrame);
    _watchForFrames();
  }

  void _onFrame(EngineFrame f) {
    _noFrameTimer?.cancel();
    if (f.enrollDone == null &&
        f.error != null &&
        f.preview == null &&
        f.faces == 0) {
      setState(() => _cameraProblem = f.error);
      return;
    }
    if (_cameraProblem != null) setState(() => _cameraProblem = null);
    if (f.enrollDone != null) {
      if (f.enrollDone == true) {
        _done = true;
        Navigator.of(context).pop(true);
      } else {
        setState(() => _error = f.error ?? 'Enrollment failed');
      }
      return;
    }
    setState(() {
      _last = f;
      if (f.enrollProgress >= 0) _progress = f.enrollProgress;
      if (f.enrollTotal > 0) _total = f.enrollTotal;
      if (f.error != null) _error = f.error;
    });
  }

  /// If no frame arrives for a while, tell the user instead of spinning.
  void _watchForFrames() {
    _noFrameTimer?.cancel();
    _noFrameTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _last == null) {
        setState(() => _cameraProblem =
            'The camera is not responding. Close other apps that use the '
                'camera, check the camera permission, then try again.');
      }
    });
  }

  void _retry() {
    _sub?.cancel();
    _sub = null;
    _last = null;
    _begin();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _listen();
    } else if (state == AppLifecycleState.paused) {
      _sub?.cancel();
      _sub = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noFrameTimer?.cancel();
    if (!_done) FaceEngine.cancelEnroll();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _last;
    final hint = f == null
        ? 'Starting camera...'
        : f.faces == 0
            ? 'No face found - look at the camera'
            : f.faces > 1
                ? 'Only your face, please'
                : 'Good - slowly turn your head a little left and right';
    return Scaffold(
      appBar: AppBar(title: const Text('Register your face')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Only you should be in front of the camera. Hold the phone '
                'the way you normally use it, in good light.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (_cameraProblem != null)
                CameraProblem(message: _cameraProblem!, onRetry: _retry)
              else ...[
                EnginePreview(
                  image: f?.preview,
                  size: 240,
                  ring: f != null && f.faces == 1 ? Colors.green : Colors.grey,
                ),
                const SizedBox(height: 24),
                LinearProgressIndicator(value: _progress / _total),
                const SizedBox(height: 8),
                Text('$hint\n$_progress / $_total',
                    textAlign: TextAlign.center),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
