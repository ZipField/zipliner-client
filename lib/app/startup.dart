import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:zipliner_client/l10n/app_strings.dart';

/// Render the first frame before loading preferences and creating services.
class ClientStartup extends StatefulWidget {
  const ClientStartup({super.key, required this.load});
  final Future<Widget> Function() load;

  @override
  State<ClientStartup> createState() => _ClientStartupState();
}

class _ClientStartupState extends State<ClientStartup> {
  Widget? _application;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final application = await widget.load();
      if (mounted) setState(() => _application = application);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          // 开发者-facing 的错误上下文，与日志同类，不翻译。
          context: ErrorDescription('初始化 Zipliner Client'),
        ),
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _application ??
      MaterialApp(
        title: 'Zipliner Client',
        debugShowCheckedModeBanner: false,
        // 自定义 delegates 会覆盖 MaterialApp 默认的 DefaultMaterialLocalizations
        //（仅支持 en）；缺了 Global delegates 时，中文环境下 AlertDialog 等
        // Material 组件取 MaterialLocalizations 会得到 null 并在构建时崩溃。
        localizationsDelegates: const [
          AppStringsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // 未支持系统语言回退中文（与服务层同一口径），见
        // [ziplinerSupportedLocales]。
        supportedLocales: ziplinerSupportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xff555b99),
        ),
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) {
                final strings = AppStrings.of(context);
                return AlertDialog(
                  title: Text(
                    _failed
                        ? strings.startupIncompleteTitle
                        : strings.startingTitle,
                  ),
                  content: SizedBox(
                    width: 360,
                    child: _failed
                        ? Text(strings.startupFailedBody)
                        : Row(
                            children: [
                              const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(child: Text(strings.loadingConfigBody)),
                            ],
                          ),
                  ),
                  actions: _failed
                      ? [
                          TextButton(
                            onPressed: _load,
                            child: Text(strings.retry),
                          ),
                        ]
                      : null,
                );
              },
            ),
          ),
        ),
      );
}
