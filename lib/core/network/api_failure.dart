/// Base class for failures produced by configuration or API calls.
sealed class ApiFailure implements Exception {
  const ApiFailure({required this.title, required this.message});

  final String title;
  final String message;

  @override
  String toString() => '$title: $message';
}

/// Configuration is missing or invalid (e.g. empty `API_BASE_URL`).
final class ConfigurationFailure extends ApiFailure {
  const ConfigurationFailure({
    required super.message,
    super.title = 'Konfigurasi Tidak Valid',
  });
}

/// Request timed out or could not establish a connection to the server.
final class NetworkConnectionFailure extends ApiFailure {
  const NetworkConnectionFailure({
    required super.message,
    required this.isTimeout,
    super.title = 'Koneksi Gagal',
  });

  final bool isTimeout;
}

/// Server returned a 5xx response. Must NOT be treated as logout.
final class ServerErrorFailure extends ApiFailure {
  const ServerErrorFailure({
    required this.statusCode,
    required super.message,
    super.title = 'Gangguan Server',
  });

  final int statusCode;
}

/// Invalid username, password, or inactive account on login (`INVALID_CREDENTIALS`).
final class InvalidCredentialsFailure extends ApiFailure {
  const InvalidCredentialsFailure({
    required super.message,
    super.title = 'Login Gagal',
  });
}

/// Session or token is missing, expired, or revoked (`UNAUTHENTICATED`).
final class UnauthenticatedFailure extends ApiFailure {
  const UnauthenticatedFailure({
    required super.message,
    super.title = 'Sesi Berakhir',
  });
}

/// Active session was replaced by a newer login, password reset, or deactivation.
final class SessionReplacedFailure extends ApiFailure {
  const SessionReplacedFailure({
    super.message = 'Akun Anda digunakan untuk login pada perangkat lain.',
    super.title = 'Sesi Digantikan',
  });
}

/// Authenticated account was disabled (`ACCOUNT_DISABLED`).
final class AccountDisabledFailure extends ApiFailure {
  const AccountDisabledFailure({
    required super.message,
    super.title = 'Akun Dinonaktifkan',
  });
}

/// Authenticated user lacks permission for the requested resource (`FORBIDDEN`).
final class ForbiddenFailure extends ApiFailure {
  const ForbiddenFailure({
    required super.message,
    super.title = 'Akses Ditolak',
  });
}

/// Requested resource was not found (`NOT_FOUND`).
final class NotFoundFailure extends ApiFailure {
  const NotFoundFailure({
    required super.message,
    super.title = 'Data Tidak Ditemukan',
  });
}

/// Web CSRF token mismatch or expired (`419 CSRF_TOKEN_MISMATCH`).
final class CsrfMismatchFailure extends ApiFailure {
  const CsrfMismatchFailure({
    required super.message,
    super.title = 'Verifikasi Keamanan Diperbarui',
  });
}

/// Validation failure (`422 VALIDATION_ERROR`) with optional per-field messages.
final class ValidationFailure extends ApiFailure {
  const ValidationFailure({
    required super.message,
    this.fieldErrors = const <String, List<String>>{},
    super.title = 'Data Tidak Valid',
  });

  final Map<String, List<String>> fieldErrors;

  String? firstErrorFor(String field) {
    final errors = fieldErrors[field];
    if (errors == null || errors.isEmpty) return null;
    return errors.first;
  }
}

/// Candidate item returned when `SIMILAR_NAME_CONFIRMATION_REQUIRED` occurs.
class SimilarProductCandidate {
  const SimilarProductCandidate({
    required this.id,
    required this.itemCode,
    required this.name,
    required this.isActive,
  });

  final int id;
  final String itemCode;
  final String name;
  final bool isActive;
}

/// Backend found similar product names and requires explicit confirmation
/// (`422 SIMILAR_NAME_CONFIRMATION_REQUIRED`).
final class SimilarNameConfirmationFailure extends ApiFailure {
  const SimilarNameConfirmationFailure({
    required super.message,
    required this.candidates,
    super.title = 'Konfirmasi Nama Barang Mirip',
  });

  final List<SimilarProductCandidate> candidates;
}

/// Optimistic concurrency conflict (`409 VERSION_CONFLICT`).
final class VersionConflictFailure extends ApiFailure {
  const VersionConflictFailure({
    required super.message,
    this.currentVersion,
    this.currentProductJson,
    super.title = 'Konflik Versi Data',
  });

  final int? currentVersion;
  final Map<String, dynamic>? currentProductJson;
}

/// Too many requests (`429 RATE_LIMITED`).
final class RateLimitedFailure extends ApiFailure {
  const RateLimitedFailure({
    required super.message,
    super.title = 'Terlalu Banyak Percobaan',
  });
}

/// Server responded with an unmapped non-success HTTP status code.
final class HttpResponseFailure extends ApiFailure {
  const HttpResponseFailure({
    required this.statusCode,
    required super.message,
    super.title = 'Respons Server Gagal',
  });

  final int? statusCode;
}

/// Server responded, but the payload did not match the expected JSON contract.
final class InvalidResponseFormatFailure extends ApiFailure {
  const InvalidResponseFormatFailure({
    required super.message,
    super.title = 'Format Respons Tidak Sesuai',
  });
}
