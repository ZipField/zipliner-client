import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/seam/seam_recording.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';

import '../../support/fake_adapter.dart';
import '../../support/position_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('悬浮窗按开关决定是否显示蹭缝记录', () async {
    final fw = await TfFramework.initialize(
      designSystems: const [Material3DesignSystem()],
      store: TfMemoryPreferenceStore(),
      settingsBuilder: (_) => [],
    );
    await fw.preferences.set(AppPreferences.overlaySeamVisible, false);

    final socket = FakeSocket();
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = FakeAdapter(sklandResponder);
    final monitor = PositionMonitor(
      client: SklandClient(dio: dio),
      tokens: TokenRepository(MemoryTokenStore(const [token])),
      socketFactory: () => socket,
    );
    final run = monitor.start();
    await pumpUntil(() => monitor.isConnected);
    socket.push(0, 100, 0);
    await pumpUntil(() => monitor.position != null);

    final seam = SeamRecorder(monitor, preparation: Duration.zero);
    final overlay = DesktopOverlay(fw.preferences);
    overlay.attachSeam(seam);
    seam.start(null);
    socket.push(0, 100, 0);
    await pumpUntil(() => seam.recording);
    socket.push(0, 101, 0);

    // 开关关闭：记录中悬浮窗也不显示蹭缝内容。
    expect(seam.readout, isNotEmpty);
    expect(overlay.seamReadout, isEmpty);

    // 打开开关后，下一条坐标刷新即显示。
    await fw.preferences.set(AppPreferences.overlaySeamVisible, true);
    socket.push(0, 102, 0);
    expect(overlay.seamReadout, isNotEmpty);

    // 再次关闭后恢复只显示坐标。
    await fw.preferences.set(AppPreferences.overlaySeamVisible, false);
    socket.push(0, 103, 0);
    expect(overlay.seamReadout, isEmpty);

    seam.stop();
    monitor.dispose();
    overlay.dispose();
    await run;
  });
}
