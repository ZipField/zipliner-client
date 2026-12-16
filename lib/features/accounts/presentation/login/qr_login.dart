import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/accounts/application/game_account_login_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/shared/http/api_exception.dart';

import 'package:zipliner_client/features/accounts/presentation/login/login_error.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class QrLogin extends StatefulWidget {
  const QrLogin({super.key, required this.client, required this.onToken});

  final GameAccountLoginClient client;

  final void Function(String? token) onToken;

  @override
  State<QrLogin> createState() => _QrLoginState();
}

class _QrLoginState extends State<QrLogin> {
  static const _pollInterval = Duration(milliseconds: 1500);
  static const _networkRetry = Duration(seconds: 4);

  QrSession? _session;
  String _status = '';
  bool _error = false;
  bool _confirmed = false;
  Timer? _timer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    // AppStrings.of 需要 Localizations，推迟到首帧之后。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final generation = ++_generation;
    final strings = AppStrings.of(context);
    _timer?.cancel();
    setState(() {
      _session = null;
      _status = strings.qrGenerating;
      _error = false;
      _confirmed = false;
    });
    final client = widget.client;
    try {
      final session = await client.createQrSession();
      if (!mounted || generation != _generation) return;
      setState(() {
        _session = session;
        _status = strings.qrScanPrompt;
      });
      _schedulePoll(generation, session, _pollInterval);
    } catch (e) {
      if (mounted && generation == _generation) {
        _fail(loginErrorMessage(e, strings.qrLoginFailed));
      }
    }
  }

  void _schedulePoll(int generation, QrSession session, Duration delay) {
    _timer = Timer(delay, () => unawaited(_poll(generation, session)));
  }

  Future<void> _poll(int generation, QrSession session) async {
    final strings = AppStrings.of(context);
    try {
      final status = await widget.client.pollQrStatus(session.scanId);
      if (!mounted || generation != _generation) return;
      switch (status.state) {
        case QrState.pendingScan:
        case QrState.pendingConfirm:
          setState(
            () => _status =
                status.message ??
                (status.state == QrState.pendingScan
                    ? strings.qrWaitingScan
                    : strings.qrWaitingConfirm),
          );
          _schedulePoll(generation, session, _pollInterval);
        case QrState.confirmed:
          setState(() {
            _confirmed = true;
            _status = strings.qrConfirmed;
          });
          widget.onToken(status.token ?? '');
        case QrState.error:
          _fail(status.message ?? strings.qrStatusError);
      }
    } catch (e) {
      if (!mounted || generation != _generation) return;
      if (e is SklandNetworkException ||
          e is ApiException &&
              (e.isNetworkError || (e.statusCode ?? 0) >= 500)) {
        setState(() => _status = strings.qrPollRetry);
        _schedulePoll(generation, session, _networkRetry);
      } else {
        _fail(loginErrorMessage(e, strings.qrLoginFailed));
      }
    }
  }

  void _fail(String message) {
    _timer?.cancel();
    setState(() {
      _status = message;
      _error = true;
      _session = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final strings = AppStrings.of(context);
    return TfCard(
      child: Column(
        children: [
          if (!_error)
            SizedBox.square(
              dimension: 226,
              child: session == null
                  ? const Center(child: TfProgress.circular())
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: QrImageView(
                          data: session.scanUrl,
                          errorCorrectionLevel: QrErrorCorrectLevel.Q,
                        ),
                      ),
                    ),
            ),
          const SizedBox(height: 12),
          Text(
            _status,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _error ? Theme.of(context).colorScheme.error : null,
            ),
          ),
          const SizedBox(height: 4),
          if (!_error && !_confirmed && session != null)
            Text(
              strings.qrInstruction,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 12),
          _error
              ? TfButton(
                  label: strings.refreshQrCode,
                  icon: Icons.refresh,
                  onPressed: _start,
                )
              : TfButton.secondary(
                  label: strings.refreshQrCode,
                  icon: Icons.refresh,
                  onPressed: session == null || _confirmed ? null : _start,
                ),
        ],
      ),
    );
  }
}
