import 'package:zipliner_client/features/accounts/application/client_accounts.dart';
import 'package:zipliner_client/features/accounts/storage/local_guest_store.dart';

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/features/overlay/desktop_overlay.dart';
import 'package:zipliner_client/features/seam/seam_recording.dart';
import 'package:zipliner_client/platform/desktop/game_window_locator.dart';
import 'package:zipliner_client/features/weak_network/weak_network_controller.dart';
import 'package:zipliner_client/features/weak_network/region_position_link.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/features/position/connections/local_coordinate_relay.dart';
import 'package:zipliner_client/features/maps/application/map_names.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/integrations/skland/position_socket.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/shared/http/api_client.dart';
import 'package:zipliner_client/app/config.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';
import 'package:zipliner_client/shared/http/cookie_storage.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// 应用级依赖的组合根。页面通过 `AppScope.of(context)` 取用。
///
/// - [client]：Zipliner 后端，提供区域名称与高度范围。
/// - [skland] / [tokens] / [monitor]：本机直连森空岛的坐标同步。
/// - [overlay]：桌面端坐标悬浮窗，移动端为 null。
/// - [dataDirectory]：日志所在的文件夹。
/// - [locale]：服务层共用的可监听文案状态，跟随 `tf.locale` 偏好自动切换。
class AppServices {
  AppServices({
    required this.client,
    required this.skland,
    required this.tokens,
    required this.monitor,
    required this.relay,
    required this.updates,
    required this.dataDirectory,
    this.overlay,
    this.accounts,
    WeakNetworkController? weakNetwork,
    TfPreferencesController? preferences,
    AppStrings? strings,
    AppLocale? locale,
  }) : locale = locale ?? AppLocale(strings ?? const AppStringsZh()) {
    this.weakNetwork =
        weakNetwork ??
        WeakNetworkController(
          dataDirectory: dataDirectory,
          preferences: preferences,
          // strings 同时是网络助手的构造快照（语言切换不重建助手进程）。
          strings: strings,
          locale: this.locale,
        );
    seam = SeamRecorder(monitor, locale: this.locale);
    overlay?.attachSeam(seam);
    overlay?.attachWeakNetwork(this.weakNetwork);
    mapNames = MapNames(client, locale: this.locale);
    _regionPositionLink = RegionPositionLink(
      client,
      monitor,
      this.weakNetwork,
      locale: this.locale,
    );
    accounts?.beforeIdentityChange = () async {
      await this.weakNetwork.setEnabled(false);
      await monitor.disconnect();
      monitor.sessions.clear();
      monitor.selectedRoleKey = null;
    };
    if (preferences != null) {
      _preferences = preferences;
      _localePreference = preferences.get(TfPreferenceKeys.locale);
      preferences.addListener(_localeChanged);
      this.weakNetwork.initialize();
    }
  }

  /// 统一的可监听语言文案状态：语言偏好变化时只更新这一处状态，
  /// 订阅的服务（或按需读取的服务）自动跟随，新增服务无需在组合根登记。
  final AppLocale locale;

  /// 当前语言文案（[locale] 的当前值）。
  AppStrings get strings => locale.strings;
  TfPreferencesController? _preferences;
  String _localePreference = '';

  late final RegionPositionLink _regionPositionLink;
  late final MapNames mapNames;
  late final SeamRecorder seam;

  /// 语言偏好变化时刷新服务层文案，让没有 BuildContext 的服务也跟随语言。
  void _localeChanged() {
    final prefs = _preferences;
    if (prefs == null) return;
    final preference = prefs.get(TfPreferenceKeys.locale);
    if (preference == _localePreference) return;
    _localePreference = preference;
    _applyStrings(appStringsForLocale(preference));
  }

  /// 语言变化的唯一入口：只更新统一文案状态这一处。订阅的服务各自重译
  /// 状态并通知界面，地图名称按新语言重拉，悬浮窗随监控器状态同步。
  void _applyStrings(AppStrings value) {
    locale.strings = value;
  }

  /// 生产装配：Cookie 与 token 都存到系统安全存储。
  factory AppServices.create(
    TfPreferencesController prefs, {
    required String dataDirectory,
    String? Function()? languageProvider,
  }) {
    final strings = appStringsForLocale(prefs.get(TfPreferenceKeys.locale));
    final locale = AppLocale(strings);
    final skland = SklandClient(
      languageProvider: () =>
          languageProvider?.call()?.split('-').first ?? 'zh',
      locale: locale,
    );
    final api = ApiClient(
      baseUrl: AppConfig.apiBaseUrl,
      cookieJar: PersistCookieJar(storage: SecureCookieStorage()),
      languageProvider: languageProvider,
      metadataPreferences: prefs,
      locale: locale,
    );
    final guest = LocalGuestStore(
      legacySelectedRole: prefs.get(AppPreferences.selectedRole),
      strings: strings,
    );
    final tokens = TokenRepository(guest, locale: locale);
    final accounts = ClientAccounts(api, prefs, guest, tokens, locale: locale);
    final gameWindow = GameWindowLocator(
      targetExecutable: () => prefs.get(AppPreferences.gameExecutable),
    );
    api.onUnauthorized = (_) => accounts.sessionExpired();
    final (monitor, relay) = _monitor(
      prefs,
      skland,
      tokens,
      locale: locale,
      accounts: accounts,
      gameWindowPresent: gameWindow.isSupported
          ? gameWindow.hasGameWindow
          : null,
      gameWindowName: () => gameWindow.targetName,
    );
    return AppServices(
      preferences: prefs,
      client: api,
      accounts: accounts,
      skland: skland,
      tokens: tokens,
      monitor: monitor,
      relay: relay,
      updates: UpdateChecker(locale: locale),
      dataDirectory: dataDirectory,
      strings: strings,
      locale: locale,
      overlay: DesktopOverlay.isSupported
          ? (DesktopOverlay(prefs, locator: gameWindow, locale: locale)
              ..attachMonitor(monitor))
          : null,
    );
  }

  /// 测试装配：全部使用内存实现，可注入假的 HTTP 适配器与 WebSocket。
  factory AppServices.inMemory(
    TfPreferencesController prefs, {
    HttpClientAdapter? httpClientAdapter,
    HttpClientAdapter? sklandAdapter,
    PositionSocket Function()? socketFactory,
    List<StoredToken> tokens = const [],
    String baseUrl = 'https://api.test',
    AppStrings? strings,
  }) {
    final resolved =
        strings ?? appStringsForLocale(prefs.get(TfPreferenceKeys.locale));
    final locale = AppLocale(resolved);
    final sklandDio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    );
    if (sklandAdapter != null) sklandDio.httpClientAdapter = sklandAdapter;
    final skland = SklandClient(dio: sklandDio, locale: locale);
    final repository = TokenRepository(
      MemoryTokenStore(tokens),
      locale: locale,
    );
    final dataDirectory = Directory.systemTemp.path;
    final (monitor, relay) = _monitor(
      prefs,
      skland,
      repository,
      locale: locale,
      socketFactory: socketFactory,
    );
    return AppServices(
      preferences: prefs,
      client: ApiClient(
        baseUrl: baseUrl,
        cookieJar: CookieJar(),
        httpClientAdapter: httpClientAdapter,
        locale: locale,
      ),
      skland: skland,
      tokens: repository,
      monitor: monitor,
      relay: relay,
      updates: UpdateChecker(currentVersion: 'dev', locale: locale),
      dataDirectory: dataDirectory,
      strings: resolved,
      locale: locale,
    );
  }

  static (PositionMonitor, LocalCoordinateRelay) _monitor(
    TfPreferencesController prefs,
    SklandClient skland,
    TokenRepository tokens, {
    PositionSocket Function()? socketFactory,
    ClientAccounts? accounts,
    bool Function()? gameWindowPresent,
    String Function()? gameWindowName,
    AppLocale? locale,
  }) {
    final selected = prefs.get(AppPreferences.selectedRole);
    final relay = LocalCoordinateRelay(prefs.get(AppPreferences.relayPort));
    final monitor =
        PositionMonitor(
            client: skland,
            tokens: tokens,
            accounts: accounts,
            gameWindowPresent: gameWindowPresent,
            gameWindowName: gameWindowName,
            relay: relay,
            socketFactory: socketFactory,
            selectedRoleKey: selected.isEmpty ? null : selected,
            locale: locale,
          )
          ..onRoleSelected = (key) {
            if (accounts == null) prefs.set(AppPreferences.selectedRole, key);
          };
    relay
      ..attach(monitor, () => monitor.position != null)
      ..configure(
        enabled: prefs.get(AppPreferences.relayEnabled),
        port: relay.port,
      );
    return (monitor, relay);
  }

  /// 桌面端使用“文档/Zipliner”，Android 使用应用私有目录。
  static Future<String> defaultDataDirectory() async {
    final base = Platform.isAndroid
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}Zipliner');
    try {
      dir.createSync(recursive: true);
    } catch (_) {
      // 目录创建失败时，日志功能自行降级。
    }
    return dir.path;
  }

  final ClientAccounts? accounts;
  final ApiClient client;
  final SklandClient skland;
  final TokenRepository tokens;
  final PositionMonitor monitor;
  final LocalCoordinateRelay relay;
  final UpdateChecker updates;
  final String dataDirectory;
  final DesktopOverlay? overlay;
  late final WeakNetworkController weakNetwork;

  void dispose() {
    _preferences?.removeListener(_localeChanged);
    accounts?.dispose();
    _regionPositionLink.dispose();
    mapNames.dispose();
    overlay?.dispose();
    relay.dispose();
    seam.dispose();
    monitor.dispose();
    weakNetwork.dispose();
    updates.dispose();
    // 各服务已在自身 dispose 里移除对统一文案状态的订阅。
    locale.dispose();
  }
}
