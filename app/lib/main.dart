// Copyright (c) 2026 Marios Tsalkidis (Silios) / silios.gr
//
// Walkpad: the whole walking-pad experience in one app. Live tab (speed, graph, totals, Sync),
// History tab (every walk, export). Copies walks into Android Health Connect with one tap.
// No accounts, no cloud, no analytics: it only talks to the pad on your home Wi-Fi.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'export.dart';
import 'health_sync.dart';
import 'history_tab.dart';
import 'live_tab.dart';
import 'share.dart';
import 'walkpad_api.dart';

// Keep in step with `version:` in pubspec.yaml (read at build time, not at run time, to avoid a package for it).
const appVersion = '1.1.0';

void main() => runApp(const WalkpadApp());

class WalkpadApp extends StatelessWidget {
  const WalkpadApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Walkpad',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xFF3DDC84),
      brightness: Brightness.dark,
      useMaterial3: true,
    ),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _sync = HealthSync();
  String _url = 'http://walkpad.local', _ip = '';
  PadStatus? _status;
  List<WalkSession> _all = []; // every stored walk, newest first
  String? _padError, _message;
  bool _busy = false;
  bool _autoSync = false; // opt-in: sync waiting walks when the app opens
  bool _autoTried = false; // only once per app start, so a failure never loops
  int _tab = 0;
  Timer? _timer;

  // Live graph and cadence, built from the polls (the pad only reports the current moment).
  final List<(DateTime, double)> _samples = [];
  int _cadence = 0;
  int? _lastSteps;
  DateTime _lastStepsAt = DateTime.now();
  bool _wasOpen = false, _historyLoaded = false;

  int get _waiting => _all.where((s) => !s.synced).length;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      _poll();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    _url = p.getString('url') ?? _url;
    _ip = p.getString('ip') ?? '';
    _autoSync = p.getBool('autosync') ?? false;
  }

  WalkpadApi get _api => WalkpadApi(
    [
      normalizeBase(_url),
      normalizeBase(_ip),
    ].where((b) => b.isNotEmpty).toList(),
  );

  Future<void> _poll() async {
    if (_busy) return;
    try {
      final st = await _api.status();
      if (!mounted) return;
      final now = DateTime.now();
      // Cadence: steps gained since the last poll, smoothed like the web page does.
      final steps = st.sessionSteps ?? 0;
      if (_lastSteps != null &&
          steps >= _lastSteps! &&
          now.isAfter(_lastStepsAt)) {
        final perMin =
            (steps - _lastSteps!) /
            (now.difference(_lastStepsAt).inMilliseconds / 60000);
        _cadence = st.running ? (_cadence * 0.8 + perMin * 0.2).round() : 0;
      }
      _lastSteps = steps;
      _lastStepsAt = now;
      _samples.add((now, st.running ? st.speedKmh : 0));
      _samples.removeWhere(
        (p) => now.difference(p.$1) > const Duration(minutes: 10),
      );
      setState(() {
        _status = st;
        _padError = null;
      });
      // History: first load, and again when a walk has just ended.
      final open = st.sessionSteps != null;
      if (!_historyLoaded || (_wasOpen && !open)) await _loadHistory();
      _wasOpen = open;
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _padError =
            "Can't reach the walking pad. Is it plugged in, and are you on the home Wi-Fi? "
            'If walkpad.local does not work on this phone, set its IP address in the settings (top right).',
      );
    }
  }

  Future<void> _loadHistory() async {
    final list = await _api.all();
    list.sort((a, b) => b.id.compareTo(a.id));
    if (!mounted) return;
    setState(() {
      _all = list;
      _historyLoaded = true;
    });
    if (_autoSync && !_autoTried && _waiting > 0) {
      _autoTried = true;
      _syncAll();
    }
  }

  Future<void> _syncAll() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final hc = await _sync.state();
      if (hc == HcState.needsInstall) {
        setState(
          () => _message =
              'Health Connect needs to be installed or updated first.',
        );
        await _sync.install();
        return;
      }
      if (hc == HcState.unavailable) {
        setState(
          () => _message = 'Health Connect is not available on this phone.',
        );
        return;
      }
      if (!await _sync.ensurePermission()) {
        setState(
          () => _message = 'Permission denied. Allow Walkpad to write exercise, steps and distance in Health Connect.',
        );
        return;
      }
      final api = _api;
      var done = 0, skipped = 0;
      for (final s in await api.unsynced()) {
        if (!s.timeOk) {
          skipped++;
          continue;
        } // no real start/end time, nothing to write
        // Acknowledge only after Health Connect confirmed the write, so a failure never loses a walk.
        if (!await _sync.write(s)) {
          throw 'Health Connect refused walk #${s.id}.';
        }
        await api.ack(s.id);
        done++;
      }
      _message =
          'Synced $done ${done == 1 ? 'walk' : 'walks'}.'
          '${skipped > 0 ? ' $skipped skipped: the pad clock was not set during the walk.' : ''}';
    } catch (e) {
      _message = 'Sync stopped: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
      try {
        await _loadHistory();
      } catch (_) {}
    }
  }

  // ---- export and reset of the current walk

  String _stamp() => DateTime.now().toIso8601String().substring(0, 10);

  Future<void> _export(bool json) async {
    try {
      await shareText(
        'walkpad-sessions-${_stamp()}.${json ? 'json' : 'csv'}',
        json ? sessionsToJson(_all) : sessionsToCsv(_all),
      );
    } catch (e) {
      setState(() => _message = 'Export failed: $e');
    }
  }

  Future<bool> _confirm(String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _resetCurrent() async {
    final yes = await _confirm(
      'Drop the current walk without saving it and start from zero?',
      'Reset',
    );
    if (!yes) return;
    try {
      await _api.resetCurrent();
      await _poll();
    } catch (e) {
      setState(() => _message = 'Reset failed: $e');
    }
  }

  // ---- dialogs

  Future<void> _about() => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Walkpad'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Copies the walks from your crocometer walking pad into Android Health Connect.',
          ),
          const SizedBox(height: 16),
          Text('App version: $appVersion'),
          // The firmware version comes from the pad's /status, so it needs a live connection.
          Text('Pad firmware: ${_status?.fw ?? 'not connected'}'),
          const SizedBox(height: 16),
          const Text('Made by silios (Marios Tsalkidis)'),
          const Text('silios.gr'),
          const SizedBox(height: 8),
          const Text(
            'Part of the crocometer project: github.com/silios/crocometer',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _settings() async {
    final url = TextEditingController(text: _url),
        ip = TextEditingController(text: _ip);
    var auto = _autoSync;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialog) => AlertDialog(
          title: const Text('Walking pad address'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: url,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  hintText: 'http://walkpad.local',
                ),
              ),
              TextField(
                controller: ip,
                decoration: const InputDecoration(
                  labelText: 'IP fallback (optional)',
                  hintText: 'e.g. its address on your router',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sync when the app opens'),
                subtitle: const Text(
                  'Copies waiting walks to Health Connect by itself',
                ),
                value: auto,
                onChanged: (v) => setDialog(() => auto = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final p = await SharedPreferences.getInstance();
    _url = url.text.trim().isEmpty ? 'http://walkpad.local' : url.text.trim();
    _ip = ip.text.trim();
    await p.setString('url', _url);
    await p.setString('ip', _ip);
    _autoSync = auto;
    await p.setBool('autosync', auto);
    _historyLoaded = false; // reload from the (possibly new) address
    _poll();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Walkpad'),
      actions: [
        IconButton(icon: const Icon(Icons.info_outline), onPressed: _about),
        IconButton(icon: const Icon(Icons.settings), onPressed: _settings),
      ],
    ),
    body: _tab == 0
        ? LiveTab(
            status: _status,
            samples: _samples,
            cadence: _cadence,
            waiting: _waiting,
            padError: _padError,
            message: _message,
            busy: _busy,
            onSync: _syncAll,
            onReset: _resetCurrent,
          )
        : HistoryTab(
            sessions: _all,
            onExportJson: () => _export(true),
            onExportCsv: () => _export(false),
          ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.speed), label: 'Live'),
        NavigationDestination(icon: Icon(Icons.history), label: 'History'),
      ],
    ),
  );
}
