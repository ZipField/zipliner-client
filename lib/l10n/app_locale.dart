import 'package:flutter/foundation.dart';

import 'app_strings.dart';

/// 统一的可监听语言文案状态。
///
/// 服务层从它读取当前文案（惰性按需读取）或通过 [LocaleAware] 订阅一次；
/// `AppServices` 在语言偏好变化时只更新这一处状态，不再逐个服务赋值。
/// 新增服务只要拿到同一个 [AppLocale] 就自动跟随语言切换。
class AppLocale extends ChangeNotifier {
  AppLocale([AppStrings initial = const AppStringsZh()]) : _strings = initial;

  AppStrings _strings;

  /// 当前语言的文案。
  AppStrings get strings => _strings;

  set strings(AppStrings value) {
    if (identical(_strings, value)) return;
    _strings = value;
    notifyListeners();
  }
}

/// 订阅统一文案状态的服务的混入：语言变化时刷新文案并通知监听者。
///
/// 服务在构造时调用 [subscribeLocale] 订阅一次；语言切换由 `AppServices`
/// 更新 [AppLocale] 一处状态触发，各服务自己完成重译/通知/重拉等后续动作，
/// 组合根不再逐一赋值。未订阅（独立构造，如测试与显示进程）时行为与
/// 普通可写字段一致。
mixin LocaleAware on ChangeNotifier {
  AppLocale? _locale;

  /// 订阅的统一文案状态；独立构造（未传入 [AppLocale]）时为 null。
  AppLocale? get locale => _locale;

  /// 当前语言文案；由宿主类声明并初始化（构造参数可覆盖初始值），
  /// 语言变化时由 [_onLocaleChanged] 写入新值。
  AppStrings get strings;
  set strings(AppStrings value);

  /// 语言变化后除更新 [strings] 外还要做的事（如按新语言重拉地图名称）；
  /// 在 [notifyStringsChanged] 之前执行。
  void onLocaleStringsChanged() {}

  /// 语言变化后由 [AppLocale] 通知：刷新文案并让监听的界面跟着重建。
  /// 服务可覆盖 [notifyStringsChanged] 做重译等额外工作。
  void notifyStringsChanged() => notifyListeners();

  /// 订阅一次；传入 null（独立构造）时不订阅，[strings] 保持普通字段语义。
  void subscribeLocale(AppLocale? locale) {
    _locale = locale;
    locale?.addListener(_onLocaleChanged);
  }

  void _onLocaleChanged() {
    strings = _locale!.strings;
    onLocaleStringsChanged();
    notifyStringsChanged();
  }

  @override
  void dispose() {
    _locale?.removeListener(_onLocaleChanged);
    super.dispose();
  }
}
