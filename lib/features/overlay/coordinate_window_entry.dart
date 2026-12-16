import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:window_manager/window_manager.dart';

import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/position/models/position_connection.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/app/app_theme.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:zipliner_client/platform/desktop/game_window_locator.dart';
import 'package:zipliner_client/features/overlay/overlay_view.dart';

/// Display-only entry point. No account storage, API subscription, networking
/// helper, global shortcuts, app log, or single-instance mutex is initialized.
Future<void> runCoordinateWindow(List<String> arguments) async {
  if (arguments.length != 4) exit(2);
  final port = int.tryParse(arguments[1]);
  final parentPid = int.tryParse(arguments[3]);
  if (port == null || port < 1 || port > 65535 || parentPid == null) exit(2);
  await windowManager.ensureInitialized();
  await windowManager.hide();
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    port,
    timeout: const Duration(seconds: 5),
  );
  final input = StreamIterator(
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter()),
  );
  void send(Map<String, dynamic> message) =>
      socket.write('${jsonEncode(message)}\n');
  send({'hello': arguments[2]});
  if (!await input.moveNext().timeout(const Duration(seconds: 10))) exit(0);
  final first = jsonDecode(input.current) as Map<String, dynamic>;
  if (first['command'] != 'snapshot') exit(0);
  final initialPreferences = (first['preferences'] as Map)
      .cast<String, Object>();
  final framework = await TfFramework.initialize(
    designSystems: const [
      Material3DesignSystem(),
      LiquidGlassDesignSystem(warmUpShaders: false),
    ],
    store: TfMemoryPreferenceStore(initialPreferences),
  );
  final strings = appStringsForLocale(
    framework.preferences.get(TfPreferenceKeys.locale),
  );
  var locale = framework.preferences.get(TfPreferenceKeys.locale);
  final monitor = _DisplayMonitor(strings: strings)..update(first);
  final overlay = DesktopOverlay.window(
    framework.preferences,
    locator: GameWindowLocator(
      companionPid: parentPid,
      targetExecutable: () =>
          framework.preferences.get(AppPreferences.gameExecutable),
    ),
    onReturn: () => send({'event': 'return_main'}),
    strings: strings,
  );
  await overlay.updatePresentation(first);
  String? lastWarning;
  overlay.addListener(() {
    if (lastWarning == overlay.warning) return;
    lastWarning = overlay.warning;
    send({'event': 'warning', 'message': lastWarning});
  });
  await windowManager.setTitle(strings.overlayWindowTitle);
  await overlay.initialize();
  await overlay.open();
  runApp(
    TfApp(
      framework: framework,
      title: strings.overlayWindowTitle,
      home: Material(
        type: MaterialType.transparency,
        child: OverlayView(overlay: overlay, monitor: monitor),
      ),
      localizationsDelegates: const [AppStringsDelegate()],
      // 未支持系统语言回退中文（与服务层同一口径），见
      // [ziplinerSupportedLocales]。
      supportedLocales: ziplinerSupportedLocales,
      builder: (context, child) =>
          Theme(data: refineTheme(Theme.of(context)), child: child!),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => send({'event': 'ready'}));
  try {
    while (await input.moveNext()) {
      final message = jsonDecode(input.current) as Map<String, dynamic>;
      if (message['command'] == 'close') break;
      if (message['command'] != 'snapshot') continue;
      if (message['preferences'] case final Map values) {
        await framework.preferences.import(values.cast<String, Object?>());
        // 语言偏好随快照同步：更新本进程的服务层文案（浮窗标题、状态回
        // 退文案与跟随提示）；界面文案由 TfApp 按偏好自动切换。
        final preference = framework.preferences.get(TfPreferenceKeys.locale);
        if (preference != locale) {
          locale = preference;
          final updated = appStringsForLocale(preference);
          monitor.strings = updated;
          overlay.strings = updated;
          unawaited(windowManager.setTitle(updated.overlayWindowTitle));
        }
      }
      await overlay.updatePresentation(
        message,
        restyle: message.containsKey('preferences'),
      );
      monitor.update(message);
    }
  } finally {
    overlay.dispose();
    monitor.dispose();
    socket.destroy();
  }
  // EOF also closes the display if the parent crashes or exits.
  exit(0);
}

class _DisplayMonitor extends PositionMonitor {
  _DisplayMonitor({required AppStrings strings})
    : super(
        client: SklandClient(strings: strings),
        tokens: TokenRepository(MemoryTokenStore()),
        strings: strings,
      );

  void update(Map<String, dynamic> message) {
    final p = message['position'] as List?;
    position = p == null
        ? null
        : PositionSnapshot(
            (p[0] as num).toDouble(),
            (p[1] as num).toDouble(),
            (p[2] as num).toDouble(),
          );
    // 状态已在主进程按界面语言翻译好；不走重译构造器（显示进程没有
    // 语言切换流程）。
    setStatusFromSnapshot(
      message['status'] as String? ?? strings.statusDisconnected,
    );
    connection.transition(
      PositionPhase.values
              .where((phase) => phase.name == message['connectionPhase'])
              .firstOrNull ??
          (message['isError'] == true
              ? PositionPhase.failed
              : PositionPhase.idle),
    );
    connection.source =
        PositionSource.values
            .where((source) => source.name == message['connectionSource'])
            .firstOrNull ??
        PositionSource.direct;
    notifyListeners();
  }
}
