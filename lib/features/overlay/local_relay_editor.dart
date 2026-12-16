import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class LocalRelayEditor extends StatefulWidget {
  const LocalRelayEditor({
    super.key,
    required this.enabled,
    required this.port,
  });

  final bool enabled;
  final int port;

  @override
  State<LocalRelayEditor> createState() => _LocalRelayEditorState();
}

class _LocalRelayEditorState extends State<LocalRelayEditor> {
  late final TextEditingController _port = TextEditingController(
    text: widget.port.toString(),
  );
  late bool _enabled = widget.enabled;
  String? _error;

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  void _save() {
    final port = int.tryParse(_port.text.trim());
    if (port == null || !AppPreferences.relayPort.accepts(port)) {
      setState(() => _error = AppStrings.of(context).portRangeError);
      return;
    }
    Navigator.of(context).pop((enabled: _enabled, port: port));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.relayEditorDescription),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text(strings.relayAllowOthers)),
              TfSwitch(
                value: _enabled,
                onChanged: (value) => setState(() {
                  _enabled = value;
                  _error = null;
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _port,
            enabled: !_enabled,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: strings.portLabel,
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TfButton(
                label: strings.save,
                icon: Icons.check,
                onPressed: _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
