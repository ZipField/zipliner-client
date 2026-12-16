import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/app/app_preferences.dart';
import 'package:zipliner_client/features/weak_network/network_helper_bridge.dart';
import 'package:zipliner_client/features/weak_network/weak_hotkey.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

abstract final class WeakNetworkPrefs {
  static const showOverlay = TfPreferenceKey<bool>(
    'network.showOverlay',
    defaultValue: true,
  );
  static const maximum = TfPreferenceKey<double>(
    'network.maximumSeconds',
    defaultValue: 20,
  );
  static final toggle = TfPreferenceKey<String>(
    'network.toggleHotkey',
    defaultValue: WeakHotkey.toggleDefault.encoded,
  );
  static final release = TfPreferenceKey<String>(
    'network.releaseHotkey',
    defaultValue: WeakHotkey.releaseDefault.encoded,
  );
}

class WeakNetworkController extends ChangeNotifier with LocaleAware {
  WeakNetworkController({
    required this.dataDirectory,
    this.preferences,
    NetworkHelperBridge Function()? helperFactory,
    bool? supported,
    AppStrings? strings,
    AppLocale? locale,
  }) : supported = supported ?? Platform.isWindows,
       strings = strings ?? locale?.strings ?? const AppStringsZh(),
       _helperFactory =
           helperFactory ??
           (() => WindowsNetworkHelper(
             dataDirectory,
             targetExecutable:
                 preferences?.get(AppPreferences.gameExecutable) ??
                 'Endfield.exe',
             strings: strings,
           )) {
    // strings 参数同时是网络助手的构造快照（助手进程随启动创建，语言
    // 切换不重建）；字段本身订阅统一文案状态后跟随语言。
    subscribeLocale(locale);
    coordinateStatus = this.strings.wnCoordinateStatusPrompt;
  }

  final String dataDirectory;
  final TfPreferencesController? preferences;
  final bool supported;
  final NetworkHelperBridge Function() _helperFactory;

  /// 当前语言文案；订阅统一文案状态后跟随语言偏好变化。
  @override
  AppStrings strings;
  final hotkeys = WeakHotkeys();
  NetworkHelperBridge? _helper;
  StreamSubscription<Map<String, dynamic>>? _subscription;
  bool _disposed = false;
  bool _initialized = false;
  bool _confirmingRisk = false;
  bool _riskAcceptedThisSession = false;
  bool enabled = false;
  bool busy = false;
  bool ready = false;
  int active = 0;
  int connecting = 0;
  bool automaticReady = false;
  bool transparentOnly = false;
  int holding = 0;
  int? remaining;
  int releases = 0;
  double elapsed = 0;
  int? _awaitingReleaseRevision;
  Timer? _releaseNotice;
  Timer? _offNotice;
  String? error;
  int driverHelpRevision = 0;
  String? _shutdownError;
  Future<void>? _pendingCleanup;
  bool _shuttingDown = false;
  bool restoringDirect = false;

  String get driverHelp => strings.driverHelp;

  Future<void> _closeHelper(NetworkHelperBridge? helper) {
    if (helper == null) return _pendingCleanup ?? Future<void>.value();
    return _pendingCleanup = _finishHelper(helper);
  }

  Future<void> _finishHelper(NetworkHelperBridge helper) async {
    try {
      await helper.close();
      _shutdownError = null;
    } catch (error) {
      _shutdownError = error.toString();
      AppLog.instance.warn('网络驱动退出清理失败：$error');
    }
  }

  Future<void> shutdown() async {
    _shuttingDown = true;
    _enableRevision++;
    enabled = false;
    ready = false;
    final helper = _helper;
    _helper = null;
    await _closeHelper(helper);
    if (_shutdownError != null) {
      _shuttingDown = false;
      throw StateError(_shutdownError!);
    }
  }

  int _enableRevision = 0;
  int _hotkeyRevision = 0;
  Map<String, dynamic> _positionSample = {'valid': false};
  String coordinateStatus = '';
  bool get coordinatesConnected => _positionSample['valid'] == true;

  void updatePosition(Map<String, dynamic> sample, String status) {
    final wasConnected = coordinatesConnected;
    _positionSample = sample;
    if (!coordinatesConnected) automaticReady = false;
    if (ready) _helper?.send({'command': 'position', 'sample': sample});
    if (coordinateStatus != status || wasConnected != coordinatesConnected) {
      coordinateStatus = status;
      _notify();
    }
  }

  String? get overlayStatus {
    if (!showOverlay) return null;
    if (!enabled) {
      return _offNotice?.isActive == true ? strings.wnOverlayOff : null;
    }
    if (active == 0) return strings.wnOverlayWaitingGame;
    if (transparentOnly) return strings.wnOverlayForwarding;
    if (!automaticReady) return strings.wnOverlayWaitingCoordinates;
    if (_releaseNotice?.isActive == true) return strings.wnOverlayReleased;
    if (holding == 0) return strings.wnOverlayOn;
    return strings.wnOverlayActive(
      elapsed.floor().clamp(0, maximum.round()),
      maximum.round(),
    );
  }

  void _showOffNotice() {
    _releaseNotice?.cancel();
    _offNotice?.cancel();
    _offNotice = Timer(const Duration(seconds: 1), _notify);
  }

  double get maximum => (preferences?.get(WeakNetworkPrefs.maximum) ?? 20)
      .clamp(10, 30)
      .toDouble();
  bool get showOverlay =>
      preferences?.get(WeakNetworkPrefs.showOverlay) ?? true;

  Future<void> setShowOverlay(bool value) async {
    await preferences?.set(WeakNetworkPrefs.showOverlay, value);
    _notify();
  }

  WeakHotkey get toggleHotkey => WeakHotkey.decode(
    preferences?.get(WeakNetworkPrefs.toggle),
    WeakHotkey.toggleDefault,
  );
  WeakHotkey get releaseHotkey => WeakHotkey.decode(
    preferences?.get(WeakNetworkPrefs.release),
    WeakHotkey.releaseDefault,
  );
  String get status {
    if (!supported) return strings.wnStatusUnsupported;
    if (restoringDirect) return strings.wnStatusRestoring;
    if (error != null) return error!;
    if (busy) return strings.wnStatusPreparingHotkey;
    if (!enabled) return strings.wnStatusDisabled;
    if (connecting > 0 && active == 0) return strings.wnStatusConnecting;
    if (active == 0) return strings.wnStatusWaitingGame;
    if (transparentOnly) return strings.wnStatusTransparentOnly;
    if (!automaticReady) return strings.wnStatusWaitingCoordinates;
    if (holding > 0) return strings.wnStatusHolding(remaining);
    return strings.wnStatusDetecting;
  }

  void initialize() {
    if (_initialized || _disposed) return;
    _initialized = true;
    preferences?.addListener(_settingsChanged);
    hotkeys.onChanged = () {
      if (ready) _configure();
    };
    // Register preferences only. The first explicit enable starts the helper;
    // merely visiting the page must never request elevation.
  }

  Future<void> setTargetExecutable(String executable) async {
    if (busy || restoringDirect) {
      throw StateError(strings.wnSwitchWindowBusy);
    }
    if (preferences?.get(AppPreferences.gameExecutable) == executable) return;
    await setEnabled(false);
    busy = true;
    final helper = _helper;
    _helper = null;
    ready = false;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _closeHelper(helper);
      if (_shutdownError != null) throw StateError(_shutdownError!);
      active = 0;
      holding = 0;
      await preferences?.set(AppPreferences.gameExecutable, executable);
    } finally {
      busy = false;
      _notify();
    }
  }

  void _settingsChanged() {
    if (ready) _configure();
    _notify();
  }

  void _configure() => _helper?.send({
    'command': 'configure',
    'maximum': maximum,
    'hotkeys': {
      'toggle': toggleHotkey.helperBinding,
      'release': releaseHotkey.helperBinding,
    },
    'hotkeys_suspended': hotkeys.suspended,
    'hotkey_revision': ++_hotkeyRevision,
  });

  Future<void> setEnabled(
    bool value, {
    Future<bool> Function()? confirmRisk,
  }) async {
    if (!supported || _disposed || _shuttingDown || restoringDirect) return;
    if (value && _confirmingRisk) return;
    if (value && !ready && !busy && !_riskAcceptedThisSession) {
      // Consent is required once per client session. The persisted acknowledgement
      // only skips the first-use countdown; it never bypasses this session's dialog.
      if (confirmRisk == null) return;
      final revision = _enableRevision;
      _confirmingRisk = true;
      bool accepted;
      try {
        accepted = await confirmRisk();
      } finally {
        _confirmingRisk = false;
      }
      if (!accepted ||
          _disposed ||
          _shuttingDown ||
          revision != _enableRevision) {
        return;
      }
      _riskAcceptedThisSession = true;
    }
    final wasEnabled = enabled;
    enabled = value;
    if (value != wasEnabled) {
      elapsed = 0;
      holding = 0;
      _awaitingReleaseRevision = null;
      _releaseNotice?.cancel();
      if (value) {
        _offNotice?.cancel();
      } else {
        _showOffNotice();
      }
    }
    _enableRevision++;
    error = null;
    if (!value) {
      if (ready) {
        _helper?.send({
          'command': 'enable',
          'enabled': false,
          'request_id': _enableRevision,
        });
      }
      remaining = null;
      _notify();
      return;
    }
    if (busy) {
      _notify();
      return;
    }
    if (ready) {
      _helper!.send({
        'command': 'enable',
        'enabled': true,
        'request_id': _enableRevision,
      });
      _notify();
      return;
    }
    await _prepareHelper();
  }

  Future<void> _prepareHelper() async {
    if (_disposed || _shuttingDown || !supported || ready || busy) return;
    busy = true;
    _notify();
    await _closeHelper(null);
    if (_disposed || _shuttingDown) {
      busy = false;
      return;
    }
    final helper = _helper = _helperFactory();
    _subscription = helper.events.listen(
      _event,
      onError: (Object e) => _failed(e.toString()),
    );
    try {
      await helper.start();
      if (_disposed || _shuttingDown) {
        await _closeHelper(helper);
        return;
      }
      ready = true;
      _configure();
      helper.send({'command': 'position', 'sample': _positionSample});
      helper.send({
        'command': 'enable',
        'enabled': enabled,
        'request_id': _enableRevision,
      });
    } catch (e) {
      ready = false;
      _helper = null;
      _failed(e.toString());
      await _closeHelper(helper);
      await _subscription?.cancel();
    } finally {
      busy = false;
      _notify();
    }
  }

  void _event(Map<String, dynamic> message) {
    if (_disposed) return;
    if (message['event'] == 'hotkey') {
      if (!ready ||
          busy ||
          hotkeys.suspended ||
          message['hotkey_revision'] != _hotkeyRevision) {
        return;
      }
      if (message['action'] == 'toggle') {
        unawaited(setEnabled(!enabled));
      } else if (message['action'] == 'release') {
        releaseBacklog();
      }
      return;
    }
    if (message['event'] == 'error') {
      if (message['winerror'] == 2 && message['phase'] == 'driver_open') {
        driverHelpRevision++;
      }
      ready = false;
      final helper = _helper;
      _helper = null;
      final failure = message['message']?.toString() ?? strings.wnDriverError;
      if (message['phase'] == 'reconnect_timeout' && helper != null) {
        restoringDirect = true;
        _failed(failure);
        unawaited(_finishRestoringDirect(helper));
      } else {
        _failed(failure);
        unawaited(_closeHelper(helper));
      }
      return;
    }
    if (message['event'] != 'state') return;
    active = (message['active'] as num?)?.toInt() ?? 0;
    connecting = (message['connecting'] as num?)?.toInt() ?? 0;
    automaticReady = coordinatesConnected && message['automatic_ready'] == true;
    transparentOnly = message['transparent_only'] == true;
    holding = (message['holding'] as num?)?.toInt() ?? 0;
    releases = (message['release_revision'] as num?)?.toInt() ?? 0;
    if (_awaitingReleaseRevision == null ||
        releases >= _awaitingReleaseRevision!) {
      _awaitingReleaseRevision = null;
      remaining = (message['remaining'] as num?)?.toInt();
      elapsed =
          (message['elapsed'] as num?)?.toDouble() ??
          (remaining == null ? 0 : (maximum - remaining!).clamp(0, maximum));
    }
    _notify();
  }

  Future<void> _finishRestoringDirect(NetworkHelperBridge helper) async {
    await _closeHelper(helper);
    restoringDirect = false;
    error = _shutdownError == null
        ? strings.wnReleaseDone
        : strings.wnCleanupUncertain(_shutdownError!);
    _notify();
  }

  void _failed(String message) {
    if (enabled) _showOffNotice();
    enabled = false;
    active = 0;
    connecting = 0;
    automaticReady = false;
    transparentOnly = false;
    error = message;
    AppLog.instance.warn('弱网：$message');
    _notify();
  }

  void releaseBacklog() {
    if (!enabled || !ready) return;
    _helper!.send({'command': 'release_all'});
    elapsed = 0;
    remaining = maximum.ceil();
    _awaitingReleaseRevision = (_awaitingReleaseRevision ?? releases) + 1;
    _releaseNotice?.cancel();
    _releaseNotice = Timer(const Duration(seconds: 1), _notify);
    _notify();
  }

  Future<void> setMaximum(double value) async {
    await preferences?.set(
      WeakNetworkPrefs.maximum,
      value.clamp(10, 30).roundToDouble(),
    );
  }

  Future<void> setHotkey({
    required bool toggle,
    required WeakHotkey binding,
  }) async {
    final other = toggle ? releaseHotkey : toggleHotkey;
    if (binding.sameChord(other)) throw ArgumentError(strings.wnSameHotkey);
    await preferences?.set(
      toggle ? WeakNetworkPrefs.toggle : WeakNetworkPrefs.release,
      binding.encoded,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _releaseNotice?.cancel();
    _offNotice?.cancel();
    preferences?.removeListener(_settingsChanged);
    hotkeys.dispose();
    unawaited(_subscription?.cancel());
    unawaited(_closeHelper(_helper));
    super.dispose();
  }
}
