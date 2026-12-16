import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/l10n/app_strings.dart';

const _acknowledged = TfPreferenceKey<bool>(
  'network.riskAcknowledged',
  defaultValue: false,
);

Future<bool> showWeakNetworkRiskDialog(BuildContext context) async {
  final preferences = TfFramework.of(context).preferences;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (_) => _RiskDialog(wait: !preferences.get(_acknowledged)),
  );
  if (accepted != true) return false;
  // Remember only an affirmative click, never a dismissal or elapsed countdown.
  await preferences.set(_acknowledged, true);
  return true;
}

class _RiskDialog extends StatefulWidget {
  const _RiskDialog({required this.wait});

  final bool wait;

  @override
  State<_RiskDialog> createState() => _RiskDialogState();
}

class _RiskDialogState extends State<_RiskDialog> {
  final _elapsed = Stopwatch();
  Timer? _timer;

  int get _remaining => widget.wait
      ? ((5000 - _elapsed.elapsedMilliseconds) / 1000).ceil().clamp(0, 5)
      : 0;

  @override
  void initState() {
    super.initState();
    if (widget.wait) {
      _elapsed.start();
      _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (_remaining == 0) timer.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _elapsed.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    final bold = const TextStyle(fontWeight: FontWeight.bold);
    final warning = bold.copyWith(color: theme.colorScheme.error);
    final remaining = _remaining;
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 520),
      title: Text(strings.riskDialogTitle),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: strings.riskBody1),
                TextSpan(text: strings.riskBoldAdmin, style: bold),
                TextSpan(text: strings.riskBody2),
                TextSpan(text: strings.riskWarning1, style: warning),
                TextSpan(text: strings.riskBody3),
                TextSpan(text: strings.riskBoldAuto, style: bold),
                TextSpan(text: strings.riskBody4),
                TextSpan(text: strings.riskBoldOff, style: bold),
                TextSpan(text: strings.riskBody5),
                TextSpan(text: strings.riskWarning2, style: warning),
                TextSpan(text: strings.riskBody6),
                TextSpan(text: strings.riskBoldNoOfficial, style: bold),
                const TextSpan(text: '\n\n'),
                TextSpan(text: strings.riskBoldDecide, style: bold),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: remaining > 0
              ? null
              : () {
                  if (_remaining == 0) Navigator.of(context).pop(true);
                },
          child: Text(
            remaining > 0
                ? strings.riskAcknowledgeCountdown(remaining)
                : strings.riskAcknowledge,
          ),
        ),
      ],
    );
  }
}
