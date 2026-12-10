import 'package:zipliner_client/features/position/presentation/position_welcome_card.dart';
import 'package:zipliner_client/features/weak_network/weak_network_page.dart';
import 'package:zipliner_client/features/settings/presentation/app_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app.dart';
import 'package:zipliner_client/app/app_services.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';
import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:dio/dio.dart';

import '../support/position_fakes.dart' show FakeSocket, sklandResponder, token;
import '../support/fake_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowChannel = MethodChannel('window_manager');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
          // The widget harness has no native close button. Keep this shell-level
          // registration from escaping as an unhandled plugin exception.
          if (call.method == 'setPreventClose') return null;
          // Do not simulate a real overlay host or start native shortcut polling.
          throw MissingPluginException(
            'Native windows are not part of this widget harness',
          );
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });
  Future<TfFramework> framework() => TfFramework.initialize(
    designSystems: const [
      Material3DesignSystem(),
      LiquidGlassDesignSystem(warmUpShaders: false),
    ],
    store: TfMemoryPreferenceStore(),
    settingsBuilder: appSettings,
  );

  testWidgets('没有账号时提示登录，可切换到弱网与设置', (tester) async {
    final fw = await framework();
    final app = ZiplinerApp(
      framework: fw,
      services: AppServices.inMemory(
        fw.preferences,
        sklandAdapter: FakeAdapter(sklandResponder),
      ),
    );

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.byType(PositionWelcomeCard), findsOneWidget);

    await tester.tap(find.text('弱网').last);
    await tester.pumpAndSettle();
    expect(find.byType(WeakNetworkPage), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.byType(TfSettingsList), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    app.services.dispose();
    await tester.pump();
  });

  testWidgets('浮窗期间暂缓更新提示，返回后提示一次，取消后不重复弹出', (tester) async {
    final fw = await framework();
    final base = AppServices.inMemory(
      fw.preferences,
      sklandAdapter: FakeAdapter(sklandResponder),
    );
    final updates = UpdateChecker(
      currentVersion: 'v0.1.3',
      dio: Dio()
        ..httpClientAdapter = FakeAdapter(
          (_) => FakeResponse.json({
            'tag_name': 'v0.2.0',
            'html_url': 'https://github.com/ZipField/zipliner-client/releases/tag/v0.2.0',
          }),
        ),
    );
    final overlay = DesktopOverlay(fw.preferences)..active = true;
    final services = AppServices(
      client: base.client,
      skland: base.skland,
      tokens: base.tokens,
      monitor: base.monitor,
      relay: base.relay,
      updates: updates,
      overlay: overlay,
      dataDirectory: base.dataDirectory,
    );
    await tester.pumpWidget(ZiplinerApp(framework: fw, services: services));
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(updates.available?.version, 'v0.2.0');
    expect(find.text('发现新版本 v0.2.0'), findsNothing);
    overlay.active = false;
    await overlay.refresh();
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v0.2.0'), findsOneWidget);
    expect(find.text('去下载'), findsWidgets);
    await tester.tap(find.text('以后再说'));
    await tester.pumpAndSettle();
    await tester.runAsync(updates.check);
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v0.2.0'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    updates.dispose();
    overlay.dispose();
    base.dispose();
  });

  testWidgets('有账号时连接并显示坐标', (tester) async {
    final fw = await framework();
    final socket = FakeSocket();
    final services = AppServices.inMemory(
      fw.preferences,
      sklandAdapter: FakeAdapter(sklandResponder),
      socketFactory: () => socket,
      tokens: const [token],
    );

    await tester.pumpWidget(ZiplinerApp(framework: fw, services: services));
    for (var i = 0; i < 100 && socket.token == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(socket.token, 'ws-token', reason: services.monitor.status);
    socket.push(-12.5, 88, 3.25);
    await tester.pumpAndSettle();

    expect(find.text('坐标已更新'), findsOneWidget);
    expect(find.text('-12.5'), findsOneWidget);
    expect(find.text('3.25'), findsOneWidget);
    expect(find.textContaining('官服 - 管理员'), findsOneWidget);

    await services.monitor.disconnect();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    services.dispose();
    await tester.pump();
  });
}
