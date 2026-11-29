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
  int _progress = 0;
  int _total = 15;
  String? _error;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listen();
    FaceEngine.startEnroll();
  }

  void _listen() {
    _sub ??= FaceEngine.frames().listen(_onFrame);
  }

  void _onFrame(EngineFrame f) {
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
              EnginePreview(
                image: f?.preview,
                size: 240,
                ring: f != null && f.faces == 1 ? Colors.green : Colors.grey,
              ),
              const SizedBox(height: 24),
              LinearProgressIndicator(value: _progress / _total),
              const SizedBox(height: 8),
              Text('$hint\n$_progress / $_total', textAlign: TextAlign.center),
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
