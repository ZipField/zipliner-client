import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/app/startup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // 回归：启动弹窗在中文（非 en）环境下曾因缺少 MaterialLocalizations
    // 而构建崩溃（MaterialLocalizations.of 的空断言）。固定 zh 复现该条件。
    TestWidgetsFlutterBinding.instance.platformDispatcher
      ..localeTestValue = const Locale('zh')
      ..localesTestValue = const [Locale('zh')];
  });

  testWidgets('renders while initialization is pending and then swaps to app', (
    tester,
  ) async {
    final pending = Completer<Widget>();
    var loads = 0;
    await tester.pumpWidget(
      ClientStartup(
        load: () {
          loads++;
          return pending.future;
        },
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(loads, 1, reason: 'loading starts after the first frame');

    pending.complete(const MaterialApp(home: Text('Ready')));
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('shows retry after initialization fails', (tester) async {
    final attempts = <Completer<Widget>>[];
    var loads = 0;
    // 只吞掉故意注入的启动失败 StateError；其他异常（例如组件构建崩溃）
    // 仍交给默认处理器，让测试失败。
    final originalErrorHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is StateError) return;
      originalErrorHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalErrorHandler);

    await tester.pumpWidget(
      ClientStartup(
        load: () {
          loads++;
          final request = Completer<Widget>();
          attempts.add(request);
          return request.future;
        },
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    attempts.single.completeError(StateError('startup failed'));
    await tester.pumpAndSettle();
    expect(find.byType(TextButton), findsOneWidget);

    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(loads, 2);
    attempts.last.complete(const MaterialApp(home: Text('Recovered')));
    await tester.pumpAndSettle();
    expect(find.text('Recovered'), findsOneWidget);
  });
}
