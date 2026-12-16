import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/seam/seam_chart.dart';
import 'package:zipliner_client/features/seam/seam_geometry.dart';
import 'package:zipliner_client/features/seam/seam_trace.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  final fw = await TfFramework.initialize(
    designSystems: [Material3DesignSystem()],
    store: TfMemoryPreferenceStore(),
  );
  tester.platformDispatcher
    ..localeTestValue = const Locale('zh')
    ..localesTestValue = const [Locale('zh')];
  await tester.pumpWidget(
    TfApp(
      framework: fw,
      localizationsDelegates: const [AppStringsDelegate()],
      supportedLocales: const [Locale('en'), Locale('zh')],
      home: Scaffold(body: Center(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('曲线悬停显示读数浮层，移开消失', (tester) async {
    final points = <SeamPoint>[
      for (var i = 0; i < 20; i++)
        (
          elapsed: Duration(seconds: i),
          height: i * 0.1,
          recentClimbRate: 0.1,
          marked: false,
          gap: false,
        ),
    ];
    await _pump(
      tester,
      SizedBox(width: 420, height: 400, child: SeamChart(points: points)),
    );
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsNothing);

    final chart = tester.getTopLeft(find.byType(SeamChart));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: chart + const Offset(210, 180));
    addTearDown(gesture.removePointer);
    await gesture.moveTo(chart + const Offset(210, 180));
    await tester.pumpAndSettle();
    // 读数浮层出现：时间与高度值。
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsOneWidget);
    expect(find.textContaining(':'), findsWidgets);

    // 移开后浮层消失。
    await gesture.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsNothing);
  });

  testWidgets('速度视图悬停读数与汇总同一精度：慢速四位小数', (tester) async {
    final points = <SeamPoint>[
      for (var i = 0; i < 20; i++)
        (
          elapsed: Duration(seconds: i),
          height: i * 0.001,
          recentClimbRate: 0.0024,
          marked: false,
          gap: false,
        ),
    ];
    await _pump(
      tester,
      SizedBox(width: 420, height: 400, child: SeamChart(points: points)),
    );
    await tester.tap(find.text('近 1 分钟均速'));
    await tester.pumpAndSettle();

    final chart = tester.getTopLeft(find.byType(SeamChart));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: chart + const Offset(210, 180));
    addTearDown(gesture.removePointer);
    await gesture.moveTo(chart + const Offset(210, 180));
    await tester.pumpAndSettle();
    // 0.0024 与汇总一致显示四位（旧实现固定三位会丢成 0.002）。
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsOneWidget);
    expect(find.text('0.0024'), findsOneWidget);
    expect(find.text('0.002'), findsNothing);
  });

  testWidgets('速度视图悬停读数：常速三位小数', (tester) async {
    final points = <SeamPoint>[
      for (var i = 0; i < 20; i++)
        (
          elapsed: Duration(seconds: i),
          height: i * 0.1,
          recentClimbRate: 0.123,
          marked: false,
          gap: false,
        ),
    ];
    await _pump(
      tester,
      SizedBox(width: 420, height: 400, child: SeamChart(points: points)),
    );
    await tester.tap(find.text('近 1 分钟均速'));
    await tester.pumpAndSettle();

    final chart = tester.getTopLeft(find.byType(SeamChart));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: chart + const Offset(210, 180));
    addTearDown(gesture.removePointer);
    await gesture.moveTo(chart + const Offset(210, 180));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsOneWidget);
    expect(find.text('0.123'), findsOneWidget);
  });

  testWidgets('岩缝属性视图悬停读数显示五条线', (tester) async {
    final points = <SeamPoint>[
      (
        elapsed: Duration.zero,
        height: 100,
        recentClimbRate: null,
        marked: false,
        gap: false,
      ),
      (
        elapsed: const Duration(seconds: 20),
        height: 102,
        recentClimbRate: 0.1,
        marked: false,
        gap: false,
      ),
    ];
    final geometry = <SeamGeometryPoint>[
      for (var i = 0; i <= 20; i++)
        (
          elapsed: Duration(seconds: i),
          leftFaceInclinationDeg: 85,
          rightFaceInclinationDeg: 80,
          faceInclinationDeg: null,
          seamDihedralAngleDeg: 120,
          seamPlanViewAngleDeg: 118,
          seamInclinationDeg: 45,
          fitType: SeamFitType.dualFace,
        ),
    ];
    await _pump(
      tester,
      SizedBox(
        width: 420,
        height: 400,
        child: SeamChart(points: points, geometry: geometry),
      ),
    );

    // 切到岩缝属性视图。
    await tester.tap(find.text('岩缝属性'));
    await tester.pumpAndSettle();

    // 图例五条线：坡度组三条 + 夹角组两条。
    expect(find.text('左面坡度'), findsOneWidget);
    expect(find.text('右面坡度'), findsOneWidget);
    expect(find.text('岩缝坡度'), findsOneWidget);
    expect(find.text('岩缝二面角'), findsOneWidget);
    expect(find.text('岩缝俯视角'), findsOneWidget);

    final chart = tester.getTopLeft(find.byType(SeamChart));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: chart + const Offset(210, 180));
    addTearDown(gesture.removePointer);
    await gesture.moveTo(chart + const Offset(210, 180));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsOneWidget);
    // 五条线都有读数（按序：左面/右面/岩缝坡度/二面角/俯视角）。
    expect(find.text('120.0°'), findsOneWidget);
    expect(find.text('118.0°'), findsOneWidget);
    expect(find.text('45.0°'), findsOneWidget);
  });

  testWidgets('混合单/双面段：图例同时标注两种口径，读数逐段标注', (tester) async {
    final points = <SeamPoint>[
      (
        elapsed: Duration.zero,
        height: 100,
        recentClimbRate: null,
        marked: false,
        gap: false,
      ),
      (
        elapsed: const Duration(seconds: 20),
        height: 102,
        recentClimbRate: 0.1,
        marked: false,
        gap: false,
      ),
    ];
    // 前 10 秒双面段、后 10 秒单面段（点按缝）。
    final geometry = <SeamGeometryPoint>[
      for (var i = 0; i <= 10; i++)
        (
          elapsed: Duration(seconds: i),
          leftFaceInclinationDeg: 85.0,
          rightFaceInclinationDeg: 80.0,
          faceInclinationDeg: null,
          seamDihedralAngleDeg: 120.0,
          seamPlanViewAngleDeg: 118.0,
          seamInclinationDeg: 45.0,
          fitType: SeamFitType.dualFace,
        ),
      for (var i = 11; i <= 20; i++)
        (
          elapsed: Duration(seconds: i),
          leftFaceInclinationDeg: null,
          rightFaceInclinationDeg: null,
          faceInclinationDeg: 85.0,
          seamDihedralAngleDeg: null,
          seamPlanViewAngleDeg: null,
          seamInclinationDeg: 45.0,
          fitType: SeamFitType.singleFace,
        ),
    ];
    await _pump(
      tester,
      SizedBox(
        width: 420,
        height: 400,
        child: SeamChart(points: points, geometry: geometry),
      ),
    );
    await tester.tap(find.text('岩缝属性'));
    await tester.pumpAndSettle();

    // 图例反映混合内容：双面名称与单面名称并列，而不是整图切换。
    expect(find.text('左面坡度/岩壁坡度'), findsOneWidget);
    expect(find.text('岩缝坡度/爬升方向坡度估计'), findsOneWidget);
    expect(find.text('右面坡度'), findsOneWidget);
    expect(find.text('岩缝二面角'), findsOneWidget);
    expect(find.text('岩缝俯视角'), findsOneWidget);
    expect(find.text('岩壁坡度'), findsNothing);
    expect(find.text('爬升方向坡度估计'), findsNothing);

    final chart = tester.getTopLeft(find.byType(SeamChart));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: chart + const Offset(210, 180));
    addTearDown(gesture.removePointer);

    // 悬停单面段（后半）：读数用岩壁/爬升估计名，夹角行无值。
    await gesture.moveTo(chart + const Offset(310, 180));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seam-chart-readout')), findsOneWidget);
    expect(find.text('岩壁坡度'), findsOneWidget);
    expect(find.text('爬升方向坡度估计'), findsOneWidget);
    expect(find.text('左面坡度'), findsNothing);

    // 悬停双面段（前半）：读数用左右面名。
    await gesture.moveTo(chart + const Offset(120, 180));
    await tester.pumpAndSettle();
    expect(find.text('左面坡度'), findsOneWidget);
    expect(find.text('右面坡度'), findsNWidgets(2));
    expect(find.text('岩缝坡度'), findsOneWidget);
    expect(find.text('岩壁坡度'), findsNothing);
  });
}
