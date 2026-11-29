import 'dart:async';
import 'dart:developer';

import 'package:camera/camera.dart';
import 'package:face_detection_lock/face_detection_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    return MaterialApp(
      title: 'Face Lock',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const DemoSelector(),
    );
  }
}

// ---------------------------------------------------------------------------
// Demo selector — three modes
// ---------------------------------------------------------------------------

enum DemoMode { basic, verification, advanced }

class DemoSelector extends StatefulWidget {
  const DemoSelector({super.key});

  @override
  State<DemoSelector> createState() => _DemoSelectorState();
}

class _DemoSelectorState extends State<DemoSelector> {
  DemoMode _mode = DemoMode.basic;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: switch (_mode) {
        DemoMode.basic => const _BasicDemo(),
        DemoMode.verification => const _VerificationDemo(),
        DemoMode.advanced => const _AdvancedDemo(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _mode.index,
        onDestinationSelected: (i) => setState(() {
          _mode = DemoMode.values[i];
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.face),
            label: 'Basic',
          ),
          NavigationDestination(
            icon: Icon(Icons.verified_user),
            label: 'Verification',
          ),
          NavigationDestination(
            icon: Icon(Icons.cloud),
            label: 'Advanced',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Basic — any face unlocks (simplest usage)
// ---------------------------------------------------------------------------

class _BasicDemo extends StatelessWidget {
  const _BasicDemo();

  @override
  Widget build(BuildContext context) {
    return const FaceDetectionLock(
      body: _UnlockedContent(title: 'Basic Mode'),
      enableHapticFeedback: true,
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Verification — local on-device face verification
// ---------------------------------------------------------------------------

/// Shared provider: templates are persisted encrypted on the device.
final _verificationProvider = LocalFaceVerificationProvider(
  store: SecureTemplateStore(),
);

class _VerificationDemo extends StatefulWidget {
  const _VerificationDemo();

  @override
  State<_VerificationDemo> createState() => _VerificationDemoState();
}

class _VerificationDemoState extends State<_VerificationDemo> {
  bool? _hasTemplates;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final templates = await _verificationProvider.listTemplates();
    if (mounted) setState(() => _hasTemplates = templates.isNotEmpty);
  }

  Future<void> _reset() async {
    await _verificationProvider.clearAll();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final hasTemplates = _hasTemplates;
    if (hasTemplates == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!hasTemplates) {
      return _EnrollView(onEnrolled: _refresh);
    }
    return FaceDetectionLock(
      verificationProvider: _verificationProvider,
      unverifiedScreen: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.person_off, size: 64, color: Colors.red),
            SizedBox(height: 16),
            Text(
              'Face not recognized',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ],
        ),
      ),
      body: _UnlockedContent(
        title: 'Verification Mode',
        action: OutlinedButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Remove enrolled face'),
        ),
      ),
      enableHapticFeedback: true,
    );
  }
}

/// Collects face samples from the camera and enrolls them as the owner.
class _EnrollView extends StatefulWidget {
  const _EnrollView({required this.onEnrolled});

  final VoidCallback onEnrolled;

  @override
  State<_EnrollView> createState() => _EnrollViewState();
}

class _EnrollViewState extends State<_EnrollView> {
  static const _requiredSamples = 10;

  FaceDetectionController? _controller;
  final List<Face> _samples = [];
  int _lastFaceCount = 0;
  Timer? _ticker;
  String? _error;
  bool _saving = false;

  void _start() {
    _samples.clear();
    setState(() => _error = null);
    _controller = FaceDetectionController(
      // Passing the provider enables contour detection, which
      // enrollment needs.
      verificationProvider: _verificationProvider,
      detectionInterval: const Duration(milliseconds: 400),
      // Contours need a reasonably large face in the frame.
      resolution: ResolutionPreset.medium,
      onFaceSnapshot: _onFaces,
    )..initializeCamera();
    // Refresh the on-screen diagnostics regularly.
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
      await _verificationProvider.enroll('Owner', List.of(_samples));
      await _stop();
      widget.onEnrolled();
    } catch (e) {
      await _stop();
      setState(() => _error = '$e');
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.face_retouching_natural, size: 72),
            const SizedBox(height: 16),
            Text(
              'Enroll your face',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Only an enrolled face will unlock Verification mode. '
              'Hold the phone in front of you in good lighting.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (controller == null)
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.camera_front),
                label: const Text('Start enrollment'),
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
                  final camera = controller.activeCameraController;
                  final hint = _saving
                      ? 'Saving...'
                      : camera == null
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
                      SizedBox(
                        width: 200,
                        height: 200,
                        child: ClipOval(
                          child: camera == null
                              ? const ColoredBox(
                                  color: Colors.black12,
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              : FittedBox(
                                  fit: BoxFit.cover,
                                  child: SizedBox(
                                    width:
                                        camera.value.previewSize?.height ?? 200,
                                    height:
                                        camera.value.previewSize?.width ?? 200,
                                    child: CameraPreview(camera),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      LinearProgressIndicator(
                        value: _samples.length / _requiredSamples,
                      ),
                      const SizedBox(height: 8),
                      Text('$hint  (${_samples.length}/$_requiredSamples)'),
                      const SizedBox(height: 8),
                      Text(
                        'Frames: ${controller.framesProcessed} · '
                        'Faces: ${controller.lastFaceCount}'
                        '${controller.lastDetectionError == null ? '' : '\nError: ${controller.lastDetectionError}'}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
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
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Advanced — controller managed above, with fallback provider
// ---------------------------------------------------------------------------

class _AdvancedDemo extends StatefulWidget {
  const _AdvancedDemo();

  @override
  State<_AdvancedDemo> createState() => _AdvancedDemoState();
}

class _AdvancedDemoState extends State<_AdvancedDemo> {
  // Created once and closed on dispose so the camera is released when
  // switching tabs.
  late final FaceDetectionController _controller = FaceDetectionController(
    onFaceSnapshot: (faces) {
      log('Detected ${faces.length} face(s)');
    },
    detectionInterval: const Duration(milliseconds: 500),
    lockDelay: const Duration(seconds: 1),
    minFaceSize: 0.2,
    // Example: fallback provider (cloud -> local).
    // verificationProvider: FallbackVerificationProvider(
    //   primary: FaceGateCloudProvider(
    //     baseUrl: 'https://api.facegate.example.com',
    //     apiKey: 'your-api-key',
    //   ),
    //   fallback: LocalFaceVerificationProvider(),
    // ),
  )..initializeCamera();

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FaceDetectionProvider(
      controller: _controller,
      child: const FaceDetectionLock(
        isControllerProvidedAbove: true,
        body: _UnlockedContent(title: 'Advanced Mode'),
        transitionDuration: Duration(milliseconds: 400),
        enableHapticFeedback: true,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared unlocked content
// ---------------------------------------------------------------------------

class _UnlockedContent extends StatelessWidget {
  const _UnlockedContent({required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_open, size: 64, color: Colors.green),
          const SizedBox(height: 16),
          Text(
            title,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const Text('Screen is unlocked!'),
          if (action != null) ...[const SizedBox(height: 24), action!],
        ],
      ),
    );
  }
}
