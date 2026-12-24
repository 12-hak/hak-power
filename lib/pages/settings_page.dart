import 'package:flutter/material.dart';

import '../hak_version.dart';
import '../modules/common/utils/fridge_tool.dart';
import '../modules/common/utils/hak_sound.dart';
import '../modules/common/utils/juntek_tool.dart';
import '../modules/common/utils/lan_stats.dart';
import 'ColorScreenPower/outdoor_module/view_models/outdoor_power_view_model.dart';
import 'Widget/fridge_pick.dart';
import 'Widget/juntek_pick.dart';
import 'Widget/pack_pick.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.vm});

  final OutdoorPowerViewModel vm;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool busy = false;
  String? err;
  final camp = HakCamp.instance;

  Future<void> _run(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      err = null;
    });
    try {
      await fn();
    } catch (e) {
      final raw = e.toString();
      err = raw.contains('WRITE_NO_RESPONSE') ? 'Fridge write failed' : raw;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _exit() async {
    await _run(() async {
      await FridgeTool.instance.disconnect();
      await JuntekTool.instance.disconnect();
      await widget.vm.ble.disconnect();
      await HakSound.watchFridge(on: false);
      await HakSound.exitApp();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07080A),
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (err != null) Text(err!, style: const TextStyle(color: Color(0xFFFF6B6B))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Night'),
            subtitle: const Text('Dim red camp palette'),
            value: camp.night,
            onChanged: (v) => _run(() => camp.setNight(v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Keep screen on'),
            subtitle: const Text('Don’t sleep while Hak Power is open'),
            value: camp.keepOn,
            onChanged: (v) => _run(() => camp.setKeepOn(v)),
          ),
          StreamBuilder(
            stream: FridgeTool.instance.stream,
            initialData: FridgeTool.instance.live,
            builder: (context, snap) {
              final f = snap.data ?? FridgeTool.instance.live;
              final ready = f.status == 'live';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fridge power'),
                    subtitle: Text(ready ? (f.on ? 'On' : 'Off') : 'Connect fridge first'),
                    value: f.on,
                    onChanged: !ready || busy ? null : (v) => _run(() => FridgeTool.instance.setPower(v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fridge ECO'),
                    subtitle: Text(ready ? (f.eco ? 'Eco on' : 'Max') : 'Connect fridge first'),
                    value: f.eco,
                    onChanged: !ready || busy ? null : (v) => _run(() => FridgeTool.instance.setEco(v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fridge lock'),
                    subtitle: Text(ready ? (f.locked ? 'Controls locked' : 'Unlocked') : 'Connect fridge first'),
                    value: f.locked,
                    onChanged: !ready || busy ? null : (v) => _run(() => FridgeTool.instance.setLock(v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Temperature unit'),
                    subtitle: Text(ready ? (f.unit == 'F' ? 'Fahrenheit' : 'Celsius') : 'Connect fridge first'),
                    value: f.unit == 'F',
                    onChanged: !ready || busy ? null : (v) => _run(() => FridgeTool.instance.setUnit(v ? 'F' : 'C')),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Battery saver'),
                    subtitle: Text(ready ? ['Off', 'Mid', 'High'][f.batSaver.clamp(0, 2)] : 'Connect fridge first'),
                    trailing: Wrap(
                      spacing: 6,
                      children: [
                        for (final e in const [(0, 'Off'), (1, 'Mid'), (2, 'High')])
                          ChoiceChip(
                            label: Text(e.$2),
                            selected: f.batSaver == e.$1,
                            onSelected: !ready || busy ? null : (_) => _run(() => FridgeTool.instance.setBatSaver(e.$1)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text('Presets', style: TextStyle(color: Color(0xFF8B9198))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: !ready || busy ? null : () => _run(() => FridgeTool.instance.applyPreset(4, 4)),
                        child: const Text('Fridge +4'),
                      ),
                      FilledButton.tonal(
                        onPressed: !ready || busy ? null : () => _run(() => FridgeTool.instance.applyPreset(-18, -18)),
                        child: const Text('Freeze −18'),
                      ),
                      FilledButton.tonal(
                        onPressed: !ready || busy ? null : () => _run(() => FridgeTool.instance.applyPreset(2, 2)),
                        child: const Text('Drink +2'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: LanStatsFeed.instance,
            builder: (context, _) {
              final feed = LanStatsFeed.instance;
              String sub;
              if (!feed.enabled) {
                sub = 'Off. Lets devices on the same Wi-Fi or hotspot read pack, fridge and Juntek values.';
              } else if (feed.error != null) {
                sub = feed.error!;
              } else if (!feed.running) {
                sub = 'Starting…';
              } else if (feed.endpoint == null) {
                sub = 'Waiting for Wi-Fi / hotspot…';
              } else {
                sub = 'Serving at ${feed.endpoint}  ·  /stats.json';
              }
              return SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Share stats on local Wi-Fi'),
                subtitle: Text(sub),
                value: feed.enabled,
                onChanged: busy ? null : (v) => _run(() => feed.setEnabled(v)),
              );
            },
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => const PackPickDialog(),
                        );
                        if (mounted) setState(() {});
                      },
                child: const Text('Connect pack'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => const FridgePickDialog(),
                        );
                        if (mounted) setState(() {});
                      },
                child: const Text('Connect fridge'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => const JuntekPickDialog(),
                        );
                        if (mounted) setState(() {});
                      },
                child: const Text('Connect Juntek'),
              ),
              OutlinedButton(onPressed: () => _run(widget.vm.ble.disconnect), child: const Text('Disconnect pack')),
              OutlinedButton(onPressed: () => _run(FridgeTool.instance.disconnect), child: const Text('Disconnect fridge')),
              OutlinedButton(onPressed: () => _run(JuntekTool.instance.disconnect), child: const Text('Disconnect Juntek')),
              OutlinedButton(
                onPressed: busy ? null : _exit,
                child: const Text('Exit app'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          StreamBuilder(
            stream: JuntekTool.instance.stream,
            initialData: JuntekTool.instance.live,
            builder: (context, _) {
              final ah = JuntekTool.instance.live.capacityAh;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Juntek battery Ah'),
                subtitle: Text(
                  ah != null ? '${ah.toStringAsFixed(1)} Ah (same as meter preset)' : 'Set to match the meter’s battery size',
                ),
                trailing: const Icon(Icons.edit, size: 18),
                onTap: busy
                    ? null
                    : () async {
                        final ctrl = TextEditingController(text: ah?.toStringAsFixed(0) ?? '');
                        final ok = await showDialog<double>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Juntek battery Ah'),
                            content: TextField(
                              controller: ctrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(hintText: 'e.g. 100'),
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim())),
                                child: const Text('Save'),
                              ),
                            ],
                          ),
                        );
                        ctrl.dispose();
                        if (ok != null && ok > 0) await _run(() => JuntekTool.instance.setCapacityAh(ok));
                      },
              );
            },
          ),
          const SizedBox(height: 28),
          const Text('About', style: TextStyle(color: Color(0xFF8B9198))),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Hak Power'),
            subtitle: Text('Version $hakVersion ($hakBuild)'),
          ),
        ],
      ),
    );
  }
}
