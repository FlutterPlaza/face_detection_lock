import 'package:camera/camera.dart';
import 'package:face_detection_lock/face_detection_lock.dart';
import 'package:flutter/material.dart';

/// Round live camera preview for a [FaceDetectionController].
class FacePreview extends StatelessWidget {
  const FacePreview({super.key, required this.controller, this.size = 200});

  final FaceDetectionController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    final camera = controller.activeCameraController;
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: camera == null
            ? const ColoredBox(
                color: Colors.black26,
                child: Center(child: CircularProgressIndicator()),
              )
            : FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: camera.value.previewSize?.height ?? size,
                  height: camera.value.previewSize?.width ?? size,
                  child: CameraPreview(camera),
                ),
              ),
      ),
    );
  }
}

/// Small text showing what the face detector is doing.
class DetectionDiagnostics extends StatelessWidget {
  const DetectionDiagnostics({super.key, required this.controller});

  final FaceDetectionController controller;

  @override
  Widget build(BuildContext context) {
    final error = controller.lastDetectionError;
    return Text(
      'Frames: ${controller.framesProcessed} · '
      'Faces: ${controller.lastFaceCount}'
      '${error == null ? '' : '\nError: $error'}',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

/// Asks for a 4–8 digit PIN. Returns null if cancelled.
Future<String?> askPin(
  BuildContext context, {
  required String title,
  bool confirm = false,
}) async {
  final first = await _pinDialog(context, title);
  if (first == null || !confirm) return first;
  if (!context.mounted) return null;
  final second = await _pinDialog(context, 'Confirm PIN');
  if (second != first) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PINs did not match')));
    }
    return null;
  }
  return first;
}

Future<String?> _pinDialog(BuildContext context, String title) {
  final text = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: text,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 8,
        decoration: const InputDecoration(hintText: '4-8 digits'),
        onSubmitted: (v) {
          if (RegExp(r'^\d{4,8}$').hasMatch(v)) Navigator.pop(context, v);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (RegExp(r'^\d{4,8}$').hasMatch(text.text)) {
              Navigator.pop(context, text.text);
            }
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
