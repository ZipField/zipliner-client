import 'package:zipliner_client/app/app_scope.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:zipliner_client/features/position/connections/local_coordinate_relay.dart';
import 'package:zipliner_client/platform/desktop/game_window_picker.dart';
import 'package:zipliner_client/features/overlay/follow_placement.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/app/app_theme.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/widgets/section_body.dart';
import 'package:zipliner_client/shared/formatting/coordinates.dart';

import 'target_coordinate_editor.dart';
import 'hotkey_capture.dart';
import 'local_relay_editor.dart';

class OverlaySection extends StatelessWidget {
  const OverlaySection({super.key, required this.overlay, required this.prefs});

  final DesktopOverlay overlay;
  final TfPreferencesController prefs;

  Future<void> _captureHotkey(BuildContext context) async {
    final weakNetwork = AppScope.of(context).weakNetwork;
    final strings = AppStrings.of(context);
    final wasSuspended = weakNetwork.hotkeys.suspended;
    final wasPaused = overlay.hotkeyPaused;
    weakNetwork.hotkeys.suspended = true;
    overlay.hotkeyPaused = true;
    final ({PhysicalKeyboardKey key, String label})? result;
    try {
      result = await showTfDialog<({PhysicalKeyboardKey key, String label})>(
        context,
        title: strings.setHotkey,
        content: const HotkeyCapture(),
        actions: [TfDialogAction(label: strings.cancel)],
      );
    } finally {
      overlay.hotkeyPaused = wasPaused;
      weakNetwork.hotkeys.suspended = wasSuspended;
    }
    if (result == null || !context.mounted) return;
    if (weakNetwork.supported &&
        [
          weakNetwork.toggleHotkey,
          weakNetwork.releaseHotkey,
        ].any((binding) => binding.overlapsSingleKey(result!.key))) {
      showTfToast(
        context,
        AppStrings.of(context).wnHotkeyUsedByWeakNetwork,
        type: TfToastType.warning,
      );
      return;
    }
    await AppPreferences.setHotkey(prefs, result.key, result.label);
    overlay.registerHotkey();
  }

  /// 悬浮窗独立显示，主界面始终保留。
  Future<void> _open(BuildContext context) async {
    if (!prefs.get(AppPreferences.overlayHintShown)) {
      final strings = AppStrings.of(context);
      final hotkey = AppPreferences.hotkeyOf(prefs).label;
      final follow = overlay.follow;
      await showTfAlert(
        context,
        title: strings.overlayHintTitle,
        message:
            strings.overlayHintBody(hotkey) +
            (follow
                ? strings.overlayHintFollowSuffix
                : strings.overlayHintDragSuffix),
        buttonLabel: strings.gotIt,
      );
      await prefs.set(AppPreferences.overlayHintShown, true);
    }
    await overlay.open();
  }

  Future<void> _choosePosition(BuildContext context) async {
    final strings = AppStrings.of(context);
    final current = AppPreferences.position(prefs);
    final chosen = await showTfActionSheet<FollowPosition>(
      context,
      title: strings.displayPositionTitle,
      actions: [
        for (final p in FollowPosition.values)
          TfSheetAction(
            label: p.label(strings),
            value: p,
            icon: p == current ? Icons.check : null,
          ),
      ],
    );
    if (chosen == null) return;
    await prefs.set(AppPreferences.followPosition, chosen.name);
    await overlay.refresh();
  }

  Future<void> _editTarget(BuildContext context) async {
    final strings = AppStrings.of(context);
    final result =
        await showTfDialog<({bool clear, double x, double y, double z})>(
          context,
          title: strings.targetCoordinateTitle,
          content: TargetCoordinateEditor(
            initial: AppPreferences.target(prefs),
          ),
          actions: [TfDialogAction(label: strings.cancel)],
        );
    if (result == null) return;
    if (result.clear) {
      await AppPreferences.clearTarget(prefs);
    } else {
      await AppPreferences.setTarget(prefs, (
        x: result.x,
        y: result.y,
        z: result.z,
      ));
    }
    await overlay.refresh();
  }

  Future<void> _editRelay(BuildContext context) async {
    final strings = AppStrings.of(context);
    final relay = AppScope.of(context).relay;
    final result = await showTfDialog<({bool enabled, int port})>(
      context,
      title: strings.localRelayTitle,
      content: LocalRelayEditor(
        enabled: prefs.get(AppPreferences.relayEnabled),
        port: prefs.get(AppPreferences.relayPort),
      ),
      actions: [TfDialogAction(label: strings.cancel)],
    );
    if (result == null || !context.mounted) return;
    await prefs.set(AppPreferences.relayEnabled, result.enabled);
    await prefs.set(AppPreferences.relayPort, result.port);
    relay.configure(enabled: result.enabled, port: result.port);
  }

  String _relaySubtitle(LocalCoordinateRelay relay, AppStrings strings) =>
      switch (relay.status) {
        RelayStatus.off => strings.relayOff,
        RelayStatus.portInUse => strings.relayPortInUse(relay.port),
        RelayStatus.failed => strings.relayPortFailed(relay.port),
        RelayStatus.waiting || RelayStatus.listening => relay.address,
      };

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final hotkey = AppPreferences.hotkeyOf(prefs);
    final follow = prefs.get(AppPreferences.followGame);
    final position = AppPreferences.position(prefs);
    final offset = AppPreferences.offset(prefs, position);
    final target = AppPreferences.target(prefs);
    final warnings = [?overlay.hotkeyWarning, ?overlay.warning];

    Widget slider(
      String label,
      double value,
      bool negative,
      void Function(double) onChanged,
    ) => SectionBody(
      vertical: 4,
      child: Row(
        children: [
          SizedBox(width: 72, child: Text(label)),
          Expanded(
            child: TfSlider(
              value: value.clamp(negative ? -500 : 0, 500).toDouble(),
              min: negative ? -500 : 0,
              max: 500,
              divisions: negative ? 100 : 50,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 48,
            child: Text(
              value.round().toString(),
              textAlign: TextAlign.right,
              style: AppFonts.monoStyle(null),
            ),
          ),
        ],
      ),
    );

    return TfSection(
      title: strings.overlaySectionTitle,
      footer: strings.overlaySectionFooter(hotkey.label),
      children: [
        TfListTile(
          leading: const Icon(Icons.picture_in_picture_alt_outlined),
          title: Text(strings.showCoordinatesInOverlay),
          trailing: TfSwitch(
            value: overlay.active,
            onChanged: (value) async {
              if (value) {
                await _open(context);
              } else {
                await overlay.close();
              }
            },
          ),
        ),
        TfListTile(
          leading: const Icon(Icons.flag_outlined),
          title: Text(strings.targetCoordinateTitle),
          subtitle: Text(
            target == null
                ? strings.targetNotSet
                : strings.targetSet(
                    formatUpTo5(target.x),
                    formatUpTo5(target.y),
                    formatUpTo5(target.z),
                  ),
          ),
          trailing: TfButton.secondary(
            label: target == null ? strings.setup : strings.edit,
            onPressed: () => _editTarget(context),
          ),
        ),
        TfListTile(
          leading: const Icon(Icons.hub_outlined),
          title: Text(strings.localRelayTitle),
          subtitle: Text(_relaySubtitle(AppScope.of(context).relay, strings)),
          trailing: TfButton.secondary(
            label: strings.setup,
            onPressed: () => _editRelay(context),
          ),
        ),
        TfListTile(
          leading: const Icon(Icons.keyboard_outlined),
          title: Text(strings.hotkeyTitle),
          subtitle: Text(hotkey.label, style: AppFonts.monoStyle(null)),
          trailing: TfButton.secondary(
            label: strings.setHotkey,
            onPressed: () => _captureHotkey(context),
          ),
        ),
        if (overlay.followSupported) ...[
          TfListTile(
            leading: const Icon(Icons.window_outlined),
            title: Text(strings.gameWindowTitle),
            subtitle: Text(
              prefs
                  .get(AppPreferences.gameExecutable)
                  .split(RegExp(r'[\\/]'))
                  .last,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final target = await chooseGameWindow(
                context,
                prefs.get(AppPreferences.gameExecutable),
              );
              if (target == null || !context.mounted) return;
              try {
                await AppScope.of(context).weakNetwork
                    .setTargetExecutable(target);
                await overlay.refresh();
              } catch (error) {
                if (context.mounted) {
                  showTfToast(
                    context,
                    strings.switchWindowFailed(error.toString()),
                    type: TfToastType.error,
                  );
                }
              }
            },
          ),
          TfListTile(
            leading: const Icon(Icons.filter_center_focus),
            title: Text(strings.followGameWindow),
            subtitle: Text(strings.followGameWindowSubtitle),
            trailing: TfSwitch(
              value: follow,
              onChanged: (value) async {
                await prefs.set(AppPreferences.followGame, value);
                await overlay.refresh();
              },
            ),
          ),
          if (follow) ...[
            TfListTile(
              leading: const Icon(Icons.open_with),
              title: Text(strings.displayPositionTitle),
              subtitle: Text(position.label(strings)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _choosePosition(context),
            ),
            slider(
              strings.offsetHorizontal,
              offset.h,
              position.allowsNegativeHorizontal,
              (v) => AppPreferences.setOffset(
                prefs,
                position,
                h: v.roundToDouble(),
              ),
            ),
            slider(
              strings.offsetVertical,
              offset.v,
              position.allowsNegativeVertical,
              (v) => AppPreferences.setOffset(
                prefs,
                position,
                v: v.roundToDouble(),
              ),
            ),
          ],
        ],
        for (final w in warnings)
          SectionBody(
            child: TfBanner(type: TfToastType.warning, message: w),
          ),
      ],
    );
  }
}
