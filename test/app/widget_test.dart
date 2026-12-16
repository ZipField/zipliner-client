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
    // 界面文案断言使用中文目录；测试默认区域是 en，这里固定为 zh。
    TestWidgetsFlutterBinding.instance.platformDispatcher
      ..localeTestValue = const Locale('zh')
      ..localesTestValue = const [Locale('zh')];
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
  Future<TfFramework> framework() async {
    final fw = await TfFramework.initialize(
      designSystems: const [
        Material3DesignSystem(),
        LiquidGlassDesignSystem(warmUpShaders: false),
      ],
      store: TfMemoryPreferenceStore(),
      settingsBuilder: appSettings,
    );
    // 服务层与界面统一跟随 tf.locale（生产环境的行为），这里固定为 zh。
    await fw.preferences.set(TfPreferenceKeys.locale, 'zh');
    return fw;
  }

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

  testWidgets('系统语言不受支持时界面回退中文（与服务层同一口径）', (tester) async {
    // 系统 ja 不在支持列表：界面按应用支持语言回退中文（旧实现按
    // supportedLocales 首项回退英文，界面英文而服务层中文）。
    TestWidgetsFlutterBinding.instance.platformDispatcher
      ..localeTestValue = const Locale('ja')
      ..localesTestValue = const [Locale('ja')];
    final fw = await TfFramework.initialize(
      designSystems: const [
        Material3DesignSystem(),
        LiquidGlassDesignSystem(warmUpShaders: false),
      ],
      store: TfMemoryPreferenceStore(),
      settingsBuilder: appSettings,
    );
    // 语言偏好为空（跟随系统）：解析走 supportedLocales 回退。
    final services = AppServices.inMemory(
      fw.preferences,
      sklandAdapter: FakeAdapter(sklandResponder),
    );
    await tester.pumpWidget(ZiplinerApp(framework: fw, services: services));
    await tester.pumpAndSettle();
    expect(find.text('弱网'), findsWidgets);
    // 服务层回退口径在 l10n/app_strings_test.dart 断言：测试进程的
    // PlatformDispatcher.instance（服务层无偏好时的跟随目标）不受
    // localeTestValue 控制，这里无法端到端断言服务层文案。
    await tester.pumpWidget(const SizedBox.shrink());
    services.dispose();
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
