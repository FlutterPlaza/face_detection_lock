import 'dart:async';

import 'package:flutter/material.dart';

import 'system.dart';
import 'widgets.dart';

/// Full-screen owner check shown over a locked app.
///
/// In [testMode] it stays open and shows the live match score instead.
class LockPage extends StatefulWidget {
  const LockPage({
    super.key,
    required this.targetPackage,
    required this.targetLabel,
    this.testMode = false,
    this.deviceMode = false,
  });

  final String targetPackage;
  final String targetLabel;
  final bool testMode;

  /// Acting as the phone's lock screen: cannot be closed.
  final bool deviceMode;

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> with WidgetsBindingObserver {
  /// Consecutive owner frames needed to unlock (avoids a lucky single frame).
  static const _framesToUnlock = 2;

  StreamSubscription<EngineFrame>? _sub;
  EngineFrame? _last;
  String? _cameraProblem;
  Timer? _noFrameTimer;
  int _ownerStreak = 0;
  bool _hasPin = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _begin();
    PinStore.hasPin().then((v) {
      if (mounted) setState(() => _hasPin = v);
    });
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
    if (f.enrollDone != null) return;
    setState(() => _last = f);
    _ownerStreak = f.owner ? _ownerStreak + 1 : 0;
    if (!widget.testMode && _ownerStreak >= _framesToUnlock) _unlock();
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

  Future<void> _unlock() async {
    if (_done) return;
    _done = true;
    await _sub?.cancel();
    _sub = null;
    if (widget.testMode) {
      if (mounted) Navigator.of(context).pop();
    } else if (widget.deviceMode) {
      await LockSystem.unlockedDevice();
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
    if (widget.deviceMode) return; // the phone stays locked
    if (widget.testMode) {
      Navigator.of(context).pop();
    } else {
      LockSystem.goHome();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noFrameTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _last;
    final String message;
    final Color color;
    if (f == null) {
      message = 'Starting camera...';
      color = Colors.white70;
    } else if (f.error != null) {
      message = 'Error: ${f.error}';
      color = Colors.orangeAccent;
    } else if (f.faces == 0) {
      message = 'Look at the camera';
      color = Colors.white70;
    } else if (f.owner) {
      message = widget.testMode ? 'Owner recognized' : 'Unlocking...';
      color = Colors.greenAccent;
    } else {
      message = 'Not the owner';
      color = Colors.redAccent;
    }
    final score = f == null || f.faces == 0
        ? ''
        : 'Match: ${(f.similarity * 100).round()}%  ·  Faces: ${f.faces}';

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
            child: Column(
              children: [
                if (widget.deviceMode)
                  const _Clock()
                else
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(
                      onPressed: _leave,
                      icon: const Icon(Icons.close, color: Colors.white70),
                    ),
                  ),
                const Spacer(),
                Icon(
                  widget.testMode ? Icons.face : Icons.lock_outline,
                  color: Colors.white,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.testMode
                      ? 'Recognition test'
                      : widget.deviceMode
                          ? 'Phone locked'
                          : '${widget.targetLabel} is locked',
                  style: const TextStyle(color: Colors.white, fontSize: 22),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                if (_cameraProblem != null)
                  CameraProblem(
                    message: _cameraProblem!,
                    onRetry: _retry,
                    dark: true,
                  )
                else ...[
                  EnginePreview(
                    image: f?.preview,
                    size: 240,
                    ring: f == null || f.faces == 0
                        ? Colors.white24
                        : f.owner
                            ? Colors.green
                            : Colors.red,
                  ),
                  const SizedBox(height: 24),
                  Text(message, style: TextStyle(color: color, fontSize: 18)),
                  const SizedBox(height: 8),
                  Text(score, style: const TextStyle(color: Colors.white38)),
                ],
                const Spacer(),
                if (_hasPin && !widget.testMode)
                  TextButton.icon(
                    onPressed: _usePin,
                    icon: const Icon(Icons.dialpad),
                    label: const Text('Use backup PIN'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Big clock for the face screen lock.
class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
    final m = _now.minute.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Text(
        '$h:$m',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 64,
          fontWeight: FontWeight.w300,
        ),
      ),
    );
  }
}
