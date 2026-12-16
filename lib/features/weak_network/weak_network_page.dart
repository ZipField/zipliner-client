import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/features/weak_network/weak_hotkey.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/weak_network/weak_network_risk_dialog.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class WeakNetworkPage extends StatelessWidget {
  const WeakNetworkPage({super.key});

  Future<void> _setEnabled(BuildContext context, bool value) async {
    final controller = AppScope.of(context).weakNetwork;
    await controller.setEnabled(
      value,
      confirmRisk: () => showWeakNetworkRiskDialog(context),
    );
  }

  Future<void> _editMaximum(BuildContext context) async {
    final controller = AppScope.of(context).weakNetwork;
    final strings = AppStrings.of(context);
    final value = await showTfDialog<double>(
      context,
      title: strings.wnMaximumTitle,
      content: _MaximumEditor(initial: controller.maximum),
      actions: [TfDialogAction(label: strings.cancel)],
    );
    if (value != null) await controller.setMaximum(value);
  }

  Future<void> _editHotkey(BuildContext context, bool toggle) async {
    final services = AppScope.of(context);
    final controller = services.weakNetwork;
    final strings = AppStrings.of(context);
    final wasSuspended = controller.hotkeys.suspended;
    controller.hotkeys.suspended = true;
    final overlay = services.overlay;
    final wasPaused = overlay?.hotkeyPaused ?? false;
    if (overlay != null) overlay.hotkeyPaused = true;
    try {
      final binding = await showTfDialog<WeakHotkey>(
        context,
        title: toggle
            ? strings.wnToggleHotkeyTitle
            : strings.wnReleaseHotkeyTitle,
        content: const _ChordCapture(),
        actions: [TfDialogAction(label: strings.cancel)],
      );
      if (binding == null || !context.mounted) return;
      final prefs = TfFramework.of(context).preferences;
      if (overlay != null &&
          binding.overlapsSingleKey(AppPreferences.hotkeyOf(prefs).key)) {
        showTfToast(
          context,
          strings.wnHotkeyUsedByOverlay,
          type: TfToastType.warning,
        );
        return;
      }
      await controller.setHotkey(toggle: toggle, binding: binding);
    } catch (error) {
      if (context.mounted) {
        showTfToast(context, error.toString(), type: TfToastType.error);
      }
    } finally {
      controller.hotkeys.suspended = wasSuspended;
      if (overlay != null) overlay.hotkeyPaused = wasPaused;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).weakNetwork;
    final strings = AppStrings.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TfListView(
        children: [
          TfSection(
            title: strings.wnSectionTitle,
            footer: controller.supported
                ? strings.wnSectionFooterSupported
                : strings.wnSectionFooterUnsupported,
            children: [
              TfListTile(
                leading: const Icon(Icons.network_check),
                title: Text(strings.wnEnableTitle),
                subtitle: Text(controller.status),
                trailing: Switch(
                  value: controller.enabled,
                  onChanged: controller.supported && !controller.restoringDirect
                      ? (value) => _setEnabled(context, value)
                      : null,
                ),
              ),
              TfListTile(
                title: Text(strings.wnReleaseTitle),
                subtitle: Text(strings.wnReleaseSubtitle),
                trailing: TfButton(
                  label: strings.wnReleaseTitle,
                  onPressed: controller.enabled && controller.ready
                      ? controller.releaseBacklog
                      : null,
                ),
              ),
              TfListTile(
                title: Text(strings.wnMaximumTitle),
                subtitle: Text(strings.wnMaximumSubtitle),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(strings.seconds(controller.maximum.round())),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                onTap: controller.supported
                    ? () => _editMaximum(context)
                    : null,
              ),
              TfListTile(
                title: Text(strings.wnHowToConnect),
                subtitle: Text(strings.wnHowToConnectBody),
              ),
              TfListTile(
                title: Text(strings.wnShowOverlayTitle),
                trailing: Switch(
                  value: controller.showOverlay,
                  onChanged: controller.supported
                      ? controller.setShowOverlay
                      : null,
                ),
              ),
            ],
          ),
          TfSection(
            title: strings.wnHotkeysSection,
            children: [
              TfListTile(
                title: Text(strings.wnToggleFeature),
                subtitle: Text(controller.toggleHotkey.label),
                trailing: const Icon(Icons.keyboard_outlined),
                onTap: controller.supported
                    ? () => _editHotkey(context, true)
                    : null,
              ),
              TfListTile(
                title: Text(strings.wnReleaseTitle),
                subtitle: Text(controller.releaseHotkey.label),
                trailing: const Icon(Icons.keyboard_outlined),
                onTap: controller.supported
                    ? () => _editHotkey(context, false)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MaximumEditor extends StatefulWidget {
  const _MaximumEditor({required this.initial});
  final double initial;

  @override
  State<_MaximumEditor> createState() => _MaximumEditorState();
}

class _MaximumEditorState extends State<_MaximumEditor> {
  late double _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(strings.seconds(_value.round())),
        TfSlider(
          value: _value,
          min: 10,
          max: 30,
          divisions: 20,
          onChanged: (value) => setState(() => _value = value),
        ),
        TfButton(
          label: strings.save,
          onPressed: () => Navigator.of(context).pop(_value),
        ),
      ],
    );
  }
}

class _ChordCapture extends StatefulWidget {
  const _ChordCapture();
  @override
  State<_ChordCapture> createState() => _ChordCaptureState();
}

class _ChordCaptureState extends State<_ChordCapture> {
  final _focus = FocusNode();
  bool _unsupported = false;
  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final binding = WeakHotkey.fromEvent(event);
    if (binding == null) {
      setState(() => _unsupported = true);
    } else {
      Navigator.of(context).pop(binding);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          _unsupported ? strings.wnCaptureHint : strings.wnCapturePrompt,
        ),
      ),
    );
  }
}
