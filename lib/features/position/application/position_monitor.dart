import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:zipliner_client/integrations/skland/position_socket.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/shared/http/api_exception.dart';
import 'package:zipliner_client/features/accounts/application/client_accounts.dart';
import 'package:zipliner_client/features/position/connections/desktop_position_publisher.dart';
import 'package:zipliner_client/features/position/connections/local_coordinate_relay.dart';

import 'direct_account_sessions.dart';

import 'package:zipliner_client/features/position/models/position_connection.dart';
import 'package:zipliner_client/features/position/application/position_timing.dart';
import 'package:zipliner_client/features/position/models/friendly_error.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/errors/service_error.dart';

/// Owns position connections, selected roles and recovery.
class PositionMonitor extends ChangeNotifier with LocaleAware {
  PositionMonitor({
    required this.client,
    required this.tokens,
    PositionSocket Function()? socketFactory,
    this.selectedRoleKey,
    this.accounts,
    this.gameWindowPresent,
    this.gameWindowName,
    this.relay,
    this.retryDelays = defaultRetryDelays,
    AppStrings? strings,
    AppLocale? locale,
  }) : _socketFactory = socketFactory ?? PositionSocket.new,
       strings = strings ?? locale?.strings ?? const AppStringsZh() {
    subscribeLocale(locale);
    _setStatus((s) => s.statusDisconnected);
  }

  static const defaultRetryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  final SklandClient client;
  final TokenRepository tokens;
  final ClientAccounts? accounts;
  final LocalCoordinateRelay? relay;
  final bool Function()? gameWindowPresent;
  final String Function()? gameWindowName;

  /// 当前语言文案；订阅统一文案状态后由 [AppServices] 在语言偏好变化时
  /// 更新（独立构造时是普通可写字段，如显示进程直接赋值）。
  @override
  AppStrings strings;

  /// 状态与警告的构造器：语言变化时在 [notifyStringsChanged] 里重译。
  /// 服务端原始报错没有构造器（它的语言跟随请求时刻的界面语言，无法
  /// 事后重译），重译时保持原文。
  String Function(AppStrings)? _statusBuilder;
  String Function(AppStrings)? _warningBuilder;

  /// 记录状态的来源并按当前语言渲染；语言变化后可重译。
  void _setStatus(String Function(AppStrings) builder) {
    _statusBuilder = builder;
    status = builder(strings);
  }

  /// 同 [_setStatus]，用于警告文案；传 null 清除警告。
  void _setWarning(String Function(AppStrings)? builder) {
    _warningBuilder = builder;
    warning = builder?.call(strings);
  }

  /// 显示进程用坐标快照直接写状态（状态已在主进程按界面语言翻译好）。
  /// 清除重译构造器：显示进程没有语言切换流程，避免误把状态重置为断开。
  @protected
  void setStatusFromSnapshot(String value) {
    _statusBuilder = null;
    status = value;
  }

  String get _openGamePrompt =>
      gameWindowName == null ||
          gameWindowName!().toLowerCase() == 'endfield.exe'
      ? strings.openEndfieldPrompt
      : strings.openGameWindowPrompt(gameWindowName!());
  Timer? _gameWatch;
  bool _waitingForGame = false;
  DateTime? _gameDetectedAt;
  bool? _lastGameWindow;
  bool _autoRetryWanted = false;
  DesktopPositionPublisher? _publisher;
  bool get syncedToWebsite =>
      isConnected && _publisher?.syncedToWebsite == true;
  late final sessions = DirectAccountSessions(
    client,
    accounts,
    // 与监控器共用统一文案状态；独立构造时退回私有实例（行为同字段快照）。
    locale: locale,
    strings: strings,
  );
  String get sourceLabel => switch (connection.source) {
    PositionSource.direct => strings.sourceDirect,
    PositionSource.shared => strings.sourceShared,
  };

  /// 语言变化后由 [AppServices] 调用：重译已缓存的状态、警告与错误说明
  /// （服务端原始报错保持原文），并通知监听的界面刷新文案。
  @override
  void notifyStringsChanged() {
    final builder = _statusBuilder;
    if (builder != null) status = builder(strings);
    final warningBuilder = _warningBuilder;
    if (warningBuilder != null) warning = warningBuilder(strings);
    final current = problem;
    if (current != null) {
      // 分类关键字同时匹配中英文，重译不改变补救动作；retryable/delay
      // 保留失败时的判定（自动重连行为不随语言变化）。
      final explained = FriendlyError.explain(current.raw, strings);
      problem = FriendlyError(
        title: explained.title,
        hint: explained.hint,
        action: explained.action,
        retryable: current.retryable,
        retryDelay: current.retryDelay,
        raw: current.raw,
      );
    }
    notifyListeners();
  }

  final PositionSocket Function() _socketFactory;

  /// 自动重连的退避间隔，用完后一直使用最后一项。
  final List<Duration> retryDelays;

  /// 选中角色变化时调用，用于持久化。
  void Function(String key)? onRoleSelected;

  // ---- 连接状态 ----

  String status = '';
  String? warning;
  final connection = PositionConnection();
  bool get isError => connection.error;
  bool get isConnecting => connection.connecting;
  bool get isConnected => connection.connected;
  PositionPhase get phase => connection.phase;
  bool hasTokens = true;

  /// 当前的错误说明与补救办法；正常时为 null。
  FriendlyError? problem;

  /// 登录失败的账号（id → 原因），账号管理页据此提示重新登录。
  Map<String, String> failedAccounts = const {};

  /// 下一次自动重连的时间；没有计划重连时为 null。
  DateTime? nextRetryAt;

  /// 当前角色尚未同意森空岛“位置同步”政策，需要用户确认。
  bool policyRequired = false;

  PositionSnapshot? position;
  int positionRevision = 0;
  DateTime? positionReceivedAt;
  String? mapId;
  String? levelId;
  List<RoleSession> roles = const [];
  RoleSession? activeRole;
  String? selectedRoleKey;

  int _runId = 0;
  PositionTiming? _timing;
  PositionSocket? _socket;

  bool _disposed = false;
  int _retryAttempt = 0;
  bool _refreshedAuthorization = false;
  Timer? _retryTimer;
  Timer? _retryTicker;

  /// 距离下一次自动重连的秒数。
  int? get retryInSeconds {
    final at = nextRetryAt;
    if (at == null) return null;
    final seconds = (at.difference(DateTime.now()).inMilliseconds / 1000)
        .ceil();
    return seconds < 0 ? 0 : seconds;
  }

  /// A manual reconnect also refreshes credentials and authorization state.
  Future<void> reconnect() async {
    if (_disposed || isConnecting) return;
    sessions.clear();
    await start();
  }

  /// 连接；[automatic] 为 true 表示由自动重连触发，不重置退避计数。
  Future<void> start({bool automatic = false}) async {
    if (_disposed) return;
    if (gameWindowPresent != null) {
      _gameWatch ??= Timer.periodic(const Duration(seconds: 1), (_) {
        final hadGame = _lastGameWindow == true;
        final present = _readGameWindow();
        if (hadGame && !present && isConnected) {
          _autoRetryWanted = true;
          final role = activeRole;
          if (role != null) sessions.invalidatePolicy(role);
          _checkGameWindow();
          return;
        }
        if (!_autoRetryWanted || isConnecting || isConnected) {
          return;
        }
        final wasWaiting = _waitingForGame;
        if (_checkGameWindow() && wasWaiting) unawaited(start(automatic: true));
      });
      _readGameWindow();
      if (automatic && !_checkGameWindow()) return;
    }
    _autoRetryWanted = false;
    final run = ++_runId;
    _timing?.flush();
    _timing = PositionTiming('monitor')..stage('start');
    // Block repeated clicks while the previous transport is being closed.
    connection.transition(PositionPhase.connecting);
    _notify();
    _cancelRetry();
    _publisher?.pause();
    if (!automatic) {
      _retryAttempt = 0;
      _refreshedAuthorization = false;
    }
    final previous = _socket;
    _socket = null;
    await previous?.close();
    if (run != _runId) return;
    _timing?.stage('previous_transport_closed');

    connection.transition(PositionPhase.connecting);
    _setStatus((s) => automatic ? s.statusReconnecting : s.statusConnecting);
    // 统一走 _setWarning：连同重译构造器一起清除，否则语言切换会把
    // 已消失的旧警告重新生成出来。
    _setWarning(null);
    problem = null;
    policyRequired = false;
    connection.source = PositionSource.direct;
    position = null;
    positionReceivedAt = null;
    mapId = null;
    levelId = null;
    _notify();

    String? failure;

    /// 失败说明的构造器：应用自己生成的失败文案可在语言变化后重译；
    /// 服务端原始报错保持原文（为 null）。
    String Function(AppStrings)? failureBuilder;
    bool? retryable;
    RoleSession? authorizingRole;
    try {
      final profile = accounts;
      if (profile != null) selectedRoleKey = await profile.selectedRole();
      if (run != _runId) return;
      RoleSession role;
      if (profile?.isCloud == true && !profile!.useLocalCredentials) {
        if (profile.gameRoles.isEmpty) await profile.refreshBindings();
        if (run != _runId) return;
        roles = profile.cloudSessions();
        hasTokens = roles.isNotEmpty;
        if (roles.isEmpty) {
          throw SklandException(strings.bindRolesFirst);
        }
        final selected = roles.firstWhere(
          (r) => r.key == selectedRoleKey,
          orElse: () => roles.first,
        );
        role = await sessions.cloud(selected);
      } else {
        final stored = await tokens.list();
        if (run != _runId) return;
        hasTokens = stored.isNotEmpty;
        if (stored.isEmpty) {
          roles = const [];
          activeRole = null;
          failedAccounts = const {};
          _setStatus((s) => s.statusNotLoggedIn);
          _setWarning((s) => s.warningLoginRequired);
          return;
        }
        final results = await Future.wait(
          stored.map((t) => _loadSessions(t, tokens)),
        );
        if (run != _runId) return;
        roles = [for (final result in results) ...result.sessions];
        failedAccounts = {
          for (final result in results)
            if (result.error != null) result.tokenId: result.error!,
        };
        if (roles.isEmpty) {
          throw SklandException(
            failedAccounts.isNotEmpty
                ? failedAccounts.values.first
                : strings.noEndfieldRoles,
          );
        }
        final defaultAccount = await profile?.guest.defaultAccount();
        role = roles.firstWhere(
          (r) => r.key == selectedRoleKey,
          orElse: () => roles.firstWhere(
            (r) => r.tokenId == defaultAccount,
            orElse: () => roles.first,
          ),
        );
        if (failedAccounts.isNotEmpty) {
          _setWarning((s) => s.warningSomeAccountsFailed);
        }
      }
      if (run != _runId) return;
      activeRole = role;
      selectedRoleKey = role.key;
      authorizingRole = role;
      _timing?.stage('direct_account_ready');
      if (!await sessions.policyAgreed(role)) {
        if (run != _runId) return;
        policyRequired = true;
        failure = strings.policyRequiredMessage;
        failureBuilder = (s) => s.policyRequiredMessage;
        return;
      }
      final websocketToken = await sessions.socketToken(role);
      if (run != _runId) return;
      authorizingRole = null;
      _refreshedAuthorization = false;
      _timing?.stage('official_token_ready');
      final bound = profile?.isCloud == true
          ? profile!
                .cloudSessions()
                .where(
                  (candidate) =>
                      candidate.region == role.region &&
                      candidate.binding.roleId == role.binding.roleId &&
                      candidate.binding.serverId == role.binding.serverId,
                )
                .firstOrNull
          : null;
      if (bound == null || _publisher?.matches(bound) == false) {
        final previousPublisher = _publisher;
        _publisher = null;
        if (previousPublisher != null) {
          unawaited(previousPublisher.close(handoff: true));
        }
      }
      if (bound != null && _publisher == null) {
        _publisher = DesktopPositionPublisher(
          profile!.api,
          bound,
          onSyncChanged: _notify,
        )..start();
      }
      _setStatus((s) => s.statusConnectedWaiting(role.displayName));
      AppLog.instance.info('已连接 ${role.displayName}');
      _notify();

      final socket = _socket = _socketFactory();
      final reason = await socket.run(
        websocketToken: websocketToken,
        role: role.binding,
        region: role.region,
        language: client.languageProvider?.call(),
        strings: strings,
        onSubscribed: () {
          if (run != _runId) return;
          connection.transition(PositionPhase.connected);
          _notify();
        },
        onPosition: (p, map, level) {
          _acceptPosition(run, p, map, level, DateTime.now());
        },
        onPositionMessage: relay?.offer,
      );
      if (run == _runId && reason != null) {
        failure = reason;
        failureBuilder = null;
        sessions.invalidatePolicy(role);
        // 断开原因在此边界分类一次：只有凭据被拒（code 10002 / 鉴权信息
        // 无效等）才刷新角色凭据并保持自动重试；其余原因是否自动重连由
        // 展示层分类（FriendlyError）决定。
        if (classifySocketCloseReason(reason) == ServiceErrorKind.auth) {
          sessions.invalidateRoleAccount(role);
          retryable = true;
        }
      }
    } on ApiException catch (e) {
      failure = e.message;
      failureBuilder = null;
    } on SklandException catch (e) {
      failure = e.message;
      failureBuilder = null;
      final role = authorizingRole;
      if (run == _runId &&
          role != null &&
          !_refreshedAuthorization &&
          // 分类在错误产生处已判定（service_error.dart）：登录失效或凭据
          // 被拒才刷新角色凭据并自动重试一次。
          e.kind == ServiceErrorKind.auth) {
        sessions.invalidateRoleAccount(role);
        _refreshedAuthorization = true;
        failure = strings.authRefreshMessage;
        failureBuilder = (s) => s.authRefreshMessage;
        retryable = true;
      }
    } catch (e, stack) {
      AppLog.instance.error('连接异常', e, stack);
      failure = strings.connectionFailed;
      failureBuilder = (s) => s.connectionFailed;
    } finally {
      if (run == _runId) {
        final publisher = _publisher;
        _publisher = null;
        if (publisher != null) unawaited(publisher.close());
        connection.transition(PositionPhase.idle);
        position = null;
        positionReceivedAt = null;
        mapId = null;
        levelId = null;
        if (failure != null) {
          _fail(failure, retryable: retryable, builder: failureBuilder);
        }
        _notify();
      }
    }
  }

  void _fail(
    String reason, {
    bool? retryable,
    String Function(AppStrings)? builder,
  }) {
    _setStatus(builder ?? (_) => reason);
    connection.transition(PositionPhase.failed);
    final original = FriendlyError.explain(reason, strings);
    final explained = problem = retryable == null
        ? original
        : FriendlyError(
            title: original.title,
            hint: original.hint,
            action: original.action,
            retryable: retryable,
            retryDelay: original.retryDelay,
            raw: reason,
          );
    AppLog.instance.warn('连接失败：$reason');
    _autoRetryWanted = explained.retryable;
    if (explained.retryable && _checkGameWindow()) _scheduleRetry(explained);
  }

  bool _readGameWindow() {
    final present = gameWindowPresent?.call() ?? true;
    if (present && _lastGameWindow == false) _gameDetectedAt = DateTime.now();
    if (!present) _gameDetectedAt = null;
    _lastGameWindow = present;
    return present;
  }

  bool _checkGameWindow() {
    if (_disposed) return false;
    if (gameWindowPresent == null) return true;
    if (!_readGameWindow()) {
      if (!_waitingForGame || nextRetryAt != null) {
        _runId++;
        _cancelRetry();
        final socket = _socket;
        final publisher = _publisher;
        _socket = null;
        _publisher = null;
        unawaited(socket?.close());
        if (publisher != null) unawaited(publisher.close());
        connection.transition(PositionPhase.waitingForGame);
        _waitingForGame = true;
        _gameDetectedAt = null;
        position = null;
        positionReceivedAt = null;
        mapId = null;
        levelId = null;
        problem = null;
        _setStatus((_) => _openGamePrompt);
        // 同 start()：连同重译构造器一起清除，语言切换后不复活。
        _setWarning(null);
        _notify();
      }
      if (status != _openGamePrompt) {
        _setStatus((_) => _openGamePrompt);
        problem = null;
        _notify();
      }
      return false;
    }
    if (!_waitingForGame && _gameDetectedAt == null) return true;
    _waitingForGame = true;
    _gameDetectedAt ??= DateTime.now();
    nextRetryAt = _gameDetectedAt!.add(const Duration(seconds: 30));
    if (DateTime.now().isBefore(nextRetryAt!)) {
      connection.transition(PositionPhase.waitingForGame);
      _setStatus((s) => s.statusGameDetected);
      _notify();
      return false;
    }
    _waitingForGame = false;
    _gameDetectedAt = null;
    nextRetryAt = null;
    return true;
  }

  void _stopGameWatch() {
    _gameWatch?.cancel();
    _gameWatch = null;
    _autoRetryWanted = false;
  }

  void _acceptPosition(
    int run,
    PositionSnapshot p,
    String? map,
    String? level,
    DateTime observed,
  ) {
    if (run != _runId) return;
    final received = _timing?.begin();
    position = p;
    positionRevision++;
    positionReceivedAt = observed;
    if (map != null && map.isNotEmpty) {
      if (map != mapId) levelId = null;
      mapId = map;
    }
    if (level != null && level.isNotEmpty) levelId = level;
    _publisher?.offer(p, mapId, levelId);
    _setStatus((s) => s.statusPositionUpdated);
    connection.transition(PositionPhase.connected);
    problem = null;
    _retryAttempt = 0;
    _notify();
    if (received != null) _timing?.end(received);
  }

  void _scheduleRetry(FriendlyError problem) {
    final delay =
        problem.retryDelay ??
        retryDelays[_retryAttempt.clamp(0, retryDelays.length - 1)];
    _retryAttempt++;
    nextRetryAt = DateTime.now().add(delay);
    _retryTicker = Timer.periodic(const Duration(seconds: 1), (_) => _notify());
    _retryTimer = Timer(delay, () {
      _cancelRetry();
      start(automatic: true);
    });
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryTicker?.cancel();
    _retryTicker = null;
    nextRetryAt = null;
  }

  Future<({String tokenId, List<RoleSession> sessions, String? error})>
  _loadSessions(StoredToken token, TokenRepository repository) async {
    try {
      final loaded = await sessions.local(token);
      final label = loaded.map((r) => r.displayName).join('、');
      if (label.isNotEmpty) unawaited(repository.setLabel(token.id, label));
      return (tokenId: token.id, sessions: loaded, error: null);
    } on SklandException catch (e) {
      return (
        tokenId: token.id,
        sessions: const <RoleSession>[],
        error: e.message,
      );
    } catch (_) {
      return (
        tokenId: token.id,
        sessions: const <RoleSession>[],
        error: strings.loadFailed,
      );
    }
  }

  /// 用户确认后代为同意位置同步政策并重新连接。
  Future<void> agreePolicyAndConnect() async {
    final role = activeRole;
    if (role == null) return;
    try {
      await client.agreePositionPolicy(
        role.credential,
        role.binding,
        role.region,
      );
      sessions.markPolicyAgreed(role);
      AppLog.instance.info('已同意位置同步政策 ${role.displayName}');
    } on SklandException catch (e) {
      _fail(e.message);
      _notify();
      return;
    }
    await start();
  }

  Future<void> switchRole(String key) async {
    await accounts?.beforeIdentityChange?.call();
    selectedRoleKey = key;
    await accounts?.selectRole(key);
    onRoleSelected?.call(key);
    await start();
  }

  Future<void> disconnect() async {
    _stopGameWatch();
    _timing?.flush();
    _timing = null;
    _runId++;
    final publisher = _publisher;
    _publisher = null;
    _cancelRetry();
    final socket = _socket;
    _socket = null;
    await socket?.close();
    await publisher?.close(handoff: true);
    connection.transition(PositionPhase.stopped);
    position = null;
    positionReceivedAt = null;
    mapId = null;
    levelId = null;
    _setStatus((s) => s.statusDisconnectedMessage);
    problem = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _stopGameWatch();
    _disposed = true;
    _runId++;
    _cancelRetry();
    final socket = _socket;
    final publisher = _publisher;
    unawaited(() async {
      await socket?.close();
      await publisher?.close(handoff: true);
    }());
    super.dispose();
  }
}
