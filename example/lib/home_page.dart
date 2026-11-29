import 'package:flutter/material.dart';

import 'apps_page.dart';
import 'enroll_page.dart';
import 'lock_page.dart';
import 'system.dart';
import 'widgets.dart';

/// Dashboard: face, backup PIN, app lock, guard mode and phone lock.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  SystemStatus? _status;
  bool _hasFace = false;
  bool _hasPin = false;
  int _guardTimeout = 5;
  bool _guardMulti = true;
  double _threshold = 0.5;
  bool _pickupWake = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Android settings: re-read what was granted.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final hasPin = await PinStore.hasPin();
    await LockSystem.setHasPin(hasPin);
    final status = await LockSystem.status();
    if (!mounted) return;
    setState(() {
      _hasFace = status.hasFace;
      _threshold = status.threshold;
      _pickupWake = status.pickupWake;
      _hasPin = hasPin;
      _status = status;
      _guardTimeout = status.guardTimeout;
      _guardMulti = status.guardMulti;
    });
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _enroll() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const EnrollPage()),
    );
    if (ok == true) _snack('Face registered');
    await _refresh();
  }

  Future<void> _removeFace() async {
    if (_status?.guardRunning ?? false) await LockSystem.stopGuard();
    await FaceEngine.clearFace();
    await _refresh();
  }

  Future<void> _testFace() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const LockPage(
          targetPackage: '',
          targetLabel: 'Test',
          testMode: true,
        ),
      ),
    );
  }

  Future<void> _setPin() async {
    final pin = await askPin(context, title: 'New backup PIN', confirm: true);
    if (pin == null) return;
    await PinStore.set(pin);
    _snack('Backup PIN saved');
    await _refresh();
  }

  Future<void> _removePin() async {
    await PinStore.clear();
    await _refresh();
  }

  Future<void> _toggleAppLock(bool on) async {
    if (on && !_hasFace && !_hasPin) {
      _snack('Enroll your face or set a backup PIN first');
      return;
    }
    await LockSystem.setAppLockEnabled(on);
    if (on && !(_status?.accessibility ?? false)) _showAccessibilityHelp();
    await _refresh();
  }

  Future<void> _chooseApps() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AppsPage(initial: _status?.lockedApps ?? {}),
      ),
    );
    await _refresh();
  }

  void _showAccessibilityHelp() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on Face Lock service'),
        content: const Text(
          '1. Tap "Open settings".\n'
          '2. Find "Face Lock - App Lock" (it may be under "Installed apps" '
          'or "Downloaded apps") and turn it on.\n\n'
          'If it is greyed out ("Restricted setting"): tap "App info", then '
          'the ⋮ menu at the top right, choose "Allow restricted settings", '
          'and try again.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              LockSystem.openAppInfo();
            },
            child: const Text('App info'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              LockSystem.openAccessibilitySettings();
            },
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleGuard(bool on) async {
    final status = _status;
    if (status == null) return;
    if (on) {
      if (!_hasFace) {
        _snack('Register your face first');
        return;
      }
      if (!status.canLockPhone) {
        _snack('Turn on Device admin or the Face Lock service first');
        return;
      }
      await LockSystem.setGuardSettings(_guardTimeout, _guardMulti);
      final started = await LockSystem.startGuard();
      if (!started) _snack('Allow camera access, then turn Guard on again');
    } else {
      await LockSystem.stopGuard();
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _refresh();
  }

  Future<void> _toggleFaceScreenLock(bool on) async {
    final s = _status;
    if (s == null) return;
    if (on) {
      if (!_hasFace || !_hasPin) {
        _snack('Register your face AND set a backup PIN first');
        return;
      }
      if (!s.accessibility) {
        _showAccessibilityHelp();
        return;
      }
      if (!await FaceEngine.ensureCamera()) {
        _snack('Camera permission is needed');
        return;
      }
    }
    await LockSystem.setFaceScreenLock(on, _pickupWake);
    await _refresh();
  }

  Future<void> _saveGuardSettings() =>
      LockSystem.setGuardSettings(_guardTimeout, _guardMulti);

  Future<void> _lockNow() async {
    final ok = await LockSystem.lockNow();
    if (!ok) _snack('Turn on Device admin or the Face Lock service first');
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Face Lock'),
        actions: [
          IconButton(
            tooltip: 'Lock phone now',
            onPressed: _lockNow,
            icon: const Icon(Icons.screen_lock_portrait),
          ),
        ],
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _Section(
                    icon: Icons.face,
                    title: 'Owner face',
                    ok: _hasFace,
                    status: _hasFace ? 'Registered' : 'Not registered',
                    children: [
                      const Text(
                        'Only this face unlocks your apps and keeps the '
                        'phone unlocked in Guard mode.',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _enroll,
                            icon: const Icon(Icons.face_retouching_natural),
                            label: Text(
                              _hasFace ? 'Register again' : 'Register face',
                            ),
                          ),
                          if (_hasFace)
                            OutlinedButton(
                              onPressed: _testFace,
                              child: const Text('Test recognition'),
                            ),
                          if (_hasFace)
                            TextButton(
                              onPressed: _removeFace,
                              child: const Text('Remove'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (_hasFace)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recognition strictness: '
                              '${(_threshold * 100).round()}%',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            Slider(
                              min: 0.3,
                              max: 0.8,
                              divisions: 10,
                              value: _threshold.clamp(0.3, 0.8),
                              label: '${(_threshold * 100).round()}%',
                              onChanged: (v) => setState(() => _threshold = v),
                              onChangeEnd: FaceEngine.setThreshold,
                            ),
                            const Text(
                              'Higher = harder for others to pass, but you '
                              'may need better light. Use "Test recognition" '
                              'to see your match score; set this a bit below '
                              'it.',
                            ),
                          ],
                        ),
                      ),
                    ),
                  _Section(
                    icon: Icons.dialpad,
                    title: 'Backup PIN',
                    ok: _hasPin,
                    status: _hasPin ? 'Set' : 'Not set (recommended)',
                    children: [
                      const Text(
                        'Used when your face is not recognized, so you '
                        'never get locked out.',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonal(
                            onPressed: _setPin,
                            child: Text(_hasPin ? 'Change PIN' : 'Set PIN'),
                          ),
                          if (_hasPin)
                            TextButton(
                              onPressed: _removePin,
                              child: const Text('Remove'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  _Section(
                    icon: Icons.apps,
                    title: 'App Lock',
                    ok: s.appLockEnabled && s.accessibility,
                    status: !s.appLockEnabled
                        ? 'Off'
                        : s.accessibility
                            ? 'On · ${s.lockedApps.length} apps'
                            : 'Service not enabled',
                    children: [
                      const Text(
                        'Ask for your face before opening the apps you '
                        'choose. Tip: also lock "Settings" so nobody can '
                        'turn Face Lock off.',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable App Lock'),
                        value: s.appLockEnabled,
                        onChanged: _toggleAppLock,
                      ),
                      _PermissionRow(
                        label: 'Face Lock service (Accessibility)',
                        granted: s.accessibility,
                        onFix: _showAccessibilityHelp,
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _chooseApps,
                        icon: const Icon(Icons.checklist),
                        label: Text('Choose apps (${s.lockedApps.length})'),
                      ),
                    ],
                  ),
                  _Section(
                    icon: Icons.phonelink_lock,
                    title: 'Face Screen Lock',
                    ok: s.faceScreenLock && s.accessibility,
                    status: !s.faceScreenLock
                        ? 'Off'
                        : s.accessibility
                            ? 'On'
                            : 'Service not enabled',
                    children: [
                      const Text(
                        'Face Lock becomes your lock screen. When the screen '
                        'turns on or you pick up the phone, the camera looks '
                        'for your face and opens the phone. Anyone else is '
                        'blocked (calls and alarms still work). Backup PIN '
                        'opens it if your face is not recognized.',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Unlock phone with my face'),
                        value: s.faceScreenLock,
                        onChanged: _toggleFaceScreenLock,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Wake when picked up'),
                        subtitle: const Text('Turns the screen on by itself'),
                        value: _pickupWake,
                        onChanged: (v) async {
                          setState(() => _pickupWake = v);
                          await LockSystem.setFaceScreenLock(
                            s.faceScreenLock,
                            v,
                          );
                        },
                      ),
                      if (s.faceScreenLock && s.systemLockSecure) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Your phone still has its own PIN/pattern lock, so '
                          'Android will ask for it after your face is '
                          'recognized. For automatic unlock, set Screen lock '
                          'to "None" or "Swipe".',
                          style: TextStyle(color: Colors.orange),
                        ),
                        const TextButton(
                          onPressed: LockSystem.openSecuritySettings,
                          child: Text('Open screen lock settings'),
                        ),
                      ],
                    ],
                  ),
                  _Section(
                    icon: Icons.shield,
                    title: 'Guard mode',
                    ok: s.guardRunning,
                    status: s.guardRunning ? 'Watching' : 'Off',
                    children: [
                      const Text(
                        'While the phone is unlocked, the front camera checks '
                        'that YOU are using it. If your face leaves the '
                        'camera, or someone else is using the phone, it '
                        'locks. Uses more battery.',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Guard mode'),
                        value: s.guardRunning,
                        onChanged: _toggleGuard,
                      ),
                      Text('Lock $_guardTimeout s after your face leaves'),
                      Slider(
                        min: 2,
                        max: 30,
                        divisions: 28,
                        value: _guardTimeout.toDouble().clamp(2, 30),
                        label: '$_guardTimeout s',
                        onChanged: (v) =>
                            setState(() => _guardTimeout = v.round()),
                        onChangeEnd: (_) => _saveGuardSettings(),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title:
                            const Text('Also lock if someone looks with you'),
                        value: _guardMulti,
                        onChanged: (v) {
                          setState(() => _guardMulti = v);
                          _saveGuardSettings();
                        },
                      ),
                    ],
                  ),
                  _Section(
                    icon: Icons.admin_panel_settings,
                    title: 'Phone control',
                    ok: s.admin,
                    status: s.admin ? 'Device admin on' : 'Device admin off',
                    children: [
                      const Text(
                        'Device admin lets Face Lock lock the phone and '
                        'stops it from being uninstalled until you turn '
                        'admin off here.',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (!s.admin)
                            const FilledButton.tonal(
                              onPressed: LockSystem.requestAdmin,
                              child: Text('Turn on device admin'),
                            )
                          else
                            TextButton(
                              onPressed: () async {
                                await LockSystem.removeAdmin();
                                await _refresh();
                              },
                              child: const Text('Turn off device admin'),
                            ),
                          FilledButton.icon(
                            onPressed: _lockNow,
                            icon: const Icon(Icons.lock),
                            label: const Text('Lock phone now'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.ok,
    required this.status,
    required this.children,
  });

  final IconData icon;
  final String title;
  final bool ok;
  final String status;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(status),
                  avatar: Icon(
                    ok ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 18,
                    color: ok ? Colors.green : scheme.outline,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.label,
    required this.granted,
    required this.onFix,
  });

  final String label;
  final bool granted;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          granted ? Icons.check_circle : Icons.error_outline,
          color: granted ? Colors.green : Colors.orange,
          size: 20,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(label)),
        if (!granted) TextButton(onPressed: onFix, child: const Text('Enable')),
      ],
    );
  }
}
