import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

import '../../support/position_fakes.dart'
    show FakeSocket, pumpUntil, sklandResponder, token;
import '../../support/fake_adapter.dart';

void main() {
  test('语言切换后未登录状态与警告按新语言重译', () async {
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = FakeAdapter(sklandResponder);
    final monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(MemoryTokenStore(const [])),
    );
    addTearDown(monitor.dispose);
    await monitor.start();
    expect(monitor.status, const AppStringsZh().statusNotLoggedIn);
    expect(monitor.warning, const AppStringsZh().warningLoginRequired);

    monitor.strings = const AppStringsEn();
    monitor.notifyStringsChanged();
    expect(monitor.status, const AppStringsEn().statusNotLoggedIn);
    expect(monitor.warning, const AppStringsEn().warningLoginRequired);
  });

  test('警告清除后语言切换不再复活', () async {
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = FakeAdapter(sklandResponder);
    final socket = FakeSocket();
    final store = MemoryTokenStore(const []);
    final monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(store),
      socketFactory: () => socket,
      // 退避拉长：测试期间不自动重连，避免状态被覆盖。
      retryDelays: const [Duration(hours: 1)],
    );
    addTearDown(monitor.dispose);
    // 未登录：警告出现。
    await monitor.start();
    expect(monitor.warning, const AppStringsZh().warningLoginRequired);

    // 登录后重连：警告清除。清除必须连同重译构造器一起（旧实现直接
    // warning = null，构造器残留，语言切换会把旧警告重新生成）。
    await store.save([token]);
    final run = monitor.start();
    await pumpUntil(() => monitor.isConnected);
    expect(monitor.warning, isNull);

    // 语言切换：已清除的警告不复活。
    monitor.strings = const AppStringsEn();
    monitor.notifyStringsChanged();
    expect(monitor.warning, isNull);

    socket.end('WebSocket 连接已断开');
    await run;
  });

  test('语言切换后连接状态与错误说明按新语言重译', () async {
    final sockets = <FakeSocket>[];
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = FakeAdapter(sklandResponder);
    final monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(MemoryTokenStore(const [token])),
      socketFactory: () {
        final socket = FakeSocket();
        sockets.add(socket);
        return socket;
      },
      // 退避拉长：测试期间不自动重连，避免状态被覆盖。
      retryDelays: const [Duration(hours: 1)],
    );
    addTearDown(monitor.disconnect);
    final run = monitor.start();
    await pumpUntil(() => sockets.isNotEmpty && sockets.first.token != null);
    final roleName = monitor.activeRole!.displayName;
    expect(
      monitor.status,
      const AppStringsZh().statusConnectedWaiting(roleName),
    );

    // 连接中切换语言：带参数的状态（角色名）也按新语言重译。
    monitor.strings = const AppStringsEn();
    monitor.notifyStringsChanged();
    expect(
      monitor.status,
      const AppStringsEn().statusConnectedWaiting(roleName),
    );

    // 连接失败：状态是服务端原始报错（保持原文），错误说明按当前语言。
    sockets.first.end('WebSocket 连接已断开');
    await run;
    expect(monitor.status, 'WebSocket 连接已断开');
    expect(monitor.problem, isNotNull);
    expect(
      monitor.problem!.title,
      const AppStringsEn().feConnectionInterrupted,
    );
    expect(monitor.problem!.retryable, isTrue);

    // 再切回中文：错误说明跟随，原始报错不变。
    monitor.strings = const AppStringsZh();
    monitor.notifyStringsChanged();
    expect(monitor.status, 'WebSocket 连接已断开');
    expect(monitor.problem!.raw, 'WebSocket 连接已断开');
    expect(
      monitor.problem!.title,
      const AppStringsZh().feConnectionInterrupted,
    );
    expect(monitor.problem!.retryable, isTrue);
    monitor.dispose();
  });
}
