import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/accounts/application/game_account_login_client.dart';

import 'package:zipliner_client/features/accounts/presentation/login/login_error.dart';
import 'package:zipliner_client/features/accounts/presentation/login/login_form_widgets.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class SkportLogin extends StatefulWidget {
  const SkportLogin({super.key, required this.client, required this.onToken});

  final GameAccountLoginClient client;
  final void Function(String? token) onToken;

  @override
  State<SkportLogin> createState() => _SkportLoginState();
}

class _SkportLoginState extends State<SkportLogin> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  String? _message;
  bool _error = false;
  bool _busy = false;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final strings = AppStrings.of(context);
    final account = _account.text.trim();
    final password = _password.text;
    if (!account.contains('@')) {
      return _show(strings.emailRequired, error: true);
    }
    if (password.isEmpty) return _show(strings.passwordRequired, error: true);
    setState(() => _busy = true);
    _show(strings.signingIn);
    final client = widget.client;
    try {
      final token = await client.emailPasswordLogin(account, password);
      if (mounted) widget.onToken(token);
    } catch (e) {
      if (mounted) {
        _show(
          loginErrorMessage(e, strings.emailPasswordLoginFailed),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message, {bool error = false}) => setState(() {
    _message = message;
    _error = error;
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return LoginFormCard(
      children: [
        Text(strings.skportHint, style: Theme.of(context).textTheme.bodySmall),
        TfTextField(
          controller: _account,
          placeholder: strings.emailField,
          prefixIcon: Icons.alternate_email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: [AutofillHints.email],
          textInputAction: TextInputAction.next,
        ),
        TfTextField(
          controller: _password,
          placeholder: strings.fieldPassword,
          prefixIcon: Icons.lock_outline,
          obscureText: _obscure,
          suffixIcon: _obscure
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          suffixTooltip: _obscure ? strings.showPassword : strings.hidePassword,
          onSuffixTap: () => setState(() => _obscure = !_obscure),
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _login(),
        ),
        if (_message != null)
          LoginStatusLine(message: _message!, error: _error),
        TfButton(
          label: strings.loginDefaultTitle,
          icon: Icons.login,
          expanded: true,
          loading: _busy,
          onPressed: _login,
        ),
      ],
    );
  }
}
