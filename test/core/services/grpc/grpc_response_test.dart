import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

void main() {
  group('GrpcResponse', () {
    test('isSuccess 在 code==200 时返回 true', () {
      const response = GrpcResponse(code: 200, message: '成功');
      expect(response.isSuccess, isTrue);
    });

    test('isSuccess 在 code!=200 时返回 false', () {
      const response = GrpcResponse(code: 1001, message: '未授权');
      expect(response.isSuccess, isFalse);
    });

    test('resultBytes 可为 null', () {
      const response = GrpcResponse(code: 200);
      expect(response.resultBytes, isNull);
    });

    test('resultBytes 携带数据', () {
      const data = [1, 2, 3, 4];
      const response = GrpcResponse(code: 200, resultBytes: data);
      expect(response.resultBytes, equals(data));
    });

    test('message 可为 null', () {
      const response = GrpcResponse(code: 200);
      expect(response.message, isNull);
    });
  });
}
