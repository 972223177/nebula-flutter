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

    test('SendBytesCommand 携带 data', () {
      final data = [1, 2, 3];
      const requestId = 'req-1';
      final cmd = SendBytesCommand(requestId: requestId, data: data);
      expect(cmd.data, equals(data));
      expect(cmd.requestId, equals(requestId));
    });

    test('DisconnectCommand 构造正确', () {
      const cmd = DisconnectCommand();
      expect(cmd.requestId, isNull);
    });

    test('所有命令类型可通过 sealed switch 匹配', () {
      final List<IsolateCommand> commands = [
        const ConnectCommand(host: 'h'),
        SendBytesCommand(data: [1]),
        const DisconnectCommand(),
      ];

      for (final cmd in commands) {
        final label = switch (cmd) {
          ConnectCommand() => 'connect',
          SendBytesCommand() => 'send_bytes',
          DisconnectCommand() => 'disconnect',
        };
        expect(label, isNotEmpty);
      }
    });
  });

  group('IsolateEvent 密封类', () {
    test('ResponseBytesEvent 构造正确', () {
      final event = ResponseBytesEvent(requestId: 'req-1', data: [1, 2, 3]);
      expect(event.requestId, equals('req-1'));
      expect(event.data, equals([1, 2, 3]));
    });

    test('PushBytesEvent 构造正确', () {
      const event = PushBytesEvent(eventType: 1, data: [4, 5, 6]);
      expect(event.eventType, equals(1));
      expect(event.data, equals([4, 5, 6]));
    });

    test('PongEvent 构造正确', () {
      const event = PongEvent();
      expect(event, isA<PongEvent>());
    });

    test('ConnectionStateEvent 构造正确', () {
      const event = ConnectionStateEvent(type: 'connected');
      expect(event.type, equals('connected'));
      expect(event.message, isNull);
    });

    test('ConnectionStateEvent 支持 message', () {
      const event = ConnectionStateEvent(type: 'error', message: '连接失败');
      expect(event.message, equals('连接失败'));
    });

    test('ErrorEvent 构造正确', () {
      const event = ErrorEvent('出错了', requestId: 'req-1');
      expect(event.message, equals('出错了'));
      expect(event.requestId, equals('req-1'));
    });

    test('所有事件类型可通过 sealed switch 匹配', () {
      final List<IsolateEvent> events = [
        const ResponseBytesEvent(requestId: 'r', data: []),
        const PushBytesEvent(eventType: 1, data: []),
        const PongEvent(),
        const ConnectionStateEvent(type: 'connected'),
        const ErrorEvent('err'),
        ReconnectSuccessEvent(
          userId: 'u1',
          reconnectedAt: DateTime(2026, 6, 19),
        ),
      ];

      for (final event in events) {
        final label = switch (event) {
          ResponseBytesEvent() => 'response',
          PushBytesEvent() => 'push',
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
