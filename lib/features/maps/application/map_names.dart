import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:zipliner_client/shared/http/api_client.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class MapNames extends ChangeNotifier with LocaleAware {
  MapNames(this.client, {AppStrings? strings, AppLocale? locale})
    : strings = strings ?? locale?.strings ?? const AppStringsZh() {
    subscribeLocale(locale);
  }

  final ApiClient client;

  /// 当前语言文案；订阅统一文案状态后跟随语言偏好变化。
  @override
  AppStrings strings;
  final _maps = <String, String>{};
  final _levels = <String, String>{};
  final _parents = <String, String>{};
  bool _loading = false;
  bool _loaded = false;

  /// 缓存名称对应的文案实例：名称按请求语言（X-Language）返回，语言变化
  /// 后实例不同，缓存视为失效并重新拉取。
  AppStrings? _loadedStrings;
  bool _disposed = false;
  DateTime? _retryAfter;

  Future<void> load() async {
    if (_disposed ||
        _loading ||
        (_loaded && identical(strings, _loadedStrings)) ||
        (_retryAfter?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    _loading = true;
    final requested = strings;
    try {
      dynamic data = await client.getMapMetadata('/api/maps/info');
      // ApiClient unwraps success/data; this endpoint has an additional
      // code/message/data envelope around its maps collection.
      if (data is Map && data['maps'] is! List) data = data['data'];
      if (data is! Map || data['maps'] is! List) {
        throw const FormatException('Invalid map name payload');
      }
      if (_disposed) return;
      for (final item in data['maps'] as List) {
        if (item is! Map || item['id'] is! String) continue;
        final id = item['id'] as String;
        final name = item['name'];
        if (name is String && name.trim().isNotEmpty) _maps[id] = name.trim();
        final levels = item['levels'];
        if (levels is! List) continue;
        for (final level in levels) {
          if (level is! Map || level['id'] is! String) continue;
          final levelId = level['id'] as String;
          _parents[levelId] = id;
          final levelName = level['name'];
          if (levelName is String && levelName.trim().isNotEmpty) {
            _levels[levelId] = levelName.trim();
          }
        }
      }
      _loaded = true;
      _loadedStrings = requested;
      notifyListeners();
    } catch (error) {
      if (!_disposed) {
        _retryAfter = DateTime.now().add(const Duration(seconds: 30));
        AppLog.instance.warn('地图名称读取失败：$error');
      }
    } finally {
      _loading = false;
    }
    // 拉取期间语言又切换了：缓存语言已不匹配，按新语言再拉一次。旧语言
    // 这次失败的退避不拦截换语言重试（与 [reload] 的「换语言立即重试」
    // 同一口径）。
    if (!identical(strings, requested)) {
      _retryAfter = null;
      await load();
    }
  }

  /// 语言变化后由统一文案状态触发：地图名称按请求语言返回，切换语言
  /// 后重新拉取，缓存被新语言的名称替换。失败时保留旧名称；退避只针对
  /// 同一语言的连续失败，换语言立即重试。退避在 [_loaded] 检查之前清除：
  /// 首次拉取就失败（[_loaded] 为 false）时换语言也必须重置退避，否则
  /// 旧语言的 30 秒退避会拦截新语言的下一次加载。
  @override
  void onLocaleStringsChanged() {
    unawaited(reload());
  }

  Future<void> reload() {
    _retryAfter = null;
    if (!_loaded) return Future.value();
    return load();
  }

  String label(String? mapId, String? levelId) {
    var map = mapId?.trim();
    var level = levelId?.trim();
    if ((level == null || level.isEmpty) && map?.contains('_lv') == true) {
      level = map;
      map = null;
    }
    if (level != null && level.isNotEmpty && (map == null || map.isEmpty)) {
      map =
          _parents[level] ??
          RegExp(r'^(map\d+)_lv\d+').firstMatch(level)?.group(1);
    }
    final parts = [
      if (map != null && map.isNotEmpty) _maps[map] ?? map,
      if (level != null && level.isNotEmpty && level != map)
        _levels[level] ?? level,
    ];
    return parts.isEmpty ? strings.mapNamesWaiting : parts.join(' / ');
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
