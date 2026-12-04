import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/app/app_scope.dart';
import 'package:zipliner_client/app/app_theme.dart';
import 'package:zipliner_client/shared/widgets/section_body.dart';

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
    final result = await showTfDialog<({double? height})>(
      context,
      title: '目标高度',
      content: _TargetHeightEditor(initial: _target),
      actions: const [TfDialogAction(label: '取消')],
    );
    if (mounted && result != null) setState(() => _target = result.height);
  }

  @override
  Widget build(BuildContext context) {
    final seam = AppScope.of(context).seam;
    return ListenableBuilder(
      listenable: Listenable.merge([seam, seam.monitor]),
      builder: (context, _) {
        final height = seam.hasLivePosition ? seam.monitor.position?.y : null;
        final history = seam.heightHistory;
        return TfListView(
          children: [
            TfSection(
              title: '记录控制',
              footer: '高度连续 5 秒不变时暂停计时。',
              children: [
                TfListTile(
                  leading: Icon(
                    seam.active ? Icons.timer : Icons.timer_outlined,
                  ),
                  title: const Text('蹭缝记录'),
                  subtitle: Text(seam.status),
                  trailing: TfButton(
                    label: seam.active ? '结束' : '开始',
                    onPressed: seam.active
                        ? seam.stop
                        : seam.canStart
                        ? () => seam.start(_target)
                        : null,
                  ),
                ),
                TfListTile(
                  leading: const Icon(Icons.height),
                  title: const Text('当前高度（Y）'),
                  trailing: _MetricValue(
                    value: height == null
                        ? '—'
                        : SeamRecording.formatHeight(height),
                  ),
                ),
                TfListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('目标高度'),
                  subtitle: const Text('用于估算剩余高度和时间'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MetricValue(
                        value: _target == null
                            ? '未设置'
                            : SeamRecording.formatHeight(_target!),
                      ),
                      if (!seam.active) const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: seam.active ? null : _editTarget,
                ),
                if (seam.active)
                  TfListTile(
                    leading: const Icon(Icons.push_pin_outlined),
                    title: const Text('标记当前高度'),
                    subtitle: const Text('在曲线上加一点，并分段统计'),
                    trailing: TfButton.secondary(
                      label: '打点',
                      onPressed: seam.canMark ? seam.mark : null,
                    ),
                  ),
              ],
            ),
            if (history != null)
              TfSection(
                title: '记录曲线',
                children: [SectionBody(child: SeamChart(points: history))],
              ),
            if (seam.recording || seam.chart != null)
              TfSection(
                title: seam.recording ? '实时统计' : '记录结果',
                children: [
                  for (final metric
                      in seam.recording ? seam.liveMetrics : seam.summary)
                    _MetricTile(metric: metric),
                ],
              ),
            if (seam.segments.isNotEmpty)
              TfSection(
                title: '分段记录',
                children: [
                  for (final (index, segment) in seam.segments.indexed)
                    TfListTile(
                      title: Text(
                        '${SeamRecording.formatHeight(segment.startHeight)} → '
                        '${SeamRecording.formatHeight(segment.endHeight)}',
                      ),
                      subtitle: Text(
                        '第 ${index + 1} 段${segment.reason == null ? '' : ' · ${segment.reason}'}',
                      ),
                      trailing: _MetricValue(
                        value: SeamRecording.formatDuration(segment.duration),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric});

  final SeamMetric metric;

  @override
  Widget build(BuildContext context) => TfListTile(
    title: Text(metric.label),
    trailing: _MetricValue(value: metric.value),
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
      setState(() => _error = '请输入有效的高度');
      return;
    }
    Navigator.of(context).pop((height: height));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      TfTextField(
        controller: _controller,
        placeholder: '留空则清除目标',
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
        child: TfButton(label: '保存', onPressed: _save),
      ),
    ],
  );
}
