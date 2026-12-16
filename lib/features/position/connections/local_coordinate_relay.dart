import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';

enum RelayStatus { off, waiting, listening, portInUse, failed }

/// 本机 WebSocket 服务，把官方坐标消息的原文转给本机的其他工具。
class LocalCoordinateRelay extends ChangeNotifier {
  LocalCoordinateRelay([this._port = defaultPort]);

  static const defaultPort = 17500;

  /// 下游来不及读取时最多积压的坐标条数，超过即断开该下游，不积压旧坐标。
  static const maxQueued = 16;
  static const retryDelay = Duration(seconds: 3);

  int _port;
  int get port => _port;
  String get address => 'ws://127.0.0.1:$port';

  bool _enabled = false;
  Listenable? _upstream;
  bool Function()? _receiving;
  RelayStatus _status = RelayStatus.off;
  RelayStatus get status => _status;

  /// 已接入的下游工具数量。
  int get connections => _clients.length;

  HttpServer? _server;
  final _clients = <_RelayClient>[];
  Future<void>? _opening;
  DateTime? _retryAfter;
  int _generation = 0;

  /// 上游状态变化时据此开始或停止监听；[receiving] 表示上游正在送达坐标。
  void attach(Listenable upstream, bool Function() receiving) {
    _upstream = upstream..addListener(_sync);
    _receiving = receiving;
    _sync();
  }

  void configure({required bool enabled, required int port}) {
    if (_server != null && port != _port) stop();
    _enabled = enabled;
    _port = port;
    _retryAfter = null;
    _sync();
  }

  /// 转发一条官方坐标消息的原文。
  void offer(String raw) {
    _sync();
    for (final client in _clients.toList()) {
      if (client.queued >= maxQueued) {
        AppLog.instance.info('本机坐标转发的下游读取过慢，已断开');
        _clients.remove(client);
        unawaited(_disconnect(client.socket));
        continue;
      }
      client.queued++;
      client.sends = client.sends
          .then((_) => client.socket.addStream(Stream<String>.value(raw)))
          .then(
            (_) => client.queued--,
            onError: (Object _) {
              client.queued--;
            },
          );
    }
  }

  void stop() {
    _generation++;
    _retryAfter = null;
    final server = _server;
    final clients = _clients.toList();
    _server = null;
    _clients.clear();
    for (final client in clients) {
      unawaited(_disconnect(client.socket));
    }
    if (server != null) unawaited(server.close(force: true));
    if (_status != RelayStatus.off) {
      _status = RelayStatus.off;
      _notify();
    }
  }

  void _sync() {
    if (_enabled && (_receiving?.call() ?? false)) {
      unawaited(_ensureListening());
    } else {
      stop();
      if (_enabled && _status != RelayStatus.waiting) {
        _status = RelayStatus.waiting;
        _notify();
      }
    }
  }

  Future<void> _ensureListening() async {
    if (_server != null || _opening != null) return;
    final retryAt = _retryAfter;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) return;
    final generation = _generation;
    final opening = _opening = _listen(generation);
    try {
      await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<void> _listen(int generation) async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      if (generation != _generation) {
        server.close(force: true);
        return;
      }
      _server = server;
      _status = RelayStatus.listening;
      _notify();
      server.listen(
        (request) => unawaited(_accept(server, request)),
        onError: (Object error) {
          AppLog.instance.warn('本机坐标转发监听中断：$error');
          if (identical(_server, server)) stop();
        },
      );
    } on SocketException catch (error) {
      if (generation != _generation) return;
      _retryAfter = DateTime.now().add(retryDelay);
      _status = switch (error.osError?.errorCode) {
        48 || 98 || 10048 => RelayStatus.portInUse,
        _ => RelayStatus.failed,
      };
      AppLog.instance.warn('本机坐标转发无法监听 $address：${error.message}');
      _notify();
    }
  }

  Future<void> _accept(HttpServer server, HttpRequest request) async {
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(request);
    } catch (_) {
      return;
    }
    if (!identical(_server, server)) {
      unawaited(_disconnect(socket));
      return;
    }
    final client = _RelayClient(socket);
    _clients.add(client);
    socket.listen(
      (_) {},
      onDone: () => _clients.remove(client),
      onError: (Object _) => _clients.remove(client),
      cancelOnError: true,
    );
  }

  static Future<void> _disconnect(WebSocket socket) async {
    try {
      await socket.close();
    } catch (_) {
      // 对端或 dart:io 已经关闭了这条连接。
    }
  }

  void _notify() {
    if (hasListeners) notifyListeners();
  }

  @override
  void dispose() {
    _upstream?.removeListener(_sync);
    stop();
    super.dispose();
  }
}

class _RelayClient {
  _RelayClient(this.socket);

  final WebSocket socket;
  Future<void> sends = Future.value();
  int queued = 0;
}
