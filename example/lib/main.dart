import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'home_page.dart';
import 'lock_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // The native LockActivity starts Flutter with a "/lock?pkg=..." route.
  final route = Uri.parse(PlatformDispatcher.instance.defaultRouteName);
  final Widget home = route.path == '/lock'
      ? LockPage(
          targetPackage: route.queryParameters['pkg'] ?? '',
          targetLabel: route.queryParameters['label'] ?? 'This app',
          deviceMode: route.queryParameters['device'] == '1',
        )
      : const HomePage();

  runApp(FaceLockApp(home: home));
}

class FaceLockApp extends StatelessWidget {
  const FaceLockApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Face Lock',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: home,
    );
  }
}
