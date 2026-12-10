import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app_preferences.dart';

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
      setState(() => _error = '端口需要在 1024 到 65535 之间');
      return;
    }
    Navigator.of(context).pop((enabled: _enabled, port: port));
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 420,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '开启后，本工具连上森空岛并开始接收坐标时，会把定位消息原样转给连接这个地址的本机工具。'
          '森空岛同一时间只允许一个连接，其他工具不要再直接连接森空岛。',
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('允许本机其他工具获取坐标')),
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
            labelText: '端口',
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
              label: '保存',
              icon: Icons.check,
              onPressed: _save,
            ),
          ],
        ),
      ],
    ),
  );
}
