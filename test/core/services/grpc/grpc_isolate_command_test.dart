import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_command.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

void main() {
  group('IsolateCommand 密封类', () {
    test('ConnectCommand 构造正确', () {
      const cmd = ConnectCommand(host: 'localhost', port: 9090);
      expect(cmd.host, equals('localhost'));
      expect(cmd.port, equals(9090));
      expect(cmd.metadata, isEmpty);
    });

    test('ConnectCommand 支持自定义 metadata', () {
      const cmd = ConnectCommand(
        host: 'example.com',
        port: 8080,
        metadata: {'authorization': 'token123'},
      );
      expect(cmd.host, equals('example.com'));
      expect(cmd.port, equals(8080));
      expect(cmd.metadata, containsPair('authorization', 'token123'));
    });

    test('SendRequestCommand 携带 method/params/metadata', () {
      const cmd = SendRequestCommand(
        requestId: 'req-1',
        method: 'user/login',
        paramsBytes: [1, 2, 3],
        metadata: {'authorization': 'tok'},
      );
      expect(cmd.requestId, equals('req-1'));
      expect(cmd.method, equals('user/login'));
      expect(cmd.paramsBytes, equals([1, 2, 3]));
      expect(cmd.metadata, containsPair('authorization', 'tok'));
    });

    test('SendRequestCommand metadata 可省略', () {
      const cmd = SendRequestCommand(
        requestId: 'req-2',
        method: 'chat/send',
        paramsBytes: [],
      );
      expect(cmd.metadata, isEmpty);
    });

    test('DisconnectCommand 构造正确', () {
      const cmd = DisconnectCommand();
      expect(cmd.requestId, isNull);
    });

    test('SendPingCommand 构造正确', () {
      const cmd = SendPingCommand(requestId: 'ping-1');
      expect(cmd.requestId, equals('ping-1'));
    });

    test('SendPingCommand requestId 可省略', () {
      const cmd = SendPingCommand();
      expect(cmd.requestId, isNull);
    });

    test('所有命令类型可通过 sealed switch 匹配', () {
      final List<IsolateCommand> commands = [
        const ConnectCommand(host: 'h'),
        const SendRequestCommand(
          requestId: 'r1',
          method: 'm',
          paramsBytes: [1],
        ),
        const SendPingCommand(requestId: 'ping-1'),
        const DisconnectCommand(),
      ];

      for (final cmd in commands) {
        final label = switch (cmd) {
          ConnectCommand() => 'connect',
          SendRequestCommand() => 'send_request',
          SendPingCommand() => 'send_ping',
          DisconnectCommand() => 'disconnect',
        };
        expect(label, isNotEmpty);
      }
    });
  });

  group('IsolateEvent 密封类', () {
    test('ResponseEvent 构造正确', () {
      const event = ResponseEvent(
        requestId: 'req-1',
        code: 200,
        message: 'ok',
        resultBytes: [1, 2, 3],
      );
      expect(event.requestId, equals('req-1'));
      expect(event.code, equals(200));
      expect(event.message, equals('ok'));
      expect(event.resultBytes, equals([1, 2, 3]));
    });

    test('DecodedPushEvent 构造正确', () {
      const event = DecodedPushEvent(eventType: 1, data: [4, 5, 6]);
      expect(event.eventType, equals(1));
      expect(event.data, equals([4, 5, 6]));
    });

    test('PongEvent 构造正确', () {
      const event = PongEvent();
      expect(event, isA<PongEvent>());
    });

    test('ConnectionStateEvent 构造正确', () {
      const event = ConnectionStateEvent(type: ConnectionStateType.connected);
      expect(event.type, equals(ConnectionStateType.connected));
      expect(event.message, isNull);
    });

    test('ConnectionStateEvent 支持 message', () {
      const event = ConnectionStateEvent(type: ConnectionStateType.error, message: '连接失败');
      expect(event.message, equals('连接失败'));
    });

    test('ErrorEvent 构造正确', () {
      const event = ErrorEvent('出错了', requestId: 'req-1');
      expect(event.message, equals('出错了'));
      expect(event.requestId, equals('req-1'));
    });

    test('所有事件类型可通过 sealed switch 匹配', () {
      final List<IsolateEvent> events = [
        const ResponseEvent(
          requestId: 'r',
          code: 200,
          message: '',
          resultBytes: [],
        ),
        const DecodedPushEvent(eventType: 1, data: []),
        const PongEvent(),
        const ConnectionStateEvent(type: ConnectionStateType.connected),
        const ErrorEvent('err'),
        ReconnectSuccessEvent(
          reconnectedAt: DateTime(2026, 6, 19),
        ),
      ];

      for (final event in events) {
        final label = switch (event) {
          ResponseEvent() => 'response',
          DecodedPushEvent() => 'push',
          PongEvent() => 'pong',
          ConnectionStateEvent() => 'connection_state',
          ErrorEvent() => 'error',
          ReconnectSuccessEvent() => 'reconnect_success',
        };
        expect(label, isNotEmpty);
      }
    });
  });
}
