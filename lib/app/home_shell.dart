import 'package:zipliner_client/app/app_scope.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'package:zipliner_client/features/settings/presentation/update_prompt.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';
import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/position/presentation/position_page.dart';
import 'package:zipliner_client/features/weak_network/weak_network_page.dart';
import 'package:zipliner_client/features/seam/seam_page.dart';
import 'package:zipliner_client/features/weak_network/weak_network_controller.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// 顶层导航。窄屏为底部导航栏，宽屏（桌面）自动切换为侧边导航栏。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  List<({String label, IconData icon, IconData selectedIcon})> _tabs(
    AppStrings strings,
  ) => [
    (
      label: strings.navCoordinates,
      icon: Icons.my_location_outlined,
      selectedIcon: Icons.my_location,
    ),
    (
      label: strings.navWeakNetwork,
      icon: Icons.network_check_outlined,
      selectedIcon: Icons.network_check,
    ),
    (
      label: strings.navSeam,
      icon: Icons.height_outlined,
      selectedIcon: Icons.height,
    ),
    (
      label: strings.navSettings,
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings,
    ),
  ];

  int _index = 0;
  bool _started = false;
  int _shownDriverHelp = 0;
  WeakNetworkController? _weakNetwork;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final monitor = _monitor = AppScope.of(context).monitor;
    if (Platform.isAndroid) monitor.addListener(_updateWakelock);
    WidgetsBinding.instance.addPostFrameCallback((_) => monitor.start());
    final services = AppScope.of(context);
    _weakNetwork = services.weakNetwork..addListener(_showDriverHelp);
    _updates = services.updates..addListener(_showPendingUpdate);
    _overlay = services.overlay;
    _overlay?.addListener(_showPendingUpdate);
    _updates!.startAutomaticChecks();
  }

  UpdateChecker? _updates;
  DesktopOverlay? _overlay;

  void _showDriverHelp() {
    final revision = _weakNetwork!.driverHelpRevision;
    if (!mounted || revision <= _shownDriverHelp) return;
    _shownDriverHelp = revision;
    final strings = AppStrings.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showTfDialog<void>(
        context,
        title: strings.driverLoadFailedTitle,
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: Text(_weakNetwork!.driverHelp)),
        ),
        actions: [TfDialogAction(label: strings.gotIt)],
      );
    });
  }

  void _showPendingUpdate() {
    final info = _updates?.available;
    if (!mounted ||
        info == null ||
        _updates!.checking ||
        _overlay?.active == true) {
      return;
    }
    presentUpdatePrompt(context, info, automatic: true);
  }

  PositionMonitor? _monitor;
  bool? _wakelock;

  /// Android：连接期间保持屏幕常亮（可在设置中关闭）。
  void _updateWakelock() {
    if (!mounted) return;
    final prefs = TfFramework.of(context).preferences;
    final monitor = _monitor!;
    final want =
        prefs.get(AppPreferences.keepScreenOn) &&
        (monitor.isConnected || monitor.position != null);
    if (_wakelock == want) return;
    _wakelock = want;
    WakelockPlus.toggle(enable: want).catchError((_) {});
  }

  @override
  void dispose() {
    _weakNetwork?.removeListener(_showDriverHelp);
    _updates?.removeListener(_showPendingUpdate);
    _overlay?.removeListener(_showPendingUpdate);
    _monitor?.removeListener(_updateWakelock);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs(AppStrings.of(context));
    final tab = tabs[_index];
    final page = switch (_index) {
      0 => const PositionPage(),
      1 => const WeakNetworkPage(),
      2 => const SeamPage(),
      _ => const TfSettingsList(),
    };
    // Material 3 宽屏使用侧边导航栏：顶部栏只应覆盖内容区，否则会压在侧栏上方。
    // 所以此时不把标题交给 TfScaffold，而是在内容区自己放一个标题行。
    final railLayout =
        TfDesign.of(context).id == Material3DesignSystem.systemId &&
        MediaQuery.sizeOf(context).width >=
            const Material3DesignSystem().railBreakpoint;
    return TfScaffold(
      title: railLayout ? null : tab.label,
      selectedIndex: _index,
      onDestinationSelected: (index) => setState(() => _index = index),
      destinations: [
        for (final t in tabs)
          TfNavDestination(
            icon: t.icon,
            selectedIcon: t.selectedIcon,
            label: t.label,
          ),
      ],
      body: railLayout ? _PaneWithTitle(title: tab.label, child: page) : page,
    );
  }
}

class _PaneWithTitle extends StatelessWidget {
  const _PaneWithTitle({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 64,
          // 与 TfListView 的内容列对齐：最大宽度 720（含左右各 16 的内边距）居中。
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        ),
      ],
    ),
  );
}
