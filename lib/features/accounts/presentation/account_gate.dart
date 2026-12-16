import 'package:zipliner_client/app/app_scope.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:zipliner_client/app/app_services.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/app/home_shell.dart';
import 'package:zipliner_client/features/accounts/application/client_accounts.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class AccountGate extends StatefulWidget {
  const AccountGate({super.key});
  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> with WindowListener {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  AppServices? _services;
  bool _closing = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_services != null) return;
    _services = AppScope.of(context);
    if (Platform.isWindows) {
      windowManager.addListener(this);
      unawaited(windowManager.setPreventClose(true));
    }
    // Network restoration and the display process must not delay the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing) return;
      unawaited(_initialize());
    });
  }

  Future<void> _initialize() async {
    final watch = Stopwatch()..start();
    await Future.wait<void>([
      if (_services!.accounts != null) _services!.accounts!.initialize(),
      () async {
        try {
          await _services!.overlay?.initialize();
        } catch (error, stack) {
          AppLog.instance.error('悬浮窗初始化失败', error, stack);
        }
      }(),
    ]);
    AppLog.instance.info('后台初始化完成：${watch.elapsedMilliseconds} ms');
  }

  @override
  void onWindowClose() {
    if (Platform.isWindows) unawaited(_exit());
  }

  Future<void> _exit() async {
    if (_closing || !mounted) return;
    _closing = true;
    final strings = AppStrings.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(strings.exitingTitle),
          content: SizedBox(
            width: 360,
            child: Row(
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 20),
                Expanded(child: Text(strings.exitingBody)),
              ],
            ),
          ),
        ),
      ),
    );
    unawaited(navigator.push(progress));
    // Paint the progress dialog before beginning any native cleanup work.
    await WidgetsBinding.instance.endOfFrame;
    final watch = Stopwatch()..start();
    try {
      await Future.wait<void>([
        _services!.weakNetwork.shutdown(),
        () async {
          try {
            await _services!.monitor.disconnect();
          } catch (error, stack) {
            AppLog.instance.error('退出时断开定位失败', error, stack);
          }
        }(),
      ]);
    } catch (error) {
      if (!mounted) return;
      if (progress.isActive) navigator.removeRoute(progress);
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.driverExitIncompleteTitle),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Text(strings.driverExitIncompleteBody(error.toString())),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(strings.stayInClient),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(strings.exitAndRebootLater),
            ),
          ],
        ),
      );
      if (leave != true) {
        _closing = false;
        return;
      }
    }
    // Preserve the saved visibility setting while closing the child process.
    try {
      await _services!.overlay?.shutdown();
    } catch (error, stack) {
      AppLog.instance.error('退出时关闭坐标悬浮窗失败', error, stack);
      // The display also exits when it detects its parent has terminated.
    }
    AppLog.instance.info('退出清理完成：${watch.elapsedMilliseconds} ms');
    // Let WM_CLOSE destroy the window and engine before the message loop exits.
    // window_manager.destroy() only posts WM_QUIT on Windows.
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  @override
  void dispose() {
    if (Platform.isWindows) windowManager.removeListener(this);
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = AppScope.of(context).accounts;
    if (accounts == null) return const HomeShell();
    final strings = AppStrings.of(context);
    return ListenableBuilder(
      listenable: accounts,
      builder: (context, _) {
        if (accounts.initialized && accounts.mode != ClientAccountMode.choose) {
          return HomeShell(key: ValueKey(accounts.profileId));
        }
        return Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Zipliner Client',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 16),
                    Text(strings.gateIntro),
                    const SizedBox(height: 24),
                    if (accounts.initialized) ...[
                      TextField(
                        controller: _identifier,
                        enabled: !accounts.busy,
                        decoration: InputDecoration(
                          labelText: strings.fieldEmailOrUsername,
                        ),
                        autofillHints: const [AutofillHints.username],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        enabled: !accounts.busy,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: strings.fieldPassword,
                        ),
                        autofillHints: const [AutofillHints.password],
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: accounts.busy
                            ? null
                            : () async {
                                await accounts.login(
                                  _identifier.text,
                                  _password.text,
                                );
                                _password.clear();
                              },
                        child: Text(strings.signInZipliner),
                      ),
                      TextButton(
                        onPressed: accounts.busy ? null : accounts.enterGuest,
                        child: Text(strings.useLocalMode),
                      ),
                    ],
                    if (accounts.error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          accounts.error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (!accounts.initialized && accounts.busy)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 12),
                            Text(strings.startingWait),
                          ],
                        ),
                      ),
                    if (!accounts.initialized && !accounts.busy)
                      FilledButton(
                        onPressed: accounts.initialize,
                        child: Text(strings.retryLoadLocalProfile),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
