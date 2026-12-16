import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:zipliner_client/integrations/skland/skland_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// 服务端消息类型，数值与后端 `WsMessageType` 相同。
abstract final class WsMessageType {
  static const auth = 1;
  static const authAck = 2;
  static const heartbeat = 3;
  static const heartbeatAck = 4;
  static const remoteClose = 6;
  static const subscribe = 1011;
  static const position = 1012;
}

class PositionMessage {
  const PositionMessage(
    this.type, {
    this.position,
    this.mapId,
    this.levelId,
    this.error,
  });

  final int type;
  final PositionSnapshot? position;
  final String? mapId;
  final String? levelId;
  final String? error;

  /// 与后端 `ParseMessage` 相同：解析失败视为远端关闭。
  static PositionMessage parse(
    String text, [
    AppStrings strings = const AppStringsZh(),
  ]) {
    try {
      final root = jsonDecode(text);
      if (root is! Map || root['type'] is! num) return const PositionMessage(0);
      final type = (root['type'] as num).toInt();
      final data = root['data'];
      switch (type) {
        case WsMessageType.authAck:
        case WsMessageType.heartbeatAck:
          return PositionMessage(type);
        case WsMessageType.position:
          if (data is! Map || data['pos'] is! Map) {
            return const PositionMessage(0);
          }
          final pos = data['pos'] as Map;
          return PositionMessage(
            type,
            position: PositionSnapshot(
              _num(pos['x']),
              _num(pos['y']),
              _num(pos['z']),
            ),
            mapId: data['mapId']?.toString(),
            levelId: data['levelId']?.toString(),
          );
        case WsMessageType.remoteClose:
          final code = data is Map && data.containsKey('code')
              ? jsonEncode(data['code'])
              : null;
          final message = data is Map ? data['message']?.toString() : null;
          return PositionMessage(
            type,
            error: strings.serverClosedConnection(code, message),
          );
        default:
          return PositionMessage(type);
      }
    } catch (_) {
      return PositionMessage(
        WsMessageType.remoteClose,
        error: strings.invalidWebSocketMessage,
      );
    }
  }

  static double _num(Object? value) {
    if (value is num) return value.toDouble();
    throw const FormatException('Coordinate is not a number');
  }
}

typedef PositionCallback = void Function(
  PositionSnapshot position,
  String? mapId,
  String? levelId,
);

/// 连接 `wss://ws.skland.com/ws/v1/game/endfield/map` 并推送坐标。
class PositionSocket {
  PositionSocket({this.connector});

  static const path = '/ws/v1/game/endfield/map';
  static const initialPositionTimeout = Duration(seconds: 30);
  static const heartbeatInterval = Duration(seconds: 10);
  static const _msgIdChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// 测试可替换的连接工厂。
  final Future<WebSocket> Function(String url, Map<String, String> headers)?
  connector;

  WebSocket? _socket;
  bool _cancelled = false;
  void Function(String?)? _finish;

  static Future<void> _closeSocket(WebSocket socket) async {
    try {
      await socket.close().timeout(const Duration(seconds: 1));
    } catch (_) {
      // A missing peer close handshake must not block application shutdown.
    }
  }

  /// 运行直到断开，返回断开原因；调用 [close] 主动断开时返回 null。
  Future<String?> run({
    required String websocketToken,
    required RoleBinding role,
    required SklandRegion region,
    required PositionCallback onPosition,
    void Function()? onSubscribed,
    void Function(String raw)? onPositionMessage,
    String? language,
    AppStrings? strings,
  }) async {
    final l10n = strings ?? const AppStringsZh();
    _cancelled = false;
    final headers = {'sk-language': ?SklandClient.skLanguage(region, language)};
    final url = SklandClient.wsUrl(region) + path;
    final WebSocket socket;
    try {
      socket = await (connector ?? _connect)(url, headers);
    } catch (_) {
      return _cancelled ? null : l10n.cannotConnectPositionService;
    }
    if (_cancelled) {
      await _closeSocket(socket);
      return null;
    }
    _socket = socket..pingInterval = const Duration(seconds: 15);

    final done = Completer<String?>();
    Timer? positionTimer;
    Timer? heartbeat;
    var subscribed = false;

    void finish(String? reason) {
      if (done.isCompleted) return;
      positionTimer?.cancel();
      heartbeat?.cancel();
      done.complete(_cancelled ? null : reason);
      unawaited(_closeSocket(socket));
    }

    _finish = finish;

    positionTimer = Timer(
      initialPositionTimeout,
      () => finish(l10n.noPositionFor30s),
    );
    socket.add(_message(WsMessageType.auth, {'token': websocketToken}));
    final subscription = socket.listen(
      (event) {
        if (event is! String) {
          finish(l10n.invalidWebSocketMessage);
          return;
        }
        final message = PositionMessage.parse(event, l10n);
        if (message.type == WsMessageType.authAck && !subscribed) {
          subscribed = true;
          socket.add(
            _message(WsMessageType.subscribe, {
              'roleId': role.roleId,
              'serverId': role.serverId,
            }),
          );
          onSubscribed?.call();
        } else if (message.type == WsMessageType.position &&
            message.position != null) {
          // A stationary role may send no new coordinates while the socket
          // stays healthy. Apply this deadline only to the first fix.
          positionTimer?.cancel();
          positionTimer = null;
          onPosition(message.position!, message.mapId, message.levelId);
          onPositionMessage?.call(event);
          heartbeat ??= Timer.periodic(heartbeatInterval, (_) {
            try {
              socket.add(_message(WsMessageType.heartbeat, const {}));
            } catch (_) {
              heartbeat?.cancel();
            }
          });
        } else if (message.type == WsMessageType.remoteClose) {
          finish(message.error ?? l10n.webSocketClosed);
        }
      },
      onError: (_) => finish(l10n.webSocketDisconnected),
      onDone: () => finish(l10n.webSocketClosed),
      cancelOnError: true,
    );

    final reason = await done.future;
    await subscription.cancel();
    _finish = null;
    _socket = null;
    return reason;
  }

  Future<void> close() async {
    _cancelled = true;
    _finish?.call(null);
    final socket = _socket;
    if (socket != null) await _closeSocket(socket);
  }

  static Future<WebSocket> _connect(String url, Map<String, String> headers) =>
      WebSocket.connect(
        url,
        headers: headers,
      ).timeout(const Duration(seconds: 20));

  static String _message(int type, Map<String, Object?> data) =>
      jsonEncode({'type': type, 'data': data, 'msgId': createMsgId()});

  static String createMsgId() {
    final random = Random.secure();
    return String.fromCharCodes(
      List.generate(
        8,
        (_) => _msgIdChars.codeUnitAt(random.nextInt(256) % _msgIdChars.length),
      ),
    );
  }
}
