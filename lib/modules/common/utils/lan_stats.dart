import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ble_tool.dart';
import 'fridge_protocol.dart';
import 'fridge_tool.dart';
import 'juntek_tool.dart';

/// LAN-only, read-only stats feed for other devices on the same private network.
///
/// The HTTP server runs in the Flutter (Dart) isolate. While sharing is on, a
/// small native foreground service ([StatsFeedService]) keeps the process in the
/// foreground priority, so Android does not freeze or cache the app (and pause
/// its Dart isolate) when another app such as Maps is in front.
const int lanStatsPort = 8787;
const String lanStatsPrefKey = 'hak-lan-stats-share';

/// True for RFC1918 private IPv4 (10/8, 172.16/12, 192.168/16) and 127.0.0.1.
/// Accepts IPv4-mapped IPv6 text such as "::ffff:192.168.1.5".
bool isAllowedLanClient(String address) {
  var a = address.trim().toLowerCase();
  final zone = a.indexOf('%');
  if (zone >= 0) a = a.substring(0, zone);
  if (a.startsWith('::ffff:')) {
    final tail = a.substring(7);
    if (tail.contains('.')) {
      a = tail;
    } else {
      // Hex form ::ffff:c0a8:0105
      final parts = tail.split(':');
      if (parts.length == 2) {
        final hi = int.tryParse(parts[0], radix: 16);
        final lo = int.tryParse(parts[1], radix: 16);
        if (hi == null || lo == null) return false;
        a = '${hi >> 8}.${hi & 0xff}.${lo >> 8}.${lo & 0xff}';
      }
    }
  }
  final parts = a.split('.');
  if (parts.length != 4) return false;
  final o = <int>[];
  for (final p in parts) {
    if (p.isEmpty || p.length > 3) return false;
    final n = int.tryParse(p);
    if (n == null || n < 0 || n > 255) return false;
    o.add(n);
  }
  if (o[0] == 127 && o[1] == 0 && o[2] == 0 && o[3] == 1) return true;
  if (o[0] == 10) return true;
  if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return true;
  if (o[0] == 192 && o[1] == 168) return true;
  return false;
}

num? _round(num? v, int places) {
  if (v == null) return null;
  final d = v.toDouble();
  if (!d.isFinite) return null;
  final m = places == 1 ? 10 : 100;
  final r = (d * m).round() / m;
  return r == r.roundToDouble() ? r.toInt() : r;
}

class LanStatsSnapshot {
  LanStatsSnapshot({
    required this.packConnected,
    this.packSoc,
    this.packWatts,
    this.packUpdatedAtMs,
    required this.fridgeConnected,
    this.fridgeTempC,
    this.fridgeUpdatedAtMs,
    required this.juntekConnected,
    this.juntekVolts,
    this.juntekAmps,
    this.juntekWatts,
    this.juntekUpdatedAtMs,
  });

  final bool packConnected;
  final double? packSoc;
  final double? packWatts;
  final int? packUpdatedAtMs;
  final bool fridgeConnected;
  final double? fridgeTempC;
  final int? fridgeUpdatedAtMs;
  final bool juntekConnected;
  final double? juntekVolts;
  final double? juntekAmps;
  final double? juntekWatts;
  final int? juntekUpdatedAtMs;

  /// Read current values from the existing singletons. Read-only: no BLE calls.
  factory LanStatsSnapshot.read() {
    final ble = BleTool.instance;
    final fridge = FridgeTool.instance;
    final juntek = JuntekTool.instance;
    return LanStatsSnapshot.fromLive(
      pack: ble.live,
      packReadingsLive: ble.readingsLive,
      packLastRx: ble.lastRx,
      fridge: fridge.live,
      fridgeLastRx: fridge.lastRx,
      juntek: juntek.live,
      juntekLastRx: juntek.lastRx,
    );
  }

  factory LanStatsSnapshot.fromLive({
    required PackLive pack,
    required bool packReadingsLive,
    DateTime? packLastRx,
    required FridgeLive fridge,
    DateTime? fridgeLastRx,
    required JuntekLive juntek,
    DateTime? juntekLastRx,
  }) {
    final packOn = packReadingsLive;
    final fridgeOn = fridge.status == 'live';
    final juntekOn = juntek.status == 'live';

    double? tempC;
    if (fridgeOn) {
      final raw = fridge.leftC ?? fridge.rightC;
      if (raw != null) {
        tempC = fridge.unit == 'F' ? (raw - 32) * 5 / 9 : raw.toDouble();
      }
    }

    // Same sign convention as the Juntek tile: charging positive, discharging negative.
    double? jw;
    if (juntekOn && juntek.watts != null) {
      final w = juntek.watts!;
      if (juntek.charging == false) {
        jw = -w.abs();
      } else if (juntek.charging == true) {
        jw = w.abs();
      } else {
        jw = w;
      }
    }

    return LanStatsSnapshot(
      // Pack watts on the dash = input (PV + AC in) minus output (DC + AC out).
      packConnected: packOn,
      packSoc: packOn ? pack.soc : null,
      packWatts: packOn ? (pack.inputW - pack.outputW).toDouble() : null,
      packUpdatedAtMs: packOn ? packLastRx?.millisecondsSinceEpoch : null,
      fridgeConnected: fridgeOn,
      fridgeTempC: tempC,
      fridgeUpdatedAtMs: fridgeOn ? fridgeLastRx?.millisecondsSinceEpoch : null,
      juntekConnected: juntekOn,
      juntekVolts: juntekOn ? juntek.volts : null,
      juntekAmps: juntekOn ? juntek.amps : null,
      juntekWatts: jw,
      juntekUpdatedAtMs: juntekOn ? juntekLastRx?.millisecondsSinceEpoch : null,
    );
  }

  Map<String, Object?> toJson({required String appVersion, required int serverTimeMs}) {
    return {
      'schema': 1,
      'appVersion': appVersion,
      'serverTimeMs': serverTimeMs,
      'pack': {
        'connected': packConnected,
        'socPct': packConnected ? _round(packSoc, 1) : null,
        'watts': packConnected ? _round(packWatts, 1) : null,
        'updatedAtMs': packConnected ? packUpdatedAtMs : null,
      },
      'fridge': {
        'connected': fridgeConnected,
        'tempC': fridgeConnected ? _round(fridgeTempC, 1) : null,
        'updatedAtMs': fridgeConnected ? fridgeUpdatedAtMs : null,
      },
      'juntek': {
        'connected': juntekConnected,
        'volts': juntekConnected ? _round(juntekVolts, 2) : null,
        'amps': juntekConnected ? _round(juntekAmps, 2) : null,
        'watts': juntekConnected ? _round(juntekWatts, 1) : null,
        'updatedAtMs': juntekConnected ? juntekUpdatedAtMs : null,
      },
    };
  }
}

Map<String, Object?> lanStatsHealth(String appVersion) =>
    {'ok': true, 'schema': 1, 'app': 'hak-power', 'appVersion': appVersion};

class LanStatsResponse {
  LanStatsResponse(this.status, this.body);
  final int status;
  final String body;
}

/// Pure routing, separate from sockets so it can be unit tested.
LanStatsResponse routeLanStats({
  required String method,
  required String path,
  required String remoteAddress,
  required LanStatsSnapshot Function() snapshot,
  required String appVersion,
  int? nowMs,
}) {
  if (!isAllowedLanClient(remoteAddress)) {
    return LanStatsResponse(403, 'Forbidden: private LAN clients only');
  }
  if (method != 'GET') {
    return LanStatsResponse(405, 'Method Not Allowed');
  }
  switch (path) {
    case '/stats.json':
      final json = snapshot().toJson(
        appVersion: appVersion,
        serverTimeMs: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      );
      return LanStatsResponse(200, jsonEncode(json));
    case '/health':
      return LanStatsResponse(200, jsonEncode(lanStatsHealth(appVersion)));
    default:
      return LanStatsResponse(404, 'Not Found');
  }
}

/// Private IPv4 addresses of this device's non-loopback interfaces.
Future<List<String>> localPrivateIPv4s() async {
  final out = <String>[];
  try {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final i in ifaces) {
      for (final a in i.addresses) {
        if (a.address != '127.0.0.1' && isAllowedLanClient(a.address) && !out.contains(a.address)) {
          out.add(a.address);
        }
      }
    }
  } catch (_) {}
  // Prefer Wi-Fi / hotspot ranges first for display.
  out.sort((a, b) {
    int rank(String s) => s.startsWith('192.168.') ? 0 : (s.startsWith('10.') ? 1 : 2);
    return rank(a).compareTo(rank(b));
  });
  return out;
}

class LanStatsFeed extends ChangeNotifier {
  LanStatsFeed._();
  static final instance = LanStatsFeed._();

  static const _ch = MethodChannel('hak/lanstats');

  bool enabled = false;
  bool running = false;
  String? error;
  List<String> addresses = [];
  int port = lanStatsPort;
  String appVersion = '';

  HttpServer? _server;
  Timer? _addrTimer;
  Future<void>? _starting;

  String? get endpoint => addresses.isEmpty ? null : '${addresses.first}:$port';

  Future<void> load({required String appVersion}) async {
    this.appVersion = appVersion;
    final p = await SharedPreferences.getInstance();
    enabled = p.getBool(lanStatsPrefKey) ?? false;
    if (enabled) await start();
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    enabled = on;
    await (await SharedPreferences.getInstance()).setBool(lanStatsPrefKey, on);
    if (on) {
      await start();
    } else {
      await stop();
    }
    notifyListeners();
  }

  Future<void> start() {
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    error = null;
    await _startForeground();
    if (_server == null) {
      try {
        final s = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: false);
        s.idleTimeout = const Duration(seconds: 15);
        _server = s;
        s.listen(_handle, onError: (_) {}, cancelOnError: false);
        running = true;
      } catch (e) {
        running = false;
        error = e is SocketException
            ? 'Could not listen on port $port (${e.osError?.message ?? e.message})'
            : 'Could not listen on port $port';
        await _stopForeground();
      }
    }
    await refreshAddresses();
    _addrTimer?.cancel();
    _addrTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(refreshAddresses()));
    notifyListeners();
  }

  Future<void> stop() async {
    _addrTimer?.cancel();
    _addrTimer = null;
    final s = _server;
    _server = null;
    running = false;
    error = null;
    try {
      await s?.close(force: true);
    } catch (_) {}
    await _stopForeground();
    notifyListeners();
  }

  Future<void> refreshAddresses() async {
    final next = await localPrivateIPv4s();
    if (next.join(',') != addresses.join(',')) {
      addresses = next;
      notifyListeners();
    }
  }

  Future<void> _startForeground() async {
    try {
      await _ch.invokeMethod<void>('start');
    } catch (_) {}
  }

  Future<void> _stopForeground() async {
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> _handle(HttpRequest req) async {
    LanStatsResponse res;
    try {
      final remote = req.connectionInfo?.remoteAddress.address ?? '';
      res = routeLanStats(
        method: req.method,
        path: req.uri.path,
        remoteAddress: remote,
        snapshot: LanStatsSnapshot.read,
        appVersion: appVersion,
      );
    } catch (_) {
      res = LanStatsResponse(500, 'Internal Server Error');
    }
    try {
      req.response.statusCode = res.status;
      req.response.headers
        ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8')
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      if (res.status == 405) req.response.headers.set(HttpHeaders.allowHeader, 'GET');
      if (res.status != 200) {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'text/plain; charset=utf-8');
      }
      req.response.write(res.body);
      await req.response.close();
    } catch (_) {}
  }
}
