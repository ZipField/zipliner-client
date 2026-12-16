import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:zipliner_client/app/app_info.dart';
import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/widgets/section_body.dart';

class _Faq {
  const _Faq(this.question, this.answer);

  final String question;
  final String answer;
}

List<_Faq> _gettingStarted(AppStrings s) => [
  _Faq(s.faqStep1Title, s.faqStep1Body),
  _Faq(s.faqStep2Title, s.faqStep2Body),
  _Faq(s.faqStep3Title, s.faqStep3Body),
];

List<_Faq> _faqs(AppStrings s) => [
  _Faq(s.faqNoCoordinatesTitle, s.faqNoCoordinatesBody),
  _Faq(s.faqLoginExpiredTitle, s.faqLoginExpiredBody),
  _Faq(s.faqCoordinateWindowTitle, s.faqCoordinateWindowBody),
  _Faq(s.faqFollowTitle, s.faqFollowBody),
  _Faq(s.faqHotkeyTitle, s.faqHotkeyBody),
  _Faq(s.faqSafetyTitle, s.faqSafetyBody),
  _Faq(s.faqOtherToolsTitle, s.faqOtherToolsBody),
  _Faq(s.faqSmartScreenTitle, s.faqSmartScreenBody),
  _Faq(s.faqCrashTitle, s.faqCrashBody),
];

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return TfScaffold(
      title: strings.helpTitle,
      body: TfListView(
        children: [
          _FaqSection(
            title: strings.helpSectionQuickStart,
            items: _gettingStarted(strings),
          ),
          _FaqSection(title: strings.helpSectionFaq, items: _faqs(strings)),
          TfSection(
            title: strings.helpSectionMore,
            children: [
              TfListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: Text(strings.submitIssue),
                subtitle: const Text(AppInfo.issuesPage),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => launchUrl(Uri.parse(AppInfo.issuesPage)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FaqSection extends StatelessWidget {
  const _FaqSection({required this.title, required this.items});

  final String title;
  final List<_Faq> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TfSection(
      title: title,
      children: [
        for (final item in items)
          SectionBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(item.question, style: theme.textTheme.titleSmall),
                Text(item.answer, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
      ],
    );
  }
}
