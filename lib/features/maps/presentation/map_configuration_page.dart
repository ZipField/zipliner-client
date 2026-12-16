import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';

import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/http/api_exception.dart';

class MapConfigurationPage extends StatefulWidget {
  const MapConfigurationPage({super.key});
  @override
  State<MapConfigurationPage> createState() => _MapConfigurationPageState();
}

class _MapConfigurationPageState extends State<MapConfigurationPage> {
  bool _loading = false;
  bool _started = false;
  String? _error;
  List<Map<String, dynamic>> _maps = [];
  final _regions = <String, List<Map<String, dynamic>>>{};
  final _errors = <String, String>{};
  final _mapLoads = <String>{};
  final _metadata = <String, ({bool cached, DateTime? fetchedAt})>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    final api = AppScope.of(context).client;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      dynamic data = await api.getMapMetadata('/api/maps/info');
      if (data is Map && data['maps'] is! List) data = data['data'];
      if (data is! Map || data['maps'] is! List) {
        throw const FormatException('Invalid map list payload');
      }
      final maps = [
        for (final m in data['maps'] as List)
          if (m is Map && m['id'] is String) m.cast<String, dynamic>(),
      ];
      if (!mounted) return;
      setState(() => _maps = maps);
      await Future.wait(maps.map((map) => _loadMap(map['id'] as String)));
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : AppStrings.of(context).mapLoadFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMap(String id) async {
    if (_mapLoads.contains(id)) return;
    final api = AppScope.of(context).client;
    setState(() {
      _mapLoads.add(id);
      _errors.remove(id);
    });
    try {
      final result = await api.getMapMetadataResult(
        '/api/maps/region-config',
        query: {'mapId': id},
      );
      final config = result.data;
      if (config is! Map ||
          config['mapId'] != id ||
          config['regions'] is! List) {
        throw const FormatException('Invalid height config payload');
      }
      if (!mounted) return;
      setState(() {
        _regions[id] = [
          for (final r in config['regions'] as List)
            if (r is Map) r.cast<String, dynamic>(),
        ];
        _metadata[id] = (cached: result.cached, fetchedAt: result.fetchedAt);
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _errors[id] = e is ApiException
              ? e.message
              : AppStrings.of(context).heightsLoadFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _mapLoads.remove(id));
    }
  }

  String _mapStatus(String id) {
    final strings = AppStrings.of(context);
    if (_errors[id] case final error?) {
      return _regions.containsKey(id)
          ? strings.mapStatusErrorCached(error)
          : error;
    }
    if (_mapLoads.contains(id)) {
      return _regions.containsKey(id)
          ? strings.mapStatusRefreshingCached
          : strings.mapStatusLoading;
    }
    final metadata = _metadata[id];
    final fetchedAt = metadata?.fetchedAt?.toLocal();
    final time = fetchedAt == null
        ? null
        : '${strings.mapFetchedDate(fetchedAt.month, fetchedAt.day)} '
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(fetchedAt))}';
    if (metadata?.cached == true) {
      return time == null ? strings.mapCached : strings.mapCachedAt(time);
    }
    return time == null ? id : strings.mapLoadedAt(time);
  }

  String _height(Object? value) =>
      value == null ? AppStrings.of(context).heightNone : value.toString();

  @override
  Widget build(BuildContext context) {
    final monitor = AppScope.of(context).monitor;
    final strings = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.mapConfigTitle),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: strings.refreshTooltip,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(strings.mapConfigDescription),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          for (final map in _maps)
            Card(
              child: ExpansionTile(
                key: PageStorageKey(map['id'] as String),
                initiallyExpanded: map['id'] == monitor.mapId,
                title: Row(
                  children: [
                    Expanded(
                      child: Text((map['name'] ?? map['id']).toString()),
                    ),
                    if (_errors.containsKey(map['id']) ||
                        _metadata[map['id']]?.cached == true)
                      IconButton(
                        tooltip: strings.retryMapTooltip,
                        icon: const Icon(Icons.refresh),
                        onPressed: _mapLoads.contains(map['id'])
                            ? null
                            : () => _loadMap(map['id'] as String),
                      ),
                  ],
                ),
                subtitle: Text(
                  _mapStatus(map['id'] as String),
                  style: _errors.containsKey(map['id'])
                      ? TextStyle(color: Theme.of(context).colorScheme.error)
                      : null,
                ),
                children: [
                  if (_regions[map['id']] case final regions?) ...[
                    if (regions.isEmpty &&
                        (map['levels'] as List? ?? const []).isEmpty)
                      ListTile(title: Text(strings.noRegionConfig)),
                    for (final level in (map['levels'] as List? ?? const []))
                      if (level is Map && level['id'] is String)
                        _regionRow(map, level, regions),
                    for (final region in regions)
                      if (!(map['levels'] as List? ?? const []).any(
                        (l) => l is Map && l['id'] == region['levelId'],
                      ))
                        _regionRow(map, {
                          'id': region['levelId'],
                          'name': region['name'],
                        }, regions),
                  ] else if (_errors[map['id']] == null)
                    ListTile(title: Text(strings.mapStatusLoading)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _regionRow(Map map, Map level, List<Map<String, dynamic>> regions) {
    final id = level['id']?.toString() ?? '';
    final range = regions.where((r) => r['levelId'] == id).firstOrNull;
    final name = (level['name'] ?? range?['name'] ?? id).toString();
    // A missing region entry is unknown; only an existing entry with null
    // bounds means the service has explicitly supplied no height limits.
    final textStyle = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(fontSize: 18);
    final strings = AppStrings.of(context);
    final limits = Text(
      range == null
          ? strings.noRegionLimits
          : strings.regionLimits(
              _height(range['yLow']),
              _height(range['yHigh']),
            ),
      style: textStyle,
    );
    return LayoutBuilder(
      builder: (context, constraints) => ListTile(
        title: Text('${map['name'] ?? map['id']} / $name'),
        subtitle: constraints.maxWidth < 650
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(id), const SizedBox(height: 8), limits],
              )
            : Text(id),
        trailing: constraints.maxWidth < 650 ? null : limits,
      ),
    );
  }
}
