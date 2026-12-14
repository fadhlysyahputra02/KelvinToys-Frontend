import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import 'api_failure.dart';
import 'platform/platform_auth_delegate.dart';

final platformAuthDelegateProvider = Provider<PlatformAuthDelegate>((ref) {
  return createPlatformAuthDelegate();
});

final authFailureEventsProvider = Provider<StreamController<ApiFailure>>((ref) {
  final controller = StreamController<ApiFailure>.broadcast();
  ref.onDispose(controller.close);
  return controller;
});

/// Shared HTTP client wrapper around [Dio] with timeouts, platform-aware
/// session/token handling, and structured error mapping.
///
/// Never logs Authorization headers, passwords, cookies, or sensitive payloads.
class ApiClient {
  ApiClient({
    required AppConfig config,
    PlatformAuthDelegate? platformDelegate,
    Dio? dio,
    void Function(ApiFailure failure)? onAuthFailure,
  }) : _config = config,
       _platformDelegate = platformDelegate ?? createPlatformAuthDelegate(),
       _onAuthFailure = onAuthFailure,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: defaultConnectTimeout,
               receiveTimeout: defaultReceiveTimeout,
               headers: const <String, Object?>{'Accept': 'application/json'},
             ),
           ) {
    if (dio == null) {
      _platformDelegate.configureDio(_dio);
    }
  }

  static const Duration defaultConnectTimeout = Duration(seconds: 10);
  static const Duration defaultReceiveTimeout = Duration(seconds: 10);

  final AppConfig _config;
  final PlatformAuthDelegate _platformDelegate;
  final void Function(ApiFailure failure)? _onAuthFailure;
  final Dio _dio;

  PlatformAuthDelegate get platformDelegate => _platformDelegate;

  /// Fetches `/sanctum/csrf-cookie` from the root origin of `API_BASE_URL`
  /// to initialize the Web session and `XSRF-TOKEN` cookie.
  Future<void> bootstrapCsrf() async {
    _ensureValidConfig();
    final csrfUri = _config.resolveRootEndpoint('/sanctum/csrf-cookie');

    try {
      await _dio.getUri<dynamic>(
        csrfUri,
        options: Options(
          headers: const <String, Object?>{'Accept': 'application/json'},
        ),
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Performs a GET request to [endpoint] relative to `API_BASE_URL`.
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'GET',
      endpoint: endpoint,
      queryParameters: queryParameters,
      notifyAuthFailure: notifyAuthFailure,
    );
  }

  /// Performs a POST request to [endpoint] relative to `API_BASE_URL`.
  Future<dynamic> post(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'POST',
      endpoint: endpoint,
      data: data,
      notifyAuthFailure: notifyAuthFailure,
    );
  }

  /// Performs a PUT request to [endpoint] relative to `API_BASE_URL`.
  Future<dynamic> put(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'PUT',
      endpoint: endpoint,
      data: data,
      notifyAuthFailure: notifyAuthFailure,
    );
  }

  /// Performs a POST request to a root-relative [endpoint] (e.g. `/broadcasting/auth`).
  Future<dynamic> postRoot(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'POST',
      endpoint: endpoint,
      data: data,
      notifyAuthFailure: notifyAuthFailure,
      resolveAgainstOrigin: true,
    );
  }

  /// Performs a PATCH request to [endpoint] relative to `API_BASE_URL`.
  Future<dynamic> patch(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'PATCH',
      endpoint: endpoint,
      data: data,
      notifyAuthFailure: notifyAuthFailure,
    );
  }

  /// Performs a DELETE request to [endpoint] relative to `API_BASE_URL`.
  Future<dynamic> delete(
    String endpoint, {
    Object? data,
    bool notifyAuthFailure = true,
  }) {
    return _request(
      method: 'DELETE',
      endpoint: endpoint,
      data: data,
      notifyAuthFailure: notifyAuthFailure,
    );
  }

  Future<dynamic> _request({
    required String method,
    required String endpoint,
    Map<String, dynamic>? queryParameters,
    Object? data,
    required bool notifyAuthFailure,
    bool resolveAgainstOrigin = false,
  }) async {
    _ensureValidConfig();

    var targetUri = resolveAgainstOrigin
        ? _config.resolveRootEndpoint(endpoint)
        : _config.resolveEndpoint(endpoint);
    if (queryParameters != null && queryParameters.isNotEmpty) {
      final mergedQuery = <String, dynamic>{
        ...targetUri.queryParameters,
        ...queryParameters,
      };
      targetUri = targetUri.replace(
        queryParameters: mergedQuery.map(
          (key, value) => MapEntry(key, value.toString()),
        ),
      );
    }

    final isMutating =
        method != 'GET' && method != 'HEAD' && method != 'OPTIONS';
    final headers = <String, Object?>{
      'Accept': 'application/json',
      if (isMutating) 'Content-Type': 'application/json',
    };

    if (_platformDelegate.usesCookieSession) {
      if (isMutating) {
        var xsrfToken = _platformDelegate.readXsrfToken();
        if (xsrfToken == null || xsrfToken.isEmpty) {
          await bootstrapCsrf();
          xsrfToken = _platformDelegate.readXsrfToken();
        }
        if (xsrfToken != null && xsrfToken.isNotEmpty) {
          headers['X-XSRF-TOKEN'] = xsrfToken;
        }
      }
    } else if (_config.isTrustedOrigin(targetUri)) {
      final token = await _platformDelegate.readToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    try {
      final response = await _dio.requestUri<dynamic>(
        targetUri,
        data: data,
        options: Options(method: method, headers: headers),
      );
      return response.data;
    } on DioException catch (error) {
      final mapped = _mapDioException(error);

      if (mapped is CsrfMismatchFailure &&
          _platformDelegate.usesCookieSession) {
        // Controlled recovery: refresh CSRF cookie once without blindly
        // resending sensitive mutations or looping.
        try {
          await bootstrapCsrf();
        } catch (_) {
          // Ignore secondary failure and surface the CSRF mismatch cleanly.
        }
      }

      if (notifyAuthFailure &&
          (mapped is SessionReplacedFailure ||
              mapped is UnauthenticatedFailure ||
              mapped is AccountDisabledFailure)) {
        _onAuthFailure?.call(mapped);
      }

      throw mapped;
    }
  }

  void _ensureValidConfig() {
    if (!_config.isValid) {
      throw ConfigurationFailure(
        message:
            _config.validationError ??
            'API_BASE_URL belum dikonfigurasi dengan benar.',
      );
    }
  }

  ApiFailure _mapDioException(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const NetworkConnectionFailure(
          isTimeout: true,
          message:
              'Waktu tunggu koneksi ke server habis. Pastikan server aktif dan '
              'dapat dijangkau.',
        );
      case DioExceptionType.connectionError:
        return const NetworkConnectionFailure(
          isTimeout: false,
          message:
              'Tidak dapat menghubungi server. Periksa alamat API dan koneksi '
              'jaringan Anda.',
        );
      case DioExceptionType.badResponse:
        return _mapBadResponse(error.response);
      case DioExceptionType.badCertificate:
        return const NetworkConnectionFailure(
          isTimeout: false,
          message: 'Sertifikat keamanan server tidak dapat diverifikasi.',
        );
      case DioExceptionType.cancel:
        return const NetworkConnectionFailure(
          isTimeout: false,
          message: 'Permintaan ke server dibatalkan.',
        );
      case DioExceptionType.unknown:
        return const NetworkConnectionFailure(
          isTimeout: false,
          message:
              'Terjadi gangguan jaringan saat menghubungi server. Periksa '
              'kembali koneksi Anda.',
        );
    }
  }

  ApiFailure _mapBadResponse(Response<dynamic>? response) {
    final statusCode = response?.statusCode;
    final body = response?.data;

    String? errorCode;
    String? serverMessage;
    Map<String, dynamic>? details;

    if (body is Map<String, dynamic>) {
      final errorObj = body['error'];
      if (errorObj is Map<String, dynamic>) {
        final rawCode = errorObj['code'];
        final rawMessage = errorObj['message'];
        final rawDetails = errorObj['details'];
        if (rawCode is String && rawCode.trim().isNotEmpty) {
          errorCode = rawCode.trim();
        }
        if (rawMessage is String && rawMessage.trim().isNotEmpty) {
          serverMessage = rawMessage.trim();
        }
        if (rawDetails is Map<String, dynamic>) {
          details = rawDetails;
        }
      }
    }

    if (statusCode != null && statusCode >= 500) {
      return ServerErrorFailure(
        statusCode: statusCode,
        message:
            'Terjadi gangguan pada server (HTTP $statusCode). Silakan coba '
            'beberapa saat lagi.',
      );
    }

    switch (errorCode) {
      case 'INVALID_CREDENTIALS':
        return InvalidCredentialsFailure(
          message:
              serverMessage ??
              'Username atau password salah, atau akun nonaktif.',
        );
      case 'SESSION_REPLACED':
        return const SessionReplacedFailure(
          message: 'Akun Anda digunakan untuk login pada perangkat lain.',
        );
      case 'ACCOUNT_DISABLED':
        return AccountDisabledFailure(
          message:
              serverMessage ??
              'Akun Anda telah dinonaktifkan oleh administrator.',
        );
      case 'UNAUTHENTICATED':
        return UnauthenticatedFailure(
          message:
              serverMessage ??
              'Sesi Anda telah berakhir. Silakan login kembali.',
        );
      case 'FORBIDDEN':
        return ForbiddenFailure(
          message:
              serverMessage ??
              'Anda tidak memiliki izin untuk mengakses fitur ini.',
        );
      case 'NOT_FOUND':
        return NotFoundFailure(
          message: serverMessage ?? 'Data yang diminta tidak ditemukan.',
        );
      case 'CSRF_TOKEN_MISMATCH':
        return const CsrfMismatchFailure(
          message:
              'Token keamanan sesi telah kedaluwarsa dan telah diperbarui. '
              'Silakan ulangi tindakan Anda.',
        );
      case 'VALIDATION_ERROR':
        return ValidationFailure(
          message: serverMessage ?? 'Periksa kembali data yang Anda masukkan.',
          fieldErrors: _parseValidationDetails(details),
        );
      case 'SIMILAR_NAME_CONFIRMATION_REQUIRED':
        return SimilarNameConfirmationFailure(
          message:
              serverMessage ??
              'Ditemukan barang dengan nama yang sama atau mirip. Konfirmasi '
                  'untuk melanjutkan penyimpanan.',
          candidates: _parseSimilarCandidates(details),
        );
      case 'VERSION_CONFLICT':
        final rawVersion = details?['current_version'];
        final rawEntity =
            details?['current_product'] ?? details?['current_customer'];
        return VersionConflictFailure(
          message:
              serverMessage ??
              'Data telah diubah oleh pengguna lain. Muat ulang data '
                  'terbaru sebelum menyimpan.',
          currentVersion: rawVersion is int ? rawVersion : null,
          currentProductJson: rawEntity is Map<String, dynamic>
              ? rawEntity
              : null,
        );
      case 'ZERO_COST_CONFIRMATION_REQUIRED':
        final rawIds = details?['product_ids'];
        final productIds = rawIds is List
            ? rawIds.whereType<int>().toList()
            : const <int>[];
        return ZeroCostConfirmationFailure(
          message:
              serverMessage ??
              'Harga modal nol memerlukan konfirmasi eksplisit.',
          productIds: productIds,
        );
      case 'BELOW_COST_CONFIRMATION_REQUIRED':
        return BelowCostConfirmationFailure(
          message:
              serverMessage ??
              'Harga jual berada di bawah modal acuan terbaru. Konfirmasi '
                  'untuk melanjutkan.',
          warnings: _parseBelowCostWarnings(details),
        );
      case 'INITIAL_STOCK_NOT_ALLOWED':
        return InitialStockNotAllowedFailure(
          message:
              serverMessage ??
              'Stok awal hanya dapat diinput satu kali untuk produk yang '
                  'belum memiliki histori persediaan.',
        );
      case 'PIECES_PER_BOX_CONFLICT':
        return PiecesPerBoxConflictFailure(
          message:
              serverMessage ??
              'Konfigurasi isi dus produk telah berubah sejak preview. '
                  'Periksa ulang sebelum menyimpan.',
          productId: details?['product_id'] is int
              ? details!['product_id'] as int
              : null,
          itemCode: details?['item_code'] is String
              ? details!['item_code'] as String
              : null,
          expectedPiecesPerBox: details?['expected_pieces_per_box'] is int
              ? details!['expected_pieces_per_box'] as int
              : null,
          currentPiecesPerBox: details?['current_pieces_per_box'] is int
              ? details!['current_pieces_per_box'] as int
              : null,
        );
      case 'IDEMPOTENCY_CONFLICT':
        return IdempotencyConflictFailure(
          message:
              serverMessage ??
              'Idempotency key sudah digunakan dengan payload yang berbeda.',
        );
      case 'PRODUCT_DELETE_BLOCKED':
        return ProductDeleteBlockedFailure(
          message:
              serverMessage ??
              'Barang sudah memiliki stok atau riwayat penggunaan. Gunakan '
                  'Nonaktifkan agar riwayat tetap tersimpan.',
        );
      case 'INSUFFICIENT_STOCK':
        return InsufficientStockFailure(
          message:
              serverMessage ?? 'Saldo stok tidak mencukupi untuk operasi ini.',
          stockBucket: details?['stock_bucket'] is String
              ? details!['stock_bucket'] as String
              : null,
          available: details?['available'] is int
              ? details!['available'] as int
              : null,
          requested: details?['requested'] is int
              ? details!['requested'] as int
              : null,
        );
      case 'STOCK_SNAPSHOT_CONFLICT':
        return StockSnapshotConflictFailure(
          message:
              serverMessage ??
              'Saldo atau versi barang telah berubah. Muat ulang saldo terbaru '
                  'dan tinjau ulang hitungan fisik Anda.',
          currentVersion: details?['current_version'] is int
              ? details!['current_version'] as int
              : null,
          currentBucketBalance: details?['current_bucket_balance'] is int
              ? details!['current_bucket_balance'] as int
              : null,
          currentSellableStock: details?['current_sellable_stock'] is int
              ? details!['current_sellable_stock'] as int
              : null,
          currentUnsellableStock: details?['current_unsellable_stock'] is int
              ? details!['current_unsellable_stock'] as int
              : null,
        );
      case 'PRODUCT_INACTIVE':
        return ProductInactiveFailure(
          message:
              serverMessage ??
              'Barang nonaktif tidak dapat diproses untuk operasi stok ini.',
        );
      case 'PRODUCT_NOT_FOUND':
        return ProductNotFoundFailure(
          message:
              serverMessage ?? 'Barang tidak ditemukan atau sudah dihapus.',
        );
      case 'CUSTOMER_REQUIRED':
        return CustomerRequiredFailure(
          message:
              serverMessage ??
              'Pilih customer langganan atau masukkan nama customer sebelum mengonfirmasi pesanan.',
        );
      case 'DUPLICATE_ORDER_PRODUCT':
        return DuplicateOrderProductFailure(
          message:
              serverMessage ??
              'Barang yang sama tidak boleh muncul lebih dari satu kali dalam satu pesanan.',
        );
      case 'ORDER_SNAPSHOT_CONFLICT':
        final rawChanges = details?['changes'];
        final changes = rawChanges is List
            ? rawChanges.whereType<Map<String, dynamic>>().toList()
            : const <Map<String, dynamic>>[];
        return OrderSnapshotConflictFailure(
          message:
              serverMessage ??
              'Harga jual atau isi dus barang telah berubah. Periksa perubahan sebelum melanjutkan.',
          changes: changes,
        );
      case 'INSUFFICIENT_AVAILABLE_STOCK':
        final rawItems = details?['items'];
        final itemDetails = rawItems is List
            ? rawItems.whereType<Map<String, dynamic>>().toList()
            : const <Map<String, dynamic>>[];
        final rawAcceptedOrder = details?['accepted_order'];
        final rawAcceptedHold = details?['accepted_hold'];
        final rawServerTime = details?['server_time'];
        return InsufficientAvailableStockFailure(
          message:
              serverMessage ??
              'Stok tersedia (setelah dikurangi booking/hold) tidak mencukupi.',
          sellableStock: details?['sellable_stock'] is int
              ? details!['sellable_stock'] as int
              : null,
          reservedStock: details?['reserved_stock'] is int
              ? details!['reserved_stock'] as int
              : null,
          availableStock: details?['available_stock'] is int
              ? details!['available_stock'] as int
              : null,
          requestedPieces: details?['requested_pieces'] is int
              ? details!['requested_pieces'] as int
              : null,
          maxAvailablePieces: details?['max_available_pieces'] is int
              ? details!['max_available_pieces'] as int
              : null,
          acceptedOrderJson: rawAcceptedOrder is Map<String, dynamic>
              ? rawAcceptedOrder
              : null,
          acceptedHoldJson: rawAcceptedHold is Map<String, dynamic>
              ? rawAcceptedHold
              : null,
          serverTime: rawServerTime is String
              ? DateTime.tryParse(rawServerTime.trim())
              : null,
          itemDetails: itemDetails,
        );
      case 'HOLD_EXPIRED':
        final rawExpiredIds = details?['expired_product_ids'];
        final expiredIds = rawExpiredIds is List
            ? rawExpiredIds.whereType<int>().toList()
            : const <int>[];
        final rawServerTime = details?['server_time'];
        return HoldExpiredFailure(
          message:
              serverMessage ??
              'Hold stok sementara telah kedaluwarsa. Ambil ulang hold sebelum melanjutkan.',
          expiredProductIds: expiredIds,
          serverTime: rawServerTime is String
              ? DateTime.tryParse(rawServerTime.trim())
              : null,
        );
      case 'HOLD_REVISION_CONFLICT':
        return HoldRevisionConflictFailure(
          message:
              serverMessage ??
              'Revisi hold telah berubah. Abaikan pelepasan hold lama.',
        );
      case 'FINALIZE_PREVIEW_STALE':
        final rawPreview = details?['latest_preview'];
        return FinalizePreviewStaleFailure(
          message:
              serverMessage ??
              'Modal atau versi pesanan telah berubah sejak preview. Tinjau ulang preview terbaru.',
          latestPreviewJson: rawPreview is Map<String, dynamic>
              ? rawPreview
              : null,
        );
      case 'INVALID_DISCOUNT':
        return InvalidDiscountFailure(
          message:
              serverMessage ??
              'Diskon baris harus antara Rp 0 dan subtotal kotor baris.',
        );
      case 'ZERO_PAYABLE_NOT_ALLOWED':
        return ZeroPayableFailure(
          message:
              serverMessage ?? 'Total tagihan harus lebih besar dari Rp 0.',
        );
      case 'COST_NOT_SET':
        return CostNotSetFailure(
          message:
              serverMessage ??
              'Terdapat barang yang modalnya belum ditetapkan. Tetapkan modal terlebih dahulu.',
        );
      case 'INVALID_PAYMENT':
        return InvalidPaymentFailure(
          message: serverMessage ?? 'Nominal pembayaran tidak sesuai aturan.',
        );
      case 'INSUFFICIENT_PAYMENT':
        return InsufficientPaymentFailure(
          message: serverMessage ?? 'Uang tunai diterima kurang dari tagihan.',
        );
      case 'INVALID_ORDER_STATUS':
        return InvalidOrderStatusFailure(
          message:
              serverMessage ??
              'Status pesanan sudah berubah dan tidak dapat diproses dengan tindakan ini.',
        );
      case 'ADJUSTMENT_BELOW_RESERVED_STOCK':
        return AdjustmentBelowReservedStockFailure(
          message:
              serverMessage ??
              'Selesaikan atau revisi booking terkait terlebih dahulu.',
        );
      case 'IDEMPOTENCY_RESOURCE_DELETED':
        return IdempotencyResourceDeletedFailure(
          message:
              serverMessage ??
              'Barang dari hasil operasi sebelumnya telah dihapus. Gunakan '
                  'idempotency_key baru untuk membuat barang baru.',
        );
      case 'RATE_LIMITED':
        return RateLimitedFailure(
          message:
              serverMessage ??
              'Terlalu banyak percobaan dalam waktu singkat. Coba lagi nanti.',
        );
    }

    if (statusCode == 401) {
      return UnauthenticatedFailure(
        message: serverMessage ?? 'Sesi Anda tidak valid atau telah berakhir.',
      );
    }
    if (statusCode == 403) {
      return ForbiddenFailure(
        message:
            serverMessage ??
            'Anda tidak memiliki izin untuk mengakses fitur ini.',
      );
    }
    if (statusCode == 404) {
      return NotFoundFailure(
        message: serverMessage ?? 'Data yang diminta tidak ditemukan.',
      );
    }
    if (statusCode == 419) {
      return const CsrfMismatchFailure(
        message:
            'Token keamanan sesi telah kedaluwarsa dan telah diperbarui. '
            'Silakan ulangi tindakan Anda.',
      );
    }
    if (statusCode == 422) {
      return ValidationFailure(
        message: serverMessage ?? 'Periksa kembali data yang Anda masukkan.',
        fieldErrors: _parseValidationDetails(details),
      );
    }
    if (statusCode == 429) {
      return RateLimitedFailure(
        message:
            serverMessage ??
            'Terlalu banyak percobaan dalam waktu singkat. Coba lagi nanti.',
      );
    }

    final statusText = statusCode != null ? ' (HTTP $statusCode)' : '';
    return HttpResponseFailure(
      statusCode: statusCode,
      message:
          'Server mengembalikan respons gagal$statusText. Periksa layanan '
          'backend atau endpoint yang dituju.',
    );
  }

  Map<String, List<String>> _parseValidationDetails(
    Map<String, dynamic>? details,
  ) {
    if (details == null) return const <String, List<String>>{};
    final parsed = <String, List<String>>{};
    for (final entry in details.entries) {
      final value = entry.value;
      if (value is List) {
        final messages = value
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (messages.isNotEmpty) {
          parsed[entry.key] = messages;
        }
      } else if (value is String && value.trim().isNotEmpty) {
        parsed[entry.key] = <String>[value.trim()];
      }
    }
    return parsed;
  }

  List<SimilarProductCandidate> _parseSimilarCandidates(
    Map<String, dynamic>? details,
  ) {
    final rawCandidates = details?['candidates'];
    if (rawCandidates is! List) return const <SimilarProductCandidate>[];

    final candidates = <SimilarProductCandidate>[];
    for (final item in rawCandidates) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id'];
      final itemCode = item['item_code'];
      final name = item['name'];
      final isActive = item['is_active'];
      if (id is int && name is String && isActive is bool) {
        candidates.add(
          SimilarProductCandidate(
            id: id,
            itemCode: itemCode is String ? itemCode.trim() : null,
            name: name.trim(),
            isActive: isActive,
          ),
        );
      }
    }
    return candidates;
  }

  List<BelowCostWarning> _parseBelowCostWarnings(
    Map<String, dynamic>? details,
  ) {
    final rawWarnings = details?['warnings'];
    if (rawWarnings is! List) return const <BelowCostWarning>[];

    final warnings = <BelowCostWarning>[];
    for (final item in rawWarnings) {
      if (item is! Map<String, dynamic>) continue;
      final productId = item['product_id'];
      final itemCode = item['item_code'];
      final name = item['name'];
      final latestCostPiece = item['latest_cost_piece'];
      final piecesPerBox = item['pieces_per_box'];
      final expectedBoxCost = item['expected_box_cost'];
      final sellingPricePiece = item['selling_price_piece'];
      final sellingPriceBox = item['selling_price_box'];
      final pieceBelowCost = item['piece_below_cost'];
      final boxBelowCost = item['box_below_cost'];

      if (productId is int &&
          itemCode is String &&
          name is String &&
          latestCostPiece is String &&
          piecesPerBox is int &&
          expectedBoxCost is String &&
          sellingPricePiece is String &&
          sellingPriceBox is String &&
          pieceBelowCost is bool &&
          boxBelowCost is bool) {
        warnings.add(
          BelowCostWarning(
            productId: productId,
            itemCode: itemCode.trim(),
            name: name.trim(),
            latestCostPiece: latestCostPiece.trim(),
            piecesPerBox: piecesPerBox,
            expectedBoxCost: expectedBoxCost.trim(),
            sellingPricePiece: sellingPricePiece.trim(),
            sellingPriceBox: sellingPriceBox.trim(),
            pieceBelowCost: pieceBelowCost,
            boxBelowCost: boxBelowCost,
          ),
        );
      }
    }
    return warnings;
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(appConfigProvider);
  final platformDelegate = ref.watch(platformAuthDelegateProvider);
  final authEvents = ref.watch(authFailureEventsProvider);
  return ApiClient(
    config: config,
    platformDelegate: platformDelegate,
    onAuthFailure: (failure) {
      if (!authEvents.isClosed) {
        authEvents.add(failure);
      }
    },
  );
});
