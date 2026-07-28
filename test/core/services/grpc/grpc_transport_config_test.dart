import 'package:flutter_test/flutter_test.dart';
import 'package:grpc/grpc.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_transport_config.dart';

void main() {
  group('GrpcTransportConfig', () {
    test('协议版本与握手超时应符合约定', () {
      expect(GrpcTransportConfig.protocolVersion, 1);
      expect(GrpcTransportConfig.handshakeTimeout, const Duration(seconds: 5));
    });

    test('keep-alive 参数应固定且相互独立', () {
      expect(GrpcTransportConfig.keepAlivePingInterval, const Duration(seconds: 30));
      expect(GrpcTransportConfig.keepAliveTimeout, const Duration(seconds: 10));
      expect(GrpcTransportConfig.permitKeepAliveWithoutCalls, isTrue);
    });

    test('channelOptions 应携带约定的 keep-alive 配置', () {
      final options = GrpcTransportConfig.channelOptions;
      expect(options, isA<ChannelOptions>());
      expect(options.keepAlive.pingInterval, const Duration(seconds: 30));
      expect(options.keepAlive.timeout, const Duration(seconds: 10));
      expect(options.keepAlive.permitWithoutCalls, isTrue);
    });
  });
}
