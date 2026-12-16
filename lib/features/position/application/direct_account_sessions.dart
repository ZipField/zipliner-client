import 'package:zipliner_client/features/accounts/application/client_accounts.dart';
import 'package:zipliner_client/features/accounts/storage/token_store.dart';
import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// Successful account setup belongs to this app session, not a socket attempt.
class DirectAccountSessions {
  DirectAccountSessions(
    this.client,
    this.accounts, {
    AppStrings? strings,
    AppLocale? locale,
  }) : _locale = locale ?? AppLocale(strings ?? const AppStringsZh());
  final SklandClient client;
  final ClientAccounts? accounts;

  /// 统一文案状态；独立构造时持有私有实例，组合根传入共享实例后跟随语言。
  final AppLocale _locale;

  /// 当前语言文案（按需从 [_locale] 读取，语言变化后自动是新值）。
  AppStrings get strings => _locale.strings;
  final _local = <String, Future<List<RoleSession>>>{};
  final _credentials = <String, Future<CredentialResult>>{};
  final _policies = <String, Future<bool>>{};
  final _localVersions = <String, String>{};

  String _accountKey(RoleSession role) => role.gameAccountId == null
      ? 'local:${role.tokenId}'
      : '${accounts?.profileId ?? 'cloud'}:${role.tokenId}';
  String _roleKey(RoleSession role) => '${_accountKey(role)}:${role.key}';

  Future<T> _once<T>(
    Map<String, Future<T>> cache,
    String key,
    Future<T> Function() load,
  ) {
    final existing = cache[key];
    if (existing != null) return existing;
    late Future<T> pending;
    pending = Future<T>.sync(load).then(
      (value) => value,
      onError: (Object error, StackTrace stack) {
        if (identical(cache[key], pending)) cache.remove(key);
        Error.throwWithStackTrace(error, stack);
      },
    );
    cache[key] = pending;
    return pending;
  }

  Future<List<RoleSession>> local(StoredToken token) {
    final key = 'local:${token.id}';
    final version = '${token.region.name}:${token.token}';
    if (_localVersions[key] != version) {
      _local.remove(key);
      _policies.removeWhere((k, _) => k.startsWith('$key:'));
      _localVersions[key] = version;
    }
    return _once(_local, key, () async {
      final credential = await client.login(token.token, token.region);
      final bindings = await client.getRoleBindings(credential, token.region);
      return [
        for (final binding in bindings)
          RoleSession(
            tokenId: token.id,
            region: token.region,
            credential: credential,
            binding: binding,
            strings: strings,
          ),
      ];
    });
  }

  Future<RoleSession> cloud(RoleSession role) async {
    final profile = accounts!;
    final owner = profile.profileId;
    final credential = await _once(_credentials, _accountKey(role), () async {
      final token = await profile.directTokenFor(role);
      return client.login(token.token, token.region);
    });
    if (!profile.isCloud || profile.profileId != owner) {
      throw SklandException(strings.accountSwitchedReconnect);
    }
    return RoleSession(
      tokenId: role.tokenId,
      region: role.region,
      credential: credential,
      binding: role.binding,
      gameAccountId: role.gameAccountId,
      strings: strings,
    );
  }

  Future<bool> policyAgreed(RoleSession role) => _once(
    _policies,
    _roleKey(role),
    () => client.hasAgreedPositionPolicy(
      role.credential,
      role.binding,
      role.region,
    ),
  );

  void markPolicyAgreed(RoleSession role) {
    _policies[_roleKey(role)] = Future.value(true);
  }

  void invalidatePolicy(RoleSession role) {
    _policies.remove(_roleKey(role));
  }

  /// Request a fresh token for each new position WebSocket.
  Future<String> socketToken(RoleSession role) =>
      client.getWebSocketToken(role.credential, role.region);

  void invalidateAccount(String id, {required bool cloud}) {
    final key = cloud ? '${accounts?.profileId ?? 'cloud'}:$id' : 'local:$id';
    _local.remove(key);
    _credentials.remove(key);
    _policies.removeWhere((k, _) => k.startsWith('$key:'));
    _localVersions.remove(key);
  }

  void invalidateRoleAccount(RoleSession role) {
    invalidateAccount(role.tokenId, cloud: role.gameAccountId != null);
  }

  void clear() {
    _local.clear();
    _credentials.clear();
    _policies.clear();
    _localVersions.clear();
  }
}
