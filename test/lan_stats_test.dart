import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:s2200/modules/common/utils/ble_tool.dart';
import 'package:s2200/modules/common/utils/fridge_protocol.dart';
import 'package:s2200/modules/common/utils/juntek_tool.dart';
import 'package:s2200/modules/common/utils/lan_stats.dart';

Future<HttpClientResponse> _get(HttpClient c, int port, String path, {String method = 'GET'}) async {
  final req = await c.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
  return req.close();
}

void main() {
  group('RFC1918 / loopback client filter', () {
    test('allows private IPv4 and 127.0.0.1', () {
      for (final ip in [
        '10.0.0.1',
        '10.255.255.254',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.0.1',
        '192.168.43.20',
        '127.0.0.1',
        '::ffff:192.168.1.5',
        '::ffff:10.1.2.3',
        '::ffff:c0a8:0105',
      ]) {
        expect(isAllowedLanClient(ip), isTrue, reason: ip);
      }
    });

    test('blocks public, CGNAT, link-local and other addresses', () {
      for (final ip in [
        '8.8.8.8',
        '1.1.1.1',
        '172.15.255.255',
        '172.32.0.0',
        '192.167.255.255',
        '192.169.0.1',
        '100.64.0.1',
        '169.254.1.1',
        '127.0.0.2',
        '0.0.0.0',
        '::1',
        '::ffff:8.8.8.8',
        'fe80::1',
        '',
        '192.168.1',
        '192.168.1.999',
        'not-an-ip',
      ]) {
        expect(isAllowedLanClient(ip), isFalse, reason: ip);
      }
    });
  });

  group('/stats.json serialization', () {
    test('live values use schema 1 and exact keys', () {
      final t0 = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final snap = LanStatsSnapshot.fromLive(
        pack: PackLive(status: 'live', soc: 82, inputW: 300, outputW: 120),
        packReadingsLive: true,
        packLastRx: t0,
        fridge: FridgeLive(status: 'live', leftC: 4, rightC: -18),
        fridgeLastRx: t0.add(const Duration(seconds: 1)),
        juntek: JuntekLive(status: 'live', volts: 13.24, amps: 5.5, watts: 72.8, charging: false),
        juntekLastRx: t0.add(const Duration(seconds: 2)),
      );
      final json = snap.toJson(appVersion: '0.1.10', serverTimeMs: 1700000005000);
      expect(json.keys.toList(), ['schema', 'appVersion', 'serverTimeMs', 'pack', 'fridge', 'juntek']);
      expect(json['schema'], 1);
      expect(json['appVersion'], '0.1.10');
      expect(json['serverTimeMs'], 1700000005000);
      expect(json['pack'], {
        'connected': true,
        'socPct': 82,
        'watts': 180, // input 300 - output 120, same as the dash tile
        'updatedAtMs': 1700000000000,
      });
      expect(json['fridge'], {
        'connected': true,
        'tempC': 4,
        'updatedAtMs': 1700000001000,
      });
      expect(json['juntek'], {
        'connected': true,
        'volts': 13.24,
        'amps': 5.5,
        'watts': -72.8, // discharging is negative, same as the Juntek tile
        'updatedAtMs': 1700000002000,
      });
      // Round-trips through JSON encoding with the same shape.
      final decoded = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      expect(decoded['pack']['connected'], isA<bool>());
      expect(decoded['juntek']['volts'], isA<num>());
    });

    test('fahrenheit fridge readings are converted to Celsius', () {
      final snap = LanStatsSnapshot.fromLive(
        pack: PackLive(),
        packReadingsLive: false,
        fridge: FridgeLive(status: 'live', leftC: 39, unit: 'F'),
        juntek: JuntekLive(),
      );
      final json = snap.toJson(appVersion: '0.1.10', serverTimeMs: 1);
      expect((json['fridge'] as Map)['tempC'], closeTo(3.9, 0.01));
    });

    test('disconnected or missing devices report connected false and nulls', () {
      final snap = LanStatsSnapshot.fromLive(
        pack: PackLive(status: 'lost', soc: 50, inputW: 10),
        packReadingsLive: false,
        packLastRx: DateTime.fromMillisecondsSinceEpoch(5),
        fridge: FridgeLive(status: 'offline', leftC: 3),
        fridgeLastRx: DateTime.fromMillisecondsSinceEpoch(5),
        juntek: JuntekLive(status: 'connecting', volts: 12.8),
        juntekLastRx: DateTime.fromMillisecondsSinceEpoch(5),
      );
      final json = snap.toJson(appVersion: '0.1.10', serverTimeMs: 9);
      expect(json['pack'], {'connected': false, 'socPct': null, 'watts': null, 'updatedAtMs': null});
      expect(json['fridge'], {'connected': false, 'tempC': null, 'updatedAtMs': null});
      expect(json['juntek'], {'connected': false, 'volts': null, 'amps': null, 'watts': null, 'updatedAtMs': null});
    });

    test('connected device without a reading yet keeps null numeric fields', () {
      final snap = LanStatsSnapshot.fromLive(
        pack: PackLive(status: 'live'),
        packReadingsLive: true,
        fridge: FridgeLive(status: 'live'),
        juntek: JuntekLive(status: 'live'),
      );
      final json = snap.toJson(appVersion: '0.1.10', serverTimeMs: 9);
      expect((json['pack'] as Map)['connected'], true);
      expect((json['pack'] as Map)['socPct'], null);
      expect((json['pack'] as Map)['updatedAtMs'], null);
      expect((json['fridge'] as Map)['tempC'], null);
      expect((json['juntek'] as Map)['watts'], null);
    });
  });

  group('routing', () {
    LanStatsSnapshot empty() => LanStatsSnapshot.fromLive(
          pack: PackLive(),
          packReadingsLive: false,
          fridge: FridgeLive(),
          juntek: JuntekLive(),
        );

    test('403 for non-private clients, 405 for non-GET, 404 for unknown paths', () {
      expect(
        routeLanStats(method: 'GET', path: '/stats.json', remoteAddress: '8.8.8.8', snapshot: empty, appVersion: '0.1.10').status,
        403,
      );
      expect(
        routeLanStats(method: 'POST', path: '/stats.json', remoteAddress: '127.0.0.1', snapshot: empty, appVersion: '0.1.10').status,
        405,
      );
      expect(
        routeLanStats(method: 'GET', path: '/nope', remoteAddress: '192.168.1.9', snapshot: empty, appVersion: '0.1.10').status,
        404,
      );
      final health = routeLanStats(method: 'GET', path: '/health', remoteAddress: '10.0.0.2', snapshot: empty, appVersion: '0.1.10');
      expect(health.status, 200);
      expect(jsonDecode(health.body), {'ok': true, 'schema': 1, 'app': 'hak-power', 'appVersion': '0.1.10'});
    });
  });

  group('HTTP server loopback smoke test', () {
    late HttpServer server;
    late HttpClient client;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final res = routeLanStats(
          method: req.method,
          path: req.uri.path,
          remoteAddress: req.connectionInfo!.remoteAddress.address,
          snapshot: LanStatsSnapshot.read,
          appVersion: '0.1.10',
        );
        req.response.statusCode = res.status;
        req.response.headers
          ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8')
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        req.response.write(res.body);
        await req.response.close();
      });
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });

    test('GET /stats.json and /health, plus 404 and 405', () async {
      final stats = await _get(client, server.port, '/stats.json');
      final statsBody = await utf8.decodeStream(stats);
      expect(stats.statusCode, 200);
      expect(stats.headers.contentType?.mimeType, 'application/json');
      expect(stats.headers.value('cache-control'), 'no-store');
      final decoded = jsonDecode(statsBody) as Map<String, dynamic>;
      expect(decoded['schema'], 1);
      expect(decoded['appVersion'], '0.1.10');
      expect(decoded['serverTimeMs'], isA<int>());
      expect((decoded['pack'] as Map).keys.toList(), ['connected', 'socPct', 'watts', 'updatedAtMs']);
      expect((decoded['fridge'] as Map).keys.toList(), ['connected', 'tempC', 'updatedAtMs']);
      expect((decoded['juntek'] as Map).keys.toList(), ['connected', 'volts', 'amps', 'watts', 'updatedAtMs']);

      final health = await _get(client, server.port, '/health');
      expect(health.statusCode, 200);
      expect(jsonDecode(await utf8.decodeStream(health)), {'ok': true, 'schema': 1, 'app': 'hak-power', 'appVersion': '0.1.10'});

      final missing = await _get(client, server.port, '/other');
      await missing.drain<void>();
      expect(missing.statusCode, 404);

      final post = await _get(client, server.port, '/stats.json', method: 'POST');
      await post.drain<void>();
      expect(post.statusCode, 405);
    });
  });
}
