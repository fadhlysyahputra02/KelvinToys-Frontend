import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import 'api_failure.dart';
import 'connection_status.dart';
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
    void Function(ApiNetworkOutcome outcome)? onNetworkOutcome,
  }) : _config = config,
       _platformDelegate = platformDelegate ?? createPlatformAuthDelegate(),
       _onAuthFailure = onAuthFailure,
       _onNetworkOutcome = onNetworkOutcome,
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
  final void Function(ApiNetworkOutcome outcome)? _onNetworkOutcome;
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
      developer.log(
        'API request failed: ${error.requestOptions.method} '
        '${error.requestOptions.uri.path} '
        'type=${error.type.name} status=${error.response?.statusCode}',
        name: 'ApiClient',
      );
      final mapped = _mapDioException(error);
      _notifyNetworkOutcome(mapped);
      throw mapped;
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

  /// Uploads one file as multipart/form-data (import Excel/CSV).
  ///
  /// [receiveTimeout] dapat diperpanjang untuk proses server yang lama
  /// seperti import ribuan baris; bawaan klien hanya 10 detik.
  Future<dynamic> postMultipart(
    String endpoint, {
    required String fileField,
    required String fileName,
    required Uint8List fileBytes,
    Map<String, String> fields = const <String, String>{},
    Duration? receiveTimeout,
    bool notifyAuthFailure = true,
  }) {
    final formData = FormData.fromMap(<String, dynamic>{
      ...fields,
      fileField: MultipartFile.fromBytes(fileBytes, filename: fileName),
    });
    return _request(
      method: 'POST',
      endpoint: endpoint,
      data: formData,
      notifyAuthFailure: notifyAuthFailure,
      receiveTimeout: receiveTimeout,
      isMultipart: true,
    );
  }

  /// Downloads raw bytes (mis. template Excel) dari [endpoint].
  Future<Uint8List> getBytes(
    String endpoint, {
    Duration? receiveTimeout,
    bool notifyAuthFailure = true,
  }) async {
    final data = await _request(
      method: 'GET',
      endpoint: endpoint,
      notifyAuthFailure: notifyAuthFailure,
      receiveTimeout: receiveTimeout,
      responseType: ResponseType.bytes,
      // Sertakan application/json agar respons error (401 sesi berakhir,
      // 403, 500) tetap JSON yang bisa dipetakan; Accept murni
      // octet-stream membuat backend memperlakukan request sebagai
      // non-JSON dan gagal redirect login (500) saat sesi berakhir.
      acceptHeader: 'application/octet-stream, application/json',
    );
    if (data is Uint8List && data.isNotEmpty) return data;
    if (data is List<int> && data.isNotEmpty) {
      return Uint8List.fromList(data);
    }
    throw const InvalidResponseFormatFailure(
      message: 'Format berkas unduhan tidak sesuai.',
    );
  }

  Future<dynamic> _request({
    required String method,
    required String endpoint,
    Map<String, dynamic>? queryParameters,
    Object? data,
    required bool notifyAuthFailure,
    bool resolveAgainstOrigin = false,
    Duration? receiveTimeout,
    ResponseType? responseType,
    String? acceptHeader,
    bool isMultipart = false,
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
      'Accept': acceptHeader ?? 'application/json',
      // Multipart: Dio mengisi Content-Type beserta boundary-nya sendiri.
      if (isMutating && !isMultipart) 'Content-Type': 'application/json',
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
        options: Options(
          method: method,
          headers: headers,
          receiveTimeout: receiveTimeout,
          sendTimeout: isMultipart ? const Duration(seconds: 60) : null,
          responseType: responseType,
        ),
      );
      _onNetworkOutcome?.call(
        const ApiNetworkOutcome(kind: ApiOutcomeKind.success),
      );
      return response.data;
    } on DioException catch (error) {
      developer.log(
        'API request failed: ${error.requestOptions.method} '
        '${error.requestOptions.uri.path} '
        'type=${error.type.name} status=${error.response?.statusCode}',
        name: 'ApiClient',
      );
      final mapped = _mapDioException(error);
      _notifyNetworkOutcome(mapped);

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

  void _notifyNetworkOutcome(ApiFailure failure) {
    final cb = _onNetworkOutcome;
    if (cb == null) return;
    if (failure is NetworkConnectionFailure) {
      cb(
        ApiNetworkOutcome(
          kind: failure.isTimeout
              ? ApiOutcomeKind.timeout
              : ApiOutcomeKind.networkUnreachable,
          message: failure.message,
        ),
      );
      return;
    }
    if (failure is ServerErrorFailure) {
      cb(
        ApiNetworkOutcome(
          kind: ApiOutcomeKind.serverError,
          message: failure.message,
        ),
      );
      return;
    }
    if (failure is! ConfigurationFailure) {
      // HTTP 401/403/404/409/419/422/429 reached the backend API cleanly.
      cb(const ApiNetworkOutcome(kind: ApiOutcomeKind.httpResponseError));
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
          message: 'Tidak dapat terhubung. Periksa koneksi internet Anda.',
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
          message: 'Tidak dapat terhubung. Periksa koneksi internet Anda.',
        );
    }
  }

  ApiFailure _mapBadResponse(Response<dynamic>? response) {
    final statusCode = response?.statusCode;
    final body = _asStringKeyedMap(response?.data);

    String? errorCode;
    String? serverMessage;
    Map<String, dynamic>? details;
    dynamic rawFieldErrors;

    if (body != null) {
      // Kontrak backend: {success: false, error: {code, message, details}}.
      // Bentuk datar {code, message} juga diterima sebagai cadangan agar
      // pesan berkode khusus tidak hilang jadi "gangguan server" hanya
      // karena envelope-nya berbeda.
      final errorObj = _asStringKeyedMap(body['error']) ?? body;
      final rawCode = errorObj['code'];
      final rawMessage = errorObj['message'];
      // Error per-field bisa datang sebagai `details` (kontrak utama),
      // `errors` (bentuk bawaan Laravel), di dalam `error` maupun di
      // level atas body; semuanya dibaca agar keterangan per-field
      // seperti username sudah terpakai tidak hilang.
      final rawDetails =
          errorObj['details'] ??
          errorObj['errors'] ??
          body['details'] ??
          body['errors'];
      if (rawCode is String && rawCode.trim().isNotEmpty) {
        errorCode = rawCode.trim();
      }
      if (rawMessage is String && rawMessage.trim().isNotEmpty) {
        serverMessage = rawMessage.trim();
      }
      details = _asStringKeyedMap(rawDetails);
      rawFieldErrors = rawDetails;
    }
    final fieldErrors = _parseFieldErrors(rawFieldErrors);

    // Kode login khusus bersifat definitif: pesannya harus tampil apa
    // adanya di semua jalur login (web cookie maupun Android bearer),
    // apa pun status HTTP-nya, dan tidak boleh tertelan pemetaan
    // gangguan server di bawah.
    if (errorCode == 'SALES_ALREADY_LOGGED_IN' ||
        errorCode == 'ACCOUNT_ALREADY_LOGGED_IN') {
      return SalesAlreadyLoggedInFailure(
        message:
            serverMessage ??
            'Akun ini sedang login di perangkat lain. Logout dulu '
                'dari perangkat tersebut, lalu coba lagi.',
      );
    }
    if (errorCode == 'INVALID_CREDENTIALS') {
      return InvalidCredentialsFailure(
        message:
            serverMessage ??
            'Username atau password salah, atau akun nonaktif.',
      );
    }
    // Username duplikat berkode khusus bersifat definitif dan pesannya
    // dibakukan, apa pun status/redaksi mentah backend.
    if (errorCode == 'USERNAME_TAKEN') {
      return _usernameTakenFailure(fieldErrors);
    }

    if (statusCode != null && statusCode >= 500) {
      return ServerErrorFailure(
        statusCode: statusCode,
        message:
            'Layanan sedang mengalami gangguan. Silakan coba kembali beberapa saat lagi.',
      );
    }

    // Username duplikat tanpa kode khusus: validasi 422
    // `VALIDATION_ERROR` dengan keterangan username sudah terpakai
    // (atau pesan utamanya sendiri berbunyi begitu) tetap harus
    // tampil jelas sebagai username terpakai, bukan keterangan
    // generik "data belum valid".
    if (_isUsernameTaken(serverMessage, fieldErrors)) {
      return _usernameTakenFailure(fieldErrors);
    }

    switch (errorCode) {
      // 'SALES_ALREADY_LOGGED_IN', 'INVALID_CREDENTIALS', dan
      // 'USERNAME_TAKEN' ditangani sebelum pemetaan 5xx di atas.
      case 'SESSION_REPLACED':
        return SessionReplacedFailure(
          message:
              serverMessage ??
              'Akun Anda digunakan untuk login pada perangkat lain.',
        );
      case 'ACCOUNT_DISABLED':
        return AccountDisabledFailure(
          message:
              serverMessage ?? 'Akun Anda sedang dinonaktifkan. Hubungi admin.',
        );
      case 'UNAUTHENTICATED':
        return UnauthenticatedFailure(
          message:
              serverMessage ??
              'Sesi Anda telah berakhir. Silakan masuk kembali.',
        );
      case 'ROLE_WAREHOUSE_REMOVED':
        // Endpoint role gudang store lama sudah dihapus backend (410);
        // frontend tidak lagi memanggilnya, pesan ini jaga-jaga bila
        // versi aplikasi lama masih mencobanya.
        return ForbiddenFailure(
          message:
              serverMessage ??
              'Role gudang lama sudah dihapus. Gunakan akun Admin '
                  'Gudang yang terikat gudang luar.',
        );
      case 'FORBIDDEN':
        return ForbiddenFailure(
          message:
              serverMessage ??
              'Anda tidak memiliki izin untuk membuka halaman ini.',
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
          fieldErrors: fieldErrors,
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
              'Barang masih dipakai pesanan aktif sehingga belum dapat '
                  'dihapus. Selesaikan atau batalkan pesanan aktifnya dulu.',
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
      case 'ORDER_NOT_FINALIZED':
        return OrderNotFinalizedFailure(
          message:
              serverMessage ??
              'Invoice hanya tersedia untuk penjualan yang sudah difinalisasi.',
        );
      case 'RETURN_PREVIEW_STALE':
        return ReturnPreviewStaleFailure(
          message:
              serverMessage ??
              'Data retur berubah. Preview terbaru telah dimuat, silakan periksa ulang.',
          details: details,
        );
      case 'INVALID_REFUND_AMOUNT':
        return InvalidRefundAmountFailure(
          message:
              serverMessage ??
              'Jumlah tunai dan transfer harus sama persis dengan nominal pengembalian dana.',
        );
      case 'REFUND_NOT_REQUIRED':
        return RefundNotRequiredFailure(
          message:
              serverMessage ??
              'Tidak diperlukan pengembalian dana untuk retur ini.',
        );
      case 'RETURN_ALREADY_REFUNDED':
        return ReturnAlreadyRefundedFailure(
          message:
              serverMessage ??
              'Pengembalian dana untuk retur ini sudah dicatat sebelumnya.',
        );
      case 'INSPECTION_QTY_EXCEEDED':
        return InspectionQtyExceededFailure(
          message:
              serverMessage ??
              'Jumlah layak dan tidak layak jual melebihi sisa yang belum diperiksa.',
        );
      case 'REPORT_RANGE_EXCEEDED':
        return ReportRangeExceededFailure(
          message:
              serverMessage ??
              'Rentang tanggal laporan melebihi batas maksimum yang diizinkan.',
        );
      case 'INVALID_DATE_RANGE':
        return InvalidDateRangeFailure(
          message:
              serverMessage ??
              'Tanggal akhir tidak boleh lebih kecil dari tanggal awal.',
        );
      case 'SALE_NOT_FOUND':
      case 'ORDER_NOT_FOUND':
        return NotFoundFailure(
          message: serverMessage ?? 'Data transaksi tidak ditemukan.',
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
              'Barang dari hasil penyimpanan sebelumnya telah dihapus. Silakan buat ulang.',
        );
      case 'RATE_LIMITED':
        return RateLimitedFailure(
          message:
              serverMessage ??
              'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.',
        );
      case 'IMPORT_FILE_INVALID':
      case 'IMPORT_IN_PROGRESS':
        return ValidationFailure(
          message:
              serverMessage ??
              'File import tidak dapat diproses. Periksa kembali file Anda.',
          fieldErrors: const <String, List<String>>{},
        );
    }

    if (statusCode == 401) {
      return UnauthenticatedFailure(
        message:
            serverMessage ?? 'Sesi Anda telah berakhir. Silakan masuk kembali.',
      );
    }
    if (statusCode == 403) {
      return ForbiddenFailure(
        message:
            serverMessage ??
            'Anda tidak memiliki izin untuk membuka halaman ini.',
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
            'Sesi halaman telah berakhir. Muat ulang halaman lalu coba lagi.',
      );
    }
    if (statusCode == 422) {
      return ValidationFailure(
        message: serverMessage ?? 'Periksa kembali data yang Anda masukkan.',
        fieldErrors: fieldErrors,
      );
    }
    if (statusCode == 429) {
      return RateLimitedFailure(
        message:
            serverMessage ??
            'Terlalu banyak percobaan dalam waktu singkat. Coba lagi nanti.',
      );
    }

    // Unknown/special error codes (e.g. a login rejected because the
    // account is already active on another device) must keep the
    // backend's Indonesian message so it can be shown as-is.
    return HttpResponseFailure(
      statusCode: statusCode,
      message:
          serverMessage ??
          'Layanan sedang mengalami gangguan. Silakan coba kembali beberapa saat lagi.',
    );
  }

  /// Normalizes an error body to a string-keyed map. Dio normally decodes
  /// JSON into `Map<String, dynamic>`, but a non-JSON content type (proxy,
  /// misconfigured server) leaves the body as a raw JSON [String]; decoding
  /// it here keeps coded error messages from being lost.
  Map<String, dynamic>? _asStringKeyedMap(Object? value) {
    var candidate = value;
    if (candidate is String) {
      try {
        candidate = jsonDecode(candidate);
      } catch (_) {
        return null;
      }
    }
    if (candidate is Map<String, dynamic>) return candidate;
    if (candidate is Map) {
      return candidate.map(
        (key, entryValue) => MapEntry(key.toString(), entryValue),
      );
    }
    return null;
  }

  bool _isUsernameTaken(
    String? serverMessage,
    Map<String, List<String>> fieldErrors,
  ) {
    if (isUsernameTakenMessage(serverMessage)) return true;
    final usernameErrors = fieldErrors['username'];
    if (usernameErrors == null) return false;
    return usernameErrors.any(isUsernameTakenMessage);
  }

  UsernameTakenFailure _usernameTakenFailure(
    Map<String, List<String>> fieldErrors,
  ) {
    return UsernameTakenFailure(
      fieldErrors: <String, List<String>>{
        ...fieldErrors,
        'username': const <String>[usernameTakenMessage],
      },
    );
  }

  /// Membaca error per-field dari bentuk-bentuk yang dipakai backend:
  /// `{field: [pesan]}`, `{field: pesan}`, terbungkus
  /// `{errors: {field: [pesan]}}`, satu entri `{field, message}`,
  /// atau daftar entri `{field, message}`.
  Map<String, List<String>> _parseFieldErrors(dynamic raw) {
    final parsed = <String, List<String>>{};

    void addMessages(String field, dynamic value) {
      final messages = <String>[
        if (value is List)
          ...value
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty),
        if (value is String && value.trim().isNotEmpty) value.trim(),
      ];
      if (messages.isEmpty) return;
      parsed.putIfAbsent(field, () => <String>[]).addAll(messages);
    }

    void readMap(Map<String, dynamic> map) {
      final nested = _asStringKeyedMap(map['errors']);
      if (nested != null) readMap(nested);
      final field = map['field'];
      if (field is String && field.trim().isNotEmpty) {
        addMessages(field.trim(), map['message'] ?? map['messages']);
      }
      for (final entry in map.entries) {
        if (entry.key == 'errors' || entry.key == 'field') continue;
        if (entry.key == 'message' && field is String) continue;
        addMessages(entry.key, entry.value);
      }
    }

    final map = _asStringKeyedMap(raw);
    if (map != null) {
      readMap(map);
    } else if (raw is List) {
      for (final item in raw) {
        final itemMap = _asStringKeyedMap(item);
        if (itemMap != null) readMap(itemMap);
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
  final outcomeStream = ref.watch(apiNetworkOutcomeStreamProvider);
  return ApiClient(
    config: config,
    platformDelegate: platformDelegate,
    onAuthFailure: (failure) {
      if (!authEvents.isClosed) {
        authEvents.add(failure);
      }
    },
    onNetworkOutcome: (outcome) {
      if (!outcomeStream.isClosed) {
        outcomeStream.add(outcome);
      }
    },
  );
});
