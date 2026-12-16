import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/features/maps/application/map_names.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/http/api_client.dart';

import '../../support/fake_adapter.dart';

void main() {
  test('语言切换后重新拉取地图名称', () async {
    final adapter = FakeAdapter((request) {
      final language =
          (request.headers['X-Language'] ?? request.headers['x-language'])
              as String? ??
          '';
      final english = language.startsWith('en');
      return FakeResponse.json({
        'success': true,
        'data': {
          'maps': [
            {
              'id': 'map01',
              'name': english ? 'Map One' : '地图一',
              'levels': [
                {'id': 'map01_lv1', 'name': english ? 'Level One' : '第一层'},
              ],
            },
          ],
        },
      });
    });
    final client = ApiClient(
      baseUrl: 'https://api.test',
      cookieJar: CookieJar(),
      httpClientAdapter: adapter,
      languageProvider: () => 'zh-CN',
    );
    final mapNames = MapNames(client);
    addTearDown(mapNames.dispose);
    await mapNames.load();
    expect(mapNames.label('map01', null), '地图一');
    expect(mapNames.label('map01', 'map01_lv1'), '地图一 / 第一层');

    // 切换语言：重新拉取，名称跟随新语言（请求语言也切换）。
    client.languageProvider = () => 'en-US';
    mapNames.strings = const AppStringsEn();
    await mapNames.reload();
    expect(mapNames.label('map01', null), 'Map One');
    expect(mapNames.label('map01', 'map01_lv1'), 'Map One / Level One');

    // 缓存语言与当前语言一致时不再重复请求。
    final requests = adapter.requests.length;
    await mapNames.load();
    expect(adapter.requests.length, requests);
  });

  test('在途拉取失败后换语言：失败退避不拦截新语言立即重试', () async {
    var calls = 0;
    final adapter = FakeAdapter((request) {
      calls++;
      if (calls == 1) {
        // 首次（旧语言）请求失败：服务端错误触发 30 秒退避。
        return FakeResponse.json({
          'success': false,
          'message': 'boom',
        }, status: 500);
      }
      final language =
          (request.headers['X-Language'] ?? request.headers['x-language'])
              as String? ??
          '';
      final english = language.startsWith('en');
      return FakeResponse.json({
        'success': true,
        'data': {
          'maps': [
            {
              'id': 'map01',
              'name': english ? 'Map One' : '地图一',
              'levels': [
                {'id': 'map01_lv1', 'name': english ? 'Level One' : '第一层'},
              ],
            },
          ],
        },
      });
    });
    final client = ApiClient(
      baseUrl: 'https://api.test',
      cookieJar: CookieJar(),
      httpClientAdapter: adapter,
      languageProvider: () => 'zh-CN',
    );
    final mapNames = MapNames(client);
    addTearDown(mapNames.dispose);
    // 首次拉取在途时切换语言：这次失败设置的退避不得拦截新语言重试
    // （换语言立即重试，与 [MapNames.reload] 同一口径）。
    final inFlight = mapNames.load();
    client.languageProvider = () => 'en-US';
    mapNames.strings = const AppStringsEn();
    await inFlight;
    expect(mapNames.label('map01', null), 'Map One');
    // 重试请求使用新语言。
    final retry = adapter.requests.last.headers;
    expect((retry['X-Language'] ?? retry['x-language']) as String?, 'en-US');
  });

  test('首次拉取失败后换语言：退避被重置，新语言立即可重试', () async {
    var calls = 0;
    final adapter = FakeAdapter((request) {
      calls++;
      if (calls == 1) {
        // 首次（旧语言）请求失败：服务端错误触发 30 秒退避。
        return FakeResponse.json({
          'success': false,
          'message': 'boom',
        }, status: 500);
      }
      final language =
          (request.headers['X-Language'] ?? request.headers['x-language'])
              as String? ??
          '';
      final english = language.startsWith('en');
      return FakeResponse.json({
        'success': true,
        'data': {
          'maps': [
            {
              'id': 'map01',
              'name': english ? 'Map One' : '地图一',
              'levels': [
                {'id': 'map01_lv1', 'name': english ? 'Level One' : '第一层'},
              ],
            },
          ],
        },
      });
    });
    final client = ApiClient(
      baseUrl: 'https://api.test',
      cookieJar: CookieJar(),
      httpClientAdapter: adapter,
      languageProvider: () => 'zh-CN',
    );
    final mapNames = MapNames(client);
    addTearDown(mapNames.dispose);
    // 首次拉取失败（尚未成功加载过）：退避已设置。
    await mapNames.load();
    expect(mapNames.label('map01', null), 'map01');

    // 换语言：reload 必须在 _loaded 检查之前重置退避——否则旧语言的
    // 30 秒退避拦截新语言的下一次加载（旧实现换语言后仍要等满退避）。
    client.languageProvider = () => 'en-US';
    mapNames.strings = const AppStringsEn();
    await mapNames.reload();
    await mapNames.load();
    expect(mapNames.label('map01', null), 'Map One');
    // 重试请求使用新语言。
    final retry = adapter.requests.last.headers;
    expect((retry['X-Language'] ?? retry['x-language']) as String?, 'en-US');
  });
}
