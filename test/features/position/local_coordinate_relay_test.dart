import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/position/connections/local_coordinate_relay.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';

import '../../support/fake_adapter.dart';
import '../../support/position_fakes.dart';

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

class _Upstream extends ChangeNotifier {
  bool receiving = false;

  void set(bool value) {
    receiving = value;
    notifyListeners();
  }
}

const _raw =
    '{"type":1012,"data":{"pos":{"x":1.5,"y":2.5,"z":3.5},"mapId":"map01"},"msgId":"abc12345"}';

void main() {
  late _Upstream upstream;
  late LocalCoordinateRelay relay;
  WebSocket? tool;

  setUp(() async {
    upstream = _Upstream();
    relay = LocalCoordinateRelay(await _freePort())
      ..attach(upstream, () => upstream.receiving);
  });

  tearDown(() async {
    await tool?.close();
    tool = null;
    relay.dispose();
  });

  Future<WebSocket> connect({Map<String, dynamic>? headers}) =>
      WebSocket.connect(relay.address, headers: headers);

  test('开启后收到坐标才监听，坐标原文原样送达，上游停止后断开下游', () async {
    relay.configure(enabled: true, port: relay.port);
    expect(relay.status, RelayStatus.waiting);
    await expectLater(connect(), throwsA(isA<SocketException>()));

    upstream.set(true);
    await pumpUntil(() => relay.status == RelayStatus.listening);
    tool = await connect();
    final received = <String>[];
    final closed = Completer<void>();
    tool!.listen((raw) => received.add(raw as String), onDone: closed.complete);
    await pumpUntil(() => relay.connections == 1);

    relay.offer(_raw);
    await pumpUntil(() => received.isNotEmpty);
    expect(received, [_raw]);

    upstream.set(false);
    await closed.future.timeout(const Duration(seconds: 5));
    expect(relay.status, RelayStatus.waiting);
    await expectLater(connect(), throwsA(isA<SocketException>()));
  });

  test('关闭开关后下游断开，重新开启后恢复', () async {
    relay.configure(enabled: true, port: relay.port);
    upstream.set(true);
    await pumpUntil(() => relay.status == RelayStatus.listening);
    tool = await connect();
    final closed = Completer<void>();
    tool!.listen(null, onDone: closed.complete);

    relay.configure(enabled: false, port: relay.port);
    await closed.future.timeout(const Duration(seconds: 5));
    expect(relay.status, RelayStatus.off);

    relay.configure(enabled: true, port: relay.port);
    await pumpUntil(() => relay.status == RelayStatus.listening);
    expect(relay.address, 'ws://127.0.0.1:${relay.port}');
  });

  test('修改端口后在新端口监听', () async {
    final other = await _freePort();
    relay.configure(enabled: true, port: relay.port);
    upstream.set(true);
    await pumpUntil(() => relay.status == RelayStatus.listening);

    relay.configure(enabled: true, port: other);
    await pumpUntil(() => relay.status == RelayStatus.listening);
    tool = await connect();
    expect(tool!.readyState, WebSocket.open);
  });

  test('端口被占用时提示占用，不监听', () async {
    final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(busy.close);
    relay.configure(enabled: true, port: busy.port);
    upstream.set(true);
    await pumpUntil(() => relay.status == RelayStatus.portInUse);
    expect(relay.port, busy.port);
  });

  test('来自网页的连接同样可以接入并收到坐标', () async {
    relay.configure(enabled: true, port: relay.port);
    upstream.set(true);
    await pumpUntil(() => relay.status == RelayStatus.listening);
    tool = await connect(headers: {'Origin': 'https://example.com'});
    final received = <String>[];
    tool!.listen((raw) => received.add(raw as String));
    await pumpUntil(() => relay.connections == 1);

    relay.offer(_raw);
    await pumpUntil(() => received.isNotEmpty);
    expect(received, [_raw]);
  });

  test('转发服务随森空岛连接开始，收到第一条坐标后监听，断开后停止', () async {
    final relay = LocalCoordinateRelay(await _freePort());
    final socket = FakeSocket();
    final monitor = PositionMonitor(
      client: SklandClient(
        dio: Dio(
          BaseOptions(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )..httpClientAdapter = FakeAdapter(sklandResponder),
      ),
      tokens: TokenRepository(MemoryTokenStore(const [token])),
      socketFactory: () => socket,
      relay: relay,
    );
    relay
      ..attach(monitor, () => monitor.position != null)
      ..configure(enabled: true, port: relay.port);
    final run = monitor.start();
    WebSocket? tool;
    try {
      await pumpUntil(() => socket.token != null);
      expect(monitor.isConnected, isTrue);
      expect(relay.status, RelayStatus.waiting);

      socket.push(1, 2, 3, raw: _raw);
      await pumpUntil(() => relay.status == RelayStatus.listening);
      tool = await WebSocket.connect(relay.address);
      final received = <String>[];
      tool.listen((raw) => received.add(raw as String));
      await pumpUntil(() => relay.connections == 1);
      socket.push(4, 5, 6, raw: _raw);
      await pumpUntil(() => received.isNotEmpty);
      expect(received, [_raw]);

      socket.end('WebSocket 已关闭');
      await run;
      expect(relay.status, RelayStatus.waiting);
    } finally {
      await tool?.close();
      await monitor.disconnect();
      monitor.dispose();
      relay.dispose();
    }
  });
}
