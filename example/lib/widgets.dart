import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Round live preview from the native face engine.
class EnginePreview extends StatelessWidget {
  const EnginePreview(
      {super.key, required this.image, this.size = 220, this.ring});

  final Uint8List? image;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final img = image;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ring ?? Colors.transparent,
      ),
      child: ClipOval(
        child: img == null
            ? const ColoredBox(
                color: Colors.black26,
                child: Center(child: CircularProgressIndicator()),
              )
            : Image.memory(img, fit: BoxFit.cover, gaplessPlayback: true),
      ),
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
