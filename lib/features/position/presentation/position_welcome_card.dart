import 'package:zipliner_client/features/position/presentation/position_account_actions.dart';
import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/settings/presentation/help_page.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class PositionWelcomeCard extends StatelessWidget {
  const PositionWelcomeCard({super.key, this.cloud = false});

  final bool cloud;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    Widget step(int n, String title, String detail) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Text(
            '$n',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              Text(detail, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
    final step1Title = cloud
        ? strings.welcomeStep1Cloud
        : strings.welcomeStep1Local;
    return TfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(strings.welcomeTitle, style: theme.textTheme.titleMedium),
          step(1, step1Title, strings.welcomeStep1Detail),
          step(2, strings.welcomeStep2, strings.welcomeStep2Detail),
          step(3, strings.welcomeStep3, strings.welcomeStep3Detail),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TfButton(
                label: step1Title,
                icon: Icons.login,
                onPressed: () => addPositionAccount(context),
              ),
              TfButton.text(
                label: strings.helpButton,
                icon: Icons.help_outline,
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const HelpPage())),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
