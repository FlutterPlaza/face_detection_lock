import 'package:flutter/material.dart';

import 'system.dart';

/// Lets the user pick which apps require a face check.
class AppsPage extends StatefulWidget {
  const AppsPage({super.key, required this.initial});

  final Set<String> initial;

  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  late final Set<String> _selected = {...widget.initial};
  List<InstalledApp>? _apps;
  String _query = '';

  @override
  void initState() {
    super.initState();
    LockSystem.installedApps().then((apps) {
      if (mounted) setState(() => _apps = apps);
    });
  }

  Future<void> _toggle(String pkg, bool on) async {
    setState(() => on ? _selected.add(pkg) : _selected.remove(pkg));
    await LockSystem.setLockedApps(_selected);
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final q = _query.toLowerCase();
    final visible = apps
        ?.where((a) =>
            q.isEmpty ||
            a.name.toLowerCase().contains(q) ||
            a.package.contains(q))
        .toList()
      ?..sort((a, b) {
        final sa = _selected.contains(a.package) ? 0 : 1;
        final sb = _selected.contains(b.package) ? 0 : 1;
        return sa != sb ? sa - sb : a.name.compareTo(b.name);
      });
    return Scaffold(
      appBar: AppBar(title: Text('Locked apps (${_selected.length})')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search apps',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: visible == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final app = visible[i];
                      return SwitchListTile(
                        secondary: app.icon == null
                            ? const Icon(Icons.android)
                            : Image.memory(app.icon!, width: 40, height: 40),
                        title: Text(app.name),
                        subtitle: Text(
                          app.package,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        value: _selected.contains(app.package),
                        onChanged: (v) => _toggle(app.package, v),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
