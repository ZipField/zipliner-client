import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/position/models/position_connection.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';

import '../../support/position_fakes.dart'
    show FakeSocket, monitorWith, pumpUntil, sklandResponder, token;
import '../../support/fake_adapter.dart';

void main() {
  test(
    'a late coordinate from a stopped socket cannot restore connection state',
    () async {
      final socket = FakeSocket();
      final monitor = monitorWith(
        FakeAdapter(sklandResponder),
        tokens: [token],
        socket: socket,
      );
      addTearDown(monitor.dispose);
      final run = monitor.start();
      await pumpUntil(() => socket.token != null);
      socket.push(1, 2, 3);
      await monitor.disconnect();
      await run;
      final revision = monitor.positionRevision;
      socket.push(9, 9, 9);
      expect(monitor.phase, PositionPhase.stopped);
      expect(monitor.position, isNull);
      expect(monitor.positionRevision, revision);
    },
  );

  test('手动重连可以刷新失效的森空岛授权凭证', () async {
    var credential = 'first';
    var requiredCredential = 'first';
    final adapter = FakeAdapter((request) {
      if (request.uri.path.endsWith('/generate_cred_by_code')) {
        return FakeResponse.json({
          'code': 0,
          'data': {'cred': credential, 'userId': '1', 'token': 'sign-token'},
        });
      }
      if (request.uri.path.endsWith('/websocket/token')) {
        if (request.headers['Cred'] != requiredCredential) {
          return FakeResponse.text('', status: 401);
        }
        return FakeResponse.json({
          'code': 0,
          'data': {'token': 'ws-$credential'},
        });
      }
      return sklandResponder(request);
    });
    final sockets = <FakeSocket>[];
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = adapter;
    final monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(MemoryTokenStore([token])),
      socketFactory: () {
        final socket = FakeSocket();
        sockets.add(socket);
        return socket;
      },
      retryDelays: const [Duration(milliseconds: 30)],
    );
    final firstRun = monitor.start();
    await pumpUntil(() => sockets.length == 1 && sockets.first.token != null);
    sockets.first.end('WebSocket 已关闭');
    await firstRun;

    await pumpUntil(() => sockets.length == 2 && sockets.last.token != null);
    expect(sockets.last.token, 'ws-first');
    sockets.last.end('服务器关闭连接（code=19001）：无法获取当前角色位置，请确保已登录游戏');
    await pumpUntil(() => monitor.problem?.retryable == true);
    credential = requiredCredential = 'renewed';
    final thirdRun = monitor.reconnect();
    await pumpUntil(() => sockets.last.token == 'ws-renewed');
    sockets.last.push(4, 5, 6);
    expect(monitor.position?.x, 4);
    expect(monitor.problem, isNull);

    await monitor.disconnect();
    await thirdRun;
    monitor.dispose();
  });
}
