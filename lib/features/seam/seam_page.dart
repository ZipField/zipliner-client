import 'dart:io';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/app/app_scope.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/app/app_theme.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/widgets/section_body.dart';

import 'seam_analyzer.dart';
import 'seam_chart.dart';
import 'seam_recording.dart';

class SeamPage extends StatefulWidget {
  const SeamPage({super.key});

  @override
  State<SeamPage> createState() => _SeamPageState();
}

class _SeamPageState extends State<SeamPage> {
  double? _target;
  bool _targetLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_targetLoaded) return;
    _target = AppScope.of(context).seam.targetHeight;
    _targetLoaded = true;
  }

  Future<void> _editTarget() async {
    final strings = AppStrings.of(context);
    final result = await showTfDialog<({double? height})>(
      context,
      title: strings.targetHeightTitle,
      content: _TargetHeightEditor(initial: _target),
      actions: [TfDialogAction(label: strings.cancel)],
    );
    if (mounted && result != null) setState(() => _target = result.height);
  }

  bool get _desktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// 上次成功导出的目录；会话内记忆，避免保存对话框默认落在不可写的盘根。
  static String? _lastExportDirectory;

  Future<String?> _initialDialogDirectory() async {
    if (_lastExportDirectory != null) return _lastExportDirectory;
    try {
      return (await getApplicationDocumentsDirectory()).path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _exportCoordinates() async {
    final seam = AppScope.of(context).seam;
    try {
      final now = DateTime.now();
      final stamp =
          '${now.year}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}'
          '-'
          '${now.hour.toString().padLeft(2, '0')}'
          '${now.minute.toString().padLeft(2, '0')}'
          '${now.second.toString().padLeft(2, '0')}';
      final location = await getSaveLocation(
        suggestedName: 'zipliner-wall-shuffle-$stamp.json',
        initialDirectory: await _initialDialogDirectory(),
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON', extensions: ['.json']),
        ],
      );
      if (location == null) return;
      const encoder = JsonEncoder.withIndent('  ');
      await File(location.path)
          .writeAsString(encoder.convert(seam.exportSnapshot()));
      _lastExportDirectory = File(location.path).parent.path;
      if (!mounted) return;
      showTfToast(
        context,
        AppStrings.of(context).seamExportDone,
        type: TfToastType.success,
      );
    } catch (error) {
      if (!mounted) return;
      showTfToast(
        context,
        AppStrings.of(context).seamExportFailed(error.toString()),
        type: TfToastType.error,
      );
    }
  }

  Future<void> _importCoordinates() async {
    final seam = AppScope.of(context).seam;
    try {
      final file = await openFile(
        initialDirectory: await _initialDialogDirectory(),
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON', extensions: ['.json']),
        ],
      );
      if (file == null || !mounted || seam.active) return;
      if (seam.chart != null) {
        final strings = AppStrings.of(context);
        final confirmed = await showTfConfirm(
          context,
          title: strings.importCoordinates,
          message: strings.seamImportReplaceWarning,
          confirmLabel: strings.importData,
          cancelLabel: strings.cancel,
        );
        if (!confirmed || !mounted) return;
      }
      final raw = await file.readAsString();
      if (!mounted) return;
      final data = jsonDecode(raw);
      final ok = data is Map<String, dynamic> && seam.importSnapshot(data);
      if (!mounted) return;
      showTfToast(
        context,
        ok
            ? AppStrings.of(context).seamImportDone
            : AppStrings.of(context).seamImportInvalid,
        type: ok ? TfToastType.success : TfToastType.error,
      );
    } catch (error) {
      if (!mounted) return;
      showTfToast(
        context,
        AppStrings.of(context).seamImportFailed(error.toString()),
        type: TfToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final seam = services.seam;
    final strings = AppStrings.of(context);
    final prefs = services.overlay == null
        ? null
        : TfFramework.of(context).preferences;
    return ListenableBuilder(
      listenable: Listenable.merge([seam, seam.monitor]),
      builder: (context, _) {
        final height = seam.hasLivePosition ? seam.monitor.position?.y : null;
        final history = seam.heightHistory;
        return TfListView(
          children: [
            TfSection(
              title: strings.recordControlTitle,
              footer: strings.recordControlFooter,
              children: [
                TfListTile(
                  leading: Icon(
                    seam.active ? Icons.timer : Icons.timer_outlined,
                  ),
                  title: Text(strings.seamRecordTitle),
                  subtitle: Text(seam.status),
                  trailing: TfButton(
                    label: seam.active ? strings.end : strings.start,
                    onPressed: seam.active
                        ? seam.stop
                        : seam.canStart
                        ? () => seam.start(_target)
                        : null,
                  ),
                ),
                TfListTile(
                  leading: const Icon(Icons.height),
                  title: Text(strings.currentHeightTitle),
                  trailing: _MetricValue(
                    value: height == null ? '—' : seam.formatHeight(height),
                  ),
                ),
                TfListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(strings.targetHeightTitle),
                  subtitle: Text(strings.targetHeightSubtitle),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MetricValue(
                        value: _target == null
                            ? strings.notSet
                            : seam.formatHeight(_target!),
                      ),
                      if (!seam.active) const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: seam.active ? null : _editTarget,
                ),
                if (seam.active)
                  TfListTile(
                    leading: const Icon(Icons.push_pin_outlined),
                    title: Text(strings.markHeightTitle),
                    subtitle: Text(strings.markHeightSubtitle),
                    trailing: TfButton.secondary(
                      label: strings.markPoint,
                      onPressed: seam.canMark ? seam.mark : null,
                    ),
                  ),
                if (prefs != null)
                  TfListTile(
                    leading: const Icon(Icons.picture_in_picture_alt_outlined),
                    title: Text(strings.seamOverlayTitle),
                    subtitle: Text(strings.seamOverlaySubtitle),
                    trailing: TfSwitch(
                      value: prefs.get(AppPreferences.overlaySeamVisible),
                      onChanged: (value) async {
                        await prefs.set(
                          AppPreferences.overlaySeamVisible,
                          value,
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                if (_desktop)
                  TfListTile(
                    leading: const Icon(Icons.file_upload_outlined),
                    title: Text(strings.exportCoordinates),
                    trailing: TfButton.secondary(
                      label: strings.exportData,
                      onPressed: !seam.active && seam.chart != null
                          ? _exportCoordinates
                          : null,
                    ),
                  ),
                if (_desktop)
                  TfListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: Text(strings.importCoordinates),
                    trailing: TfButton.secondary(
                      label: strings.importData,
                      onPressed: !seam.active ? _importCoordinates : null,
                    ),
                  ),
              ],
            ),
            if (history != null)
              TfSection(
                title: strings.chartSectionTitle,
                children: [
                  SectionBody(
                    child: SeamChart(points: history, geometry: seam.geometry),
                  ),
                ],
              ),
            if (seam.recording || seam.chart != null)
              TfSection(
                title: seam.recording
                    ? strings.liveStatsTitle
                    : strings.resultTitle,
                children: [
                  for (final entry
                      in seam.recording ? seam.liveMetrics : seam.summary)
                    _MetricTile(
                      label: entry.metric.label(strings),
                      value: _summaryValue(strings, entry),
                    ),
                ],
              ),
            if (seam.segments.isNotEmpty)
              TfSection(
                title: strings.segmentsTitle,
                footer: seam.stopReason?.label(strings),
                children: [
                  for (final (index, segment) in seam.segments.indexed)
                    TfListTile(
                      title: Text(
                        '${seam.formatHeight(segment.startHeight)} → '
                        '${seam.formatHeight(segment.endHeight)}',
                      ),
                      subtitle: Text(
                        '${strings.segmentLabel(index)}'
                        '${segment.reason == null ? '' : ' · ${segment.reason!.label(strings)}'}',
                      ),
                      trailing: _MetricValue(
                        value: SeamRecorder.formatDuration(segment.duration),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }

  /// 汇总条目的当前语言渲染：数值按业务类型格式化（高度/速度/时长/原因）。
  String _summaryValue(AppStrings strings, SeamSummaryEntry entry) =>
      switch (entry.metric) {
        SeamSummaryMetric.startHeight ||
        SeamSummaryMetric.endHeight ||
        SeamSummaryMetric.remainingHeight => strings.formatHeight(
          entry.value as double,
        ),
        SeamSummaryMetric.recentSpeed || SeamSummaryMetric.averageSpeed =>
          strings.formatSpeed(entry.value as double?),
        SeamSummaryMetric.effectiveDuration || SeamSummaryMetric.eta =>
          SeamRecorder.formatDuration(entry.value as Duration),
        SeamSummaryMetric.stopReason => (entry.value as SeamStopReason).label(
          strings,
        ),
      };
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => TfListTile(
    title: Text(label),
    trailing: _MetricValue(value: value),
  );
}

class _MetricValue extends StatelessWidget {
  const _MetricValue({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value,
    style: AppFonts.monoStyle(Theme.of(context).textTheme.bodyMedium),
  );
}

class _TargetHeightEditor extends StatefulWidget {
  const _TargetHeightEditor({required this.initial});

  final double? initial;

  @override
  State<_TargetHeightEditor> createState() => _TargetHeightEditorState();
}

class _TargetHeightEditorState extends State<_TargetHeightEditor> {
  late final _controller = TextEditingController(
    text: widget.initial?.toString(),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final text = _controller.text
        .trim()
        .replaceAll('，', '.')
        .replaceAll(',', '.');
    final height = double.tryParse(text);
    if (text.isNotEmpty && (height == null || !height.isFinite)) {
      setState(() => _error = AppStrings.of(context).invalidHeight);
      return;
    }
    Navigator.of(context).pop((height: height));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TfTextField(
          controller: _controller,
          placeholder: strings.clearTargetHint,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          onSubmitted: (_) => _save(),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TfButton(label: strings.save, onPressed: _save),
        ),
      ],
    );
  }
}
