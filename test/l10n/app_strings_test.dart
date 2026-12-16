import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

void main() {
  test('语言回退口径统一：未知语言回退中文（与服务层一致）', () async {
    const delegate = AppStringsDelegate();
    expect(await delegate.load(const Locale('en')), const AppStringsEn());
    expect(await delegate.load(const Locale('zh')), const AppStringsZh());
    // 服务层（appStringsForLocale / X-Language）对英文之外的语言一律回退
    // 中文；界面代理使用同一口径，不再回退英文。
    expect(await delegate.load(const Locale('fr')), const AppStringsZh());
    expect(await delegate.load(const Locale('ja')), const AppStringsZh());
  });

  test('appStringsForLocale 与代理回退同一口径', () {
    expect(appStringsForLocale('en'), const AppStringsEn());
    expect(appStringsForLocale('zh'), const AppStringsZh());
    expect(appStringsForLocale('fr'), const AppStringsZh());
    expect(appStringsForLocale('zh-CN'), const AppStringsZh());
    expect(appStringsForLocale('ja'), const AppStringsZh());
  });

  test('蹭缝速度显示：慢速（<0.02 m/s）四位小数，其余三位', () {
    const en = AppStringsEn();
    const zh = AppStringsZh();
    // 只锁定数值精度（单位与措辞是翻译层面的事，不在这里断言）：
    // 慢速四位：0.0156 → "0.0156"（三位会丢成 0.016）。
    expect(en.formatSpeed(0.0156), contains('0.0156'));
    expect(zh.formatSpeed(0.0156), contains('0.0156'));
    // 常速三位：0.123 → "0.123"。
    expect(en.formatSpeed(0.123), contains('0.123'));
    expect(zh.formatSpeed(0.123), contains('0.123'));
    // 阈值边界：恰好 0.02 用三位；0.0199 用四位。
    expect(en.formatSpeed(0.02), contains('0.020'));
    expect(en.formatSpeed(0.0199), contains('0.0199'));
    expect(zh.formatSpeed(0.02), contains('0.020'));
    expect(zh.formatSpeed(0.0199), contains('0.0199'));
  });

  test('应用支持语言列表：未支持系统语言按默认解析回退中文', () {
    // supportedLocales 中文在前：Flutter 默认解析
    // （basicLocaleListResolution）对未匹配语言回退到第一个支持的语言，
    // 与服务层 appStringsForLocale「英文之外一律中文」同一口径（旧列表
    // en 在前，ja/fr 系统语言界面回退英文而服务层中文）。
    expect(
      basicLocaleListResolution(const [Locale('ja')], ziplinerSupportedLocales),
      const Locale('zh'),
    );
    expect(
      basicLocaleListResolution(const [Locale('fr')], ziplinerSupportedLocales),
      const Locale('zh'),
    );
    // 支持的语言照常匹配。
    expect(
      basicLocaleListResolution(const [Locale('en')], ziplinerSupportedLocales),
      const Locale('en'),
    );
    expect(
      basicLocaleListResolution(const [
        Locale('en', 'US'),
      ], ziplinerSupportedLocales),
      const Locale('en'),
    );
    expect(
      basicLocaleListResolution(const [Locale('zh')], ziplinerSupportedLocales),
      const Locale('zh'),
    );
    // 系统语言未就绪时同样回退中文。
    expect(
      basicLocaleListResolution(null, ziplinerSupportedLocales),
      const Locale('zh'),
    );
  });
}
