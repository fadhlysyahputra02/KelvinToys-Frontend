import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/connection/domain/health_status.dart';

void main() {
  group('HealthStatus.fromJson', () {
    test('parses valid health response', () {
      final result = HealthStatus.fromJson(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{'service': 'kelvin-toys-api', 'status': 'ok'},
      });

      expect(result.service, 'kelvin-toys-api');
      expect(result.status, 'ok');
    });

    test('throws InvalidResponseFormatFailure when json is not a map', () {
      expect(
        () => HealthStatus.fromJson('ok'),
        throwsA(isA<InvalidResponseFormatFailure>()),
      );
      expect(
        () => HealthStatus.fromJson(null),
        throwsA(isA<InvalidResponseFormatFailure>()),
      );
    });

    test('throws InvalidResponseFormatFailure when success is not true', () {
      expect(
        () => HealthStatus.fromJson(<String, dynamic>{
          'success': false,
          'data': <String, dynamic>{
            'service': 'kelvin-toys-api',
            'status': 'ok',
          },
        }),
        throwsA(isA<InvalidResponseFormatFailure>()),
      );
    });

    test(
      'throws InvalidResponseFormatFailure when data is missing or invalid',
      () {
        expect(
          () => HealthStatus.fromJson(<String, dynamic>{
            'success': true,
            'data': 'invalid',
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );
      },
    );

    test(
      'throws InvalidResponseFormatFailure when service or status is empty',
      () {
        expect(
          () => HealthStatus.fromJson(<String, dynamic>{
            'success': true,
            'data': <String, dynamic>{'service': '', 'status': 'ok'},
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );

        expect(
          () => HealthStatus.fromJson(<String, dynamic>{
            'success': true,
            'data': <String, dynamic>{
              'service': 'kelvin-toys-api',
              'status': null,
            },
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );
      },
    );
  });
}
