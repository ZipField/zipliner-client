import 'dart:async';

import 'package:zipliner_client/shared/http/api_client.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/weak_network/weak_network_controller.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// Supplies fresh coordinate evidence without changing coordinate polling speed.
class RegionPositionLink {
  RegionPositionLink(
    this.client,
    this.monitor,
    this.network, {
    AppStrings? strings,
    AppLocale? locale,
  }) : _locale = locale ?? AppLocale(strings ?? const AppStringsZh()) {
    monitor.addListener(_onMonitor);
    network.addListener(_onNetwork);
    _onNetwork();
    _onMonitor();
  }

  final ApiClient client;
  final PositionMonitor monitor;
  final WeakNetworkController network;

  /// 统一文案状态；独立构造时持有私有实例，组合根传入共享实例后跟随语言。
  final AppLocale _locale;

  /// 当前语言文案（按需从 [_locale] 读取，语言变化后自动是新值）。
  AppStrings get strings => _locale.strings;
  final _regions = <String, Map<String, _HeightRange>>{};
  final _loading = <String>{};
  final _retryAfter = <String, DateTime>{};
  bool _disposed = false;
  bool _prefetched = false;
  bool _enabled = false;
  bool _ready = false;
  String? _signature;

  void _onNetwork() {
    if (_disposed) return;
    final changed = _enabled != network.enabled || _ready != network.ready;
    _enabled = network.enabled;
    _ready = network.ready;
    if (_enabled && !_prefetched) {
      _prefetched = true;
      unawaited(_prefetch());
    }
    if (changed) _publish();
  }

  Future<void> _prefetch() async {
    try {
      dynamic data = await client.getMapMetadata('/api/maps/info');
      if (data is Map && data['maps'] is! List) data = data['data'];
      if (_disposed || data is! Map || data['maps'] is! List) return;
      for (final item in data['maps'] as List) {
        if (item is Map && item['id'] is String) {
          unawaited(_load(item['id'] as String));
        }
      }
    } catch (error) {
      if (!_disposed) AppLog.instance.warn('区域列表读取失败：$error');
    }
  }

  Future<void> _load(String map) async {
    if (_disposed ||
        _regions.containsKey(map) ||
        _loading.contains(map) ||
        (_retryAfter[map]?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    _loading.add(map);
    try {
      final data = await client.getMapMetadata(
        '/api/maps/region-config',
        query: {'mapId': map},
      );
      if (_disposed) return;
      if (data is! Map || data['mapId'] != map || data['regions'] is! List) {
        throw const FormatException('Invalid region config payload');
      }
      final regions = <String, _HeightRange>{};
      for (final value in data['regions'] as List) {
        if (value is Map && value['levelId'] is String) {
          regions[value['levelId'] as String] = _HeightRange.fromJson(value);
        }
      }
      _regions[map] = regions;
      _retryAfter.remove(map);
    } catch (error) {
      if (!_disposed) {
        _retryAfter[map] = DateTime.now().add(const Duration(seconds: 30));
        AppLog.instance.warn('区域高度范围读取失败：$error');
      }
    } finally {
      _loading.remove(map);
      if (!_disposed) _publish();
    }
  }

  void _onMonitor() {
    final signature =
        '${monitor.isConnected}/${monitor.positionRevision}/'
        '${monitor.activeRole?.key}/${monitor.mapId}/${monitor.levelId}';
    if (_disposed || signature == _signature) return;
    _signature = signature;
    _publish();
  }

  void _publish() {
    if (_disposed) return;
    final position = monitor.position;
    final observedAt = monitor.positionReceivedAt;
    final role = monitor.activeRole?.key;
    final rawLevel = monitor.levelId?.trim();
    final rawMap = monitor.mapId?.trim();
    final level = rawLevel?.isNotEmpty == true ? rawLevel : rawMap;
    final derivedMap = level == null
        ? null
        : RegExp(r'^(map\d+)_lv\d+').firstMatch(level)?.group(1);
    final map = derivedMap ?? rawMap;
    if (!monitor.isConnected ||
        position == null ||
        observedAt == null ||
        role == null ||
        map == null ||
        map.isEmpty ||
        level == null ||
        level.isEmpty ||
        !position.x.isFinite ||
        !position.y.isFinite ||
        !position.z.isFinite) {
      network.updatePosition({'valid': false}, strings.wnPositionPrompt);
      return;
    }
    final range = _regions[map]?[level];
    if (range == null && network.enabled) unawaited(_load(map));
    final outside = range?.contains(position.y);
    network.updatePosition(
      {
        'valid': true,
        'observed_at_ms': observedAt.millisecondsSinceEpoch,
        'sequence': monitor.positionRevision,
        'role': role,
        'map': map,
        'level': level,
        'x': position.x,
        'y': position.y,
        'z': position.z,
        // outside means outside the restricted zone, i.e. within normal bounds.
        'outside': outside,
      },
      range == null
          ? strings.wnFetchingHeights
          : range.low == null && range.high == null
          ? strings.wnNoHeightLimits
          : strings.wnConnectedAutoConfirm,
    );
  }

  void dispose() {
    _disposed = true;
    monitor.removeListener(_onMonitor);
    network.removeListener(_onNetwork);
  }
}

class _HeightRange {
  const _HeightRange(this.low, this.high);
  factory _HeightRange.fromJson(Map value) {
    double? bound(String key) {
      final result = value[key];
      if (result == null) return null;
      if (result is! num || !result.toDouble().isFinite) {
        throw const FormatException('Region height is not a valid number');
      }
      return result.toDouble();
    }

    final low = bound('yLow');
    final high = bound('yHigh');
    if (low != null && high != null && low > high) {
      throw const FormatException('Invalid region height range');
    }
    return _HeightRange(low, high);
  }
  final double? low;
  final double? high;
  bool contains(double y) =>
      (low == null || y >= low!) && (high == null || y <= high!);
}
