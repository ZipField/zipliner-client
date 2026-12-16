import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/app/app_services.dart';
import "package:zipliner_client/features/overlay/desktop_overlay.dart";
import "package:zipliner_client/features/overlay/local_relay_editor.dart";
import 'package:zipliner_client/features/position/connections/local_coordinate_relay.dart';

import '../../support/fake_adapter.dart';
import '../../support/position_fakes.dart' show sklandResponder;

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
          if (call.method == 'setPreventClose') return null;
          throw MissingPluginException('no native windows in tests');
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  Future<(TfFramework, AppServices)> app(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final framework = await TfFramework.initialize(
      designSystems: const [Material3DesignSystem()],
      store: TfMemoryPreferenceStore(),
      settingsBuilder: (_) => [],
    );
    final base = AppServices.inMemory(
      framework.preferences,
      sklandAdapter: FakeAdapter(sklandResponder),
    );
    final overlay = DesktopOverlay(framework.preferences);
    final services = AppServices(
      client: base.client,
      skland: base.skland,
      tokens: base.tokens,
      monitor: base.monitor,
      relay: base.relay,
      updates: base.updates,
      dataDirectory: base.dataDirectory,
      overlay: overlay,
    );
    return (framework, services);
  }

  Finder relayTile() =>
      find.ancestor(of: find.text('本地坐标转发'), matching: find.byType(TfListTile));

  Finder editorSwitch() => find.descendant(
    of: find.byType(LocalRelayEditor),
    matching: find.byType(TfSwitch),
  );
  Finder save() => find.descendant(
    of: find.byType(LocalRelayEditor),
    matching: find.text('保存'),
  );

  Future<void> openEditor(WidgetTester tester) async {
    await tester.ensureVisible(find.text('本地坐标转发'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: relayTile(), matching: find.text('设置')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('未开启时显示说明，端口不合法时提示，开启并保存后显示地址', (tester) async {
    final (framework, services) = await app(tester);
    await tester.pumpWidget(
      ZiplinerApp(framework: framework, services: services),
    );
    await tester.pumpAndSettle();
    expect(find.text('未开启；开启后本机其他工具可以获取坐标'), findsOneWidget);

    await openEditor(tester);
    expect(find.text('允许本机其他工具获取坐标'), findsOneWidget);
    final port = find.widgetWithText(TextField, '端口');
    expect(tester.widget<TextField>(port).enabled, isTrue);

    await tester.enterText(port, '80');
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(find.text('端口需要在 1024 到 65535 之间'), findsOneWidget);

    await tester.enterText(port, '17500');
    await tester.tap(editorSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(port).enabled, isFalse);
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(find.byType(LocalRelayEditor), findsNothing);
    expect(framework.preferences.get(AppPreferences.relayEnabled), isTrue);
    expect(framework.preferences.get(AppPreferences.relayPort), 17500);
    expect(services.relay.status, RelayStatus.waiting);
    expect(find.text('ws://127.0.0.1:17500'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    services.dispose();
    await tester.pump();
  });

  testWidgets('已开启时端口不能修改，关闭开关后才能修改', (tester) async {
    final (framework, services) = await app(tester);
    await framework.preferences.set(AppPreferences.relayEnabled, true);
    await framework.preferences.set(AppPreferences.relayPort, 17600);
    await tester.pumpWidget(
      ZiplinerApp(framework: framework, services: services),
    );
    await tester.pumpAndSettle();

    await openEditor(tester);
    final port = find.widgetWithText(TextField, '端口');
    expect(tester.widget<TextField>(port).enabled, isFalse);
    expect(tester.widget<TextField>(port).controller!.text, '17600');

    await tester.tap(editorSwitch());
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(port).enabled, isTrue);
    await tester.enterText(port, '17601');
    await tester.tap(save());
    await tester.pumpAndSettle();
    expect(find.byType(LocalRelayEditor), findsNothing);
    expect(framework.preferences.get(AppPreferences.relayEnabled), isFalse);
    expect(framework.preferences.get(AppPreferences.relayPort), 17601);
    expect(services.relay.status, RelayStatus.off);
    expect(find.text('未开启；开启后本机其他工具可以获取坐标'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    services.dispose();
    await tester.pump();
  });
}
