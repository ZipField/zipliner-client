import 'package:flutter/material.dart';

import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/platform/desktop/game_window_locator.dart';

Future<String?> chooseGameWindow(BuildContext context, String selected) =>
    showDialog<String>(
      context: context,
      builder: (_) => _GameWindowPicker(selected: selected),
    );

class _GameWindowPicker extends StatefulWidget {
  const _GameWindowPicker({required this.selected});
  final String selected;
  @override
  State<_GameWindowPicker> createState() => _GameWindowPickerState();
}

class _GameWindowPickerState extends State<_GameWindowPicker> {
  final _locator = GameWindowLocator();
  late List<GameWindowChoice> _windows = _locator.visibleWindows();
  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(strings.pickGameWindow)),
          IconButton(
            tooltip: strings.refreshWindowList,
            onPressed: () =>
                setState(() => _windows = _locator.visibleWindows()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        height: 400,
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(strings.pickGameWindowDescription),
            ),
            ListTile(
              title: Text(strings.endfieldDefault),
              trailing: widget.selected.toLowerCase() == 'endfield.exe'
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, 'Endfield.exe'),
            ),
            const Divider(),
            if (_windows.isEmpty) Text(strings.noWindowsAvailable),
            for (final window in _windows)
              ListTile(
                title: Text(window.title),
                subtitle: Text(window.executable),
                trailing:
                    widget.selected.toLowerCase() ==
                        window.executable.toLowerCase()
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, window.executable),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
      ],
    );
  }
}
