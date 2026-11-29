import 'dart:async';

import 'package:camera/camera.dart';
import 'package:face_detection_lock/face_detection_lock.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'system.dart';
import 'widgets.dart';

/// Collects face samples from the camera and enrolls them as the owner.
/// Pops `true` when enrollment succeeds.
class EnrollPage extends StatefulWidget {
  const EnrollPage({super.key});

  @override
  State<EnrollPage> createState() => _EnrollPageState();
}

class _EnrollPageState extends State<EnrollPage> {
  static const _requiredSamples = 10;

  FaceDetectionController? _controller;
  final List<Face> _samples = [];
  int _lastFaceCount = 0;
  Timer? _ticker;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _samples.clear();
    _error = null;
    _controller = FaceDetectionController(
      // Passing the provider enables contour detection, which
      // enrollment needs.
      verificationProvider: faceProvider,
      detectionInterval: const Duration(milliseconds: 400),
      resolution: ResolutionPreset.medium,
      onFaceSnapshot: _onFaces,
    )..initializeCamera();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
    setState(() {});
  }

  void _onFaces(List<Face> faces) {
    _lastFaceCount = faces.length;
    if (_saving || faces.length != 1 || _samples.length >= _requiredSamples) {
      return;
    }
    setState(() => _samples.add(faces.first));
    if (_samples.length >= _requiredSamples) _finish();
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    try {
      await faceProvider.clearAll();
      await faceProvider.enroll('Owner', List.of(_samples));
      await LockSystem.setHasFace(true);
      await _stop();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      await _stop();
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    final c = _controller;
    _controller = null;
    await c?.close();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Enroll your face')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Hold the phone in front of you at arm\'s length, in good '
                'light, and look straight at the camera.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (controller == null)
                FilledButton.icon(
                  onPressed: _start,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                )
              else
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) {
                    final state = controller.state;
                    if (state is FaceDetectionPermissionDenied) {
                      return const Text('Camera permission denied.');
                    }
                    if (state is FaceDetectionNoCameraOnDevice) {
                      return const Text('No front camera found.');
                    }
                    if (state is FaceDetectionInitializationFailed) {
                      return Text('Camera error: ${state.message}');
                    }
                    final hint = _saving
                        ? 'Saving...'
                        : controller.activeCameraController == null
                            ? 'Starting camera...'
                            : controller.framesProcessed == 0
                                ? 'Detecting...'
                                : _lastFaceCount > 1
                                    ? 'Only one face, please'
                                    : controller.lastFaceCount == 0
                                        ? 'No face found - face the camera'
                                        : 'Good, keep looking at the camera';
                    return Column(
                      children: [
                        FacePreview(controller: controller, size: 220),
                        const SizedBox(height: 16),
                        LinearProgressIndicator(
                          value: _samples.length / _requiredSamples,
                        ),
                        const SizedBox(height: 8),
                        Text('$hint  (${_samples.length}/$_requiredSamples)'),
                        const SizedBox(height: 8),
                        DetectionDiagnostics(controller: controller),
                      ],
                    );
                  },
                ),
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
