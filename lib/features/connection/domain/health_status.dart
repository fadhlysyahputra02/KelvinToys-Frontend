import '../../../core/network/api_failure.dart';

/// Parsed result of `GET /health` from the Kelvin Toys backend API.
class HealthStatus {
  const HealthStatus({required this.service, required this.status});

  final String service;
  final String status;

  /// Parses and validates the expected JSON envelope:
  /// `{ "success": true, "data": { "service": "...", "status": "..." } }`.
  factory HealthStatus.fromJson(dynamic json) {
    if (json is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message: 'Respons server bukan objek JSON yang valid.',
      );
    }

    final success = json['success'];
    if (success != true) {
      throw const InvalidResponseFormatFailure(
        message:
            'Respons server tidak menandakan status berhasil (success: true).',
      );
    }

    final data = json['data'];
    if (data is! Map<String, dynamic>) {
      throw const InvalidResponseFormatFailure(
        message:
            'Field "data" pada respons server tidak ditemukan atau tidak valid.',
      );
    }

    final service = data['service'];
    final status = data['status'];

    if (service is! String || service.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data.service" pada respons server tidak valid.',
      );
    }

    if (status is! String || status.trim().isEmpty) {
      throw const InvalidResponseFormatFailure(
        message: 'Field "data.status" pada respons server tidak valid.',
      );
    }

    return HealthStatus(service: service.trim(), status: status.trim());
  }
}
