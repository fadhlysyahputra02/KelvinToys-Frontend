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

/// Sales account already has an active session on another device, so this
/// login is rejected (`409 SALES_ALREADY_LOGGED_IN`). The backend message is
/// shown as-is; this is not a server outage and must not be mapped to one.
final class SalesAlreadyLoggedInFailure extends ApiFailure {
  const SalesAlreadyLoggedInFailure({
    super.message =
        'Akun sales ini sedang login di perangkat lain. Logout dulu dari '
        'perangkat tersebut, lalu coba lagi.',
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

/// Pesan baku yang ditampilkan dekat field username bila username
/// sudah dipakai akun lain, apa pun redaksi mentah dari backend.
const String usernameTakenMessage = 'Username sudah terpakai.';

/// True bila [message] adalah keterangan username sudah dipakai akun
/// lain, dalam redaksi backend yang dikenal (Indonesia maupun pesan
/// bawaan validasi Laravel berbahasa Inggris).
bool isUsernameTakenMessage(String? message) {
  if (message == null) return false;
  final text = message.trim().toLowerCase();
  if (text.isEmpty) return false;
  return text.contains('username sudah terpakai') ||
      text.contains('username sudah dipakai') ||
      text.contains('username sudah digunakan') ||
      text.contains('username telah digunakan') ||
      text.contains('username sudah ada') ||
      text.contains('already been taken') ||
      text.contains('username is taken') ||
      text.contains('username taken');
}

/// Validation failure (`422 VALIDATION_ERROR`) with optional per-field messages.
base class ValidationFailure extends ApiFailure {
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

/// Username sudah dipakai akun lain (`USERNAME_TAKEN`, atau validasi
/// `username` berisi keterangan sudah terpakai). Turunan
/// [ValidationFailure] agar penanganan validasi per-field yang sudah
/// ada tetap menerima error ini, dengan pesan baku
/// [usernameTakenMessage] pada field `username` — bukan pesan
/// generik/mentah dari backend.
final class UsernameTakenFailure extends ValidationFailure {
  const UsernameTakenFailure({
    super.message = usernameTakenMessage,
    super.fieldErrors = const <String, List<String>>{
      'username': <String>[usernameTakenMessage],
    },
    super.title = 'Username Sudah Terpakai',
  });
}

/// Candidate item returned when `SIMILAR_NAME_CONFIRMATION_REQUIRED` occurs.
class SimilarProductCandidate {
  const SimilarProductCandidate({
    required this.id,
    required this.name,
    required this.isActive,
    this.itemCode,
  });

  final int id;
  final String? itemCode;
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

/// Warning item returned by `422 BELOW_COST_CONFIRMATION_REQUIRED`.
class BelowCostWarning {
  const BelowCostWarning({
    required this.productId,
    required this.itemCode,
    required this.name,
    required this.latestCostPiece,
    required this.piecesPerBox,
    required this.expectedBoxCost,
    required this.sellingPricePiece,
    required this.sellingPriceBox,
    required this.pieceBelowCost,
    required this.boxBelowCost,
  });

  final int productId;
  final String itemCode;
  final String name;
  final String latestCostPiece;
  final int piecesPerBox;
  final String expectedBoxCost;
  final String sellingPricePiece;
  final String sellingPriceBox;
  final bool pieceBelowCost;
  final bool boxBelowCost;
}

/// Server requires explicit confirmation for selling price below cost
/// (`422 BELOW_COST_CONFIRMATION_REQUIRED`).
final class BelowCostConfirmationFailure extends ApiFailure {
  const BelowCostConfirmationFailure({
    required super.message,
    required this.warnings,
    super.title = 'Peringatan Harga Jual di Bawah Modal',
  });

  final List<BelowCostWarning> warnings;
}

/// Server requires explicit confirmation for zero cost (`422 ZERO_COST_CONFIRMATION_REQUIRED`).
final class ZeroCostConfirmationFailure extends ApiFailure {
  const ZeroCostConfirmationFailure({
    required super.message,
    required this.productIds,
    super.title = 'Konfirmasi Modal Nol',
  });

  final List<int> productIds;
}

/// Initial stock not allowed because product already has history or duplicate
/// in document (`422 INITIAL_STOCK_NOT_ALLOWED`).
final class InitialStockNotAllowedFailure extends ApiFailure {
  const InitialStockNotAllowedFailure({
    required super.message,
    super.title = 'Stok Awal Tidak Diizinkan',
  });
}

/// Box conversion changed since preview (`409 PIECES_PER_BOX_CONFLICT`).
final class PiecesPerBoxConflictFailure extends ApiFailure {
  const PiecesPerBoxConflictFailure({
    required super.message,
    this.productId,
    this.itemCode,
    this.expectedPiecesPerBox,
    this.currentPiecesPerBox,
    super.title = 'Konflik Isi Dus Produk',
  });

  final int? productId;
  final String? itemCode;
  final int? expectedPiecesPerBox;
  final int? currentPiecesPerBox;
}

/// Same idempotency key reused with a different business payload (`409 IDEMPOTENCY_CONFLICT`).
final class IdempotencyConflictFailure extends ApiFailure {
  const IdempotencyConflictFailure({
    required super.message,
    super.title = 'Konflik Idempotency Key',
  });
}

/// Product cannot be deleted because it has stock or operational history
/// (`422 PRODUCT_DELETE_BLOCKED`).
final class ProductDeleteBlockedFailure extends ApiFailure {
  const ProductDeleteBlockedFailure({
    required super.message,
    super.title = 'Barang Tidak Dapat Dihapus',
  });
}

/// Idempotency key belonged to a product that was permanently deleted
/// (`410 IDEMPOTENCY_RESOURCE_DELETED`).
final class IdempotencyResourceDeletedFailure extends ApiFailure {
  const IdempotencyResourceDeletedFailure({
    required super.message,
    super.title = 'Operasi Sebelumnya Telah Dihapus',
  });
}

/// Insufficient stock in the target bucket (`422 INSUFFICIENT_STOCK`).
final class InsufficientStockFailure extends ApiFailure {
  const InsufficientStockFailure({
    required super.message,
    this.stockBucket,
    this.available,
    this.requested,
    super.title = 'Stok Tidak Mencukupi',
  });

  final String? stockBucket;
  final int? available;
  final int? requested;
}

/// Stock snapshot / version conflict on physical stock adjustment
/// (`409 STOCK_SNAPSHOT_CONFLICT`).
final class StockSnapshotConflictFailure extends ApiFailure {
  const StockSnapshotConflictFailure({
    required super.message,
    this.currentVersion,
    this.currentBucketBalance,
    this.currentSellableStock,
    this.currentUnsellableStock,
    super.title = 'Konflik Saldo Stok Terbaru',
  });

  final int? currentVersion;
  final int? currentBucketBalance;
  final int? currentSellableStock;
  final int? currentUnsellableStock;
}

/// Product is inactive and cannot be used for stock condition/adjustment
/// (`422 PRODUCT_INACTIVE`).
final class ProductInactiveFailure extends ApiFailure {
  const ProductInactiveFailure({
    required super.message,
    super.title = 'Barang Nonaktif',
  });
}

/// Product does not exist or has been permanently deleted
/// (`404 PRODUCT_NOT_FOUND`).
final class ProductNotFoundFailure extends ApiFailure {
  const ProductNotFoundFailure({
    required super.message,
    super.title = 'Barang Tidak Ditemukan',
  });
}

/// Customer is required when confirming an order (`422 CUSTOMER_REQUIRED`).
final class CustomerRequiredFailure extends ApiFailure {
  const CustomerRequiredFailure({
    required super.message,
    super.title = 'Pelanggan Wajib Diisi',
  });
}

/// Duplicate product in a single order (`422 DUPLICATE_ORDER_PRODUCT`).
final class DuplicateOrderProductFailure extends ApiFailure {
  const DuplicateOrderProductFailure({
    required super.message,
    super.title = 'Barang Duplikat',
  });
}

/// Price or pieces_per_box changed between draft/preview and confirm/revise
/// (`409 ORDER_SNAPSHOT_CONFLICT`).
final class OrderSnapshotConflictFailure extends ApiFailure {
  const OrderSnapshotConflictFailure({
    required super.message,
    this.changes = const <Map<String, dynamic>>[],
    super.title = 'Perubahan Harga / Isi Dus',
  });

  final List<Map<String, dynamic>> changes;
}

/// Available stock (`sellable_stock - reserved_stock`) is insufficient for order
/// confirm or admin revision (`422 INSUFFICIENT_AVAILABLE_STOCK`).
final class InsufficientAvailableStockFailure extends ApiFailure {
  const InsufficientAvailableStockFailure({
    required super.message,
    this.sellableStock,
    this.reservedStock,
    this.availableStock,
    this.requestedPieces,
    this.maxAvailablePieces,
    this.acceptedOrderJson,
    this.acceptedHoldJson,
    this.serverTime,
    this.itemDetails = const <Map<String, dynamic>>[],
    super.title = 'Stok Tersedia Tidak Cukup',
  });

  final int? sellableStock;
  final int? reservedStock;
  final int? availableStock;
  final int? requestedPieces;
  final int? maxAvailablePieces;
  final Map<String, dynamic>? acceptedOrderJson;
  final Map<String, dynamic>? acceptedHoldJson;
  final DateTime? serverTime;
  final List<Map<String, dynamic>> itemDetails;
}

/// Temporary hold has expired (`409 HOLD_EXPIRED`).
final class HoldExpiredFailure extends ApiFailure {
  const HoldExpiredFailure({
    required super.message,
    this.expiredProductIds = const <int>[],
    this.serverTime,
    super.title = 'Hold Stok Kedaluwarsa',
  });

  final List<int> expiredProductIds;
  final DateTime? serverTime;
}

/// Release request carried a stale hold_revision (`409 HOLD_REVISION_CONFLICT`).
final class HoldRevisionConflictFailure extends ApiFailure {
  const HoldRevisionConflictFailure({
    required super.message,
    super.title = 'Konflik Revisi Hold',
  });
}

/// Finalization preview is stale because product cost or order version changed
/// (`409 FINALIZE_PREVIEW_STALE`).
final class FinalizePreviewStaleFailure extends ApiFailure {
  const FinalizePreviewStaleFailure({
    required super.message,
    this.latestPreviewJson,
    super.title = 'Preview Finalisasi Kedaluwarsa',
  });

  final Map<String, dynamic>? latestPreviewJson;
}

/// Line discount is invalid (`422 INVALID_DISCOUNT`).
final class InvalidDiscountFailure extends ApiFailure {
  const InvalidDiscountFailure({
    required super.message,
    super.title = 'Diskon Tidak Valid',
  });
}

/// Total payable is zero (`422 ZERO_PAYABLE_NOT_ALLOWED`).
final class ZeroPayableFailure extends ApiFailure {
  const ZeroPayableFailure({
    required super.message,
    super.title = 'Total Tagihan Nol Tidak Diizinkan',
  });
}

/// One or more items have unset cost (`422 COST_NOT_SET`).
final class CostNotSetFailure extends ApiFailure {
  const CostNotSetFailure({
    required super.message,
    super.title = 'Modal Barang Belum Ditetapkan',
  });
}

/// Payment payload is invalid (`422 INVALID_PAYMENT`).
final class InvalidPaymentFailure extends ApiFailure {
  const InvalidPaymentFailure({
    required super.message,
    super.title = 'Pembayaran Tidak Valid',
  });
}

/// Cash tendered is less than cash applied (`422 INSUFFICIENT_PAYMENT`).
final class InsufficientPaymentFailure extends ApiFailure {
  const InsufficientPaymentFailure({
    required super.message,
    super.title = 'Pembayaran Kurang',
  });
}

/// Order status does not allow this operation (`422 INVALID_ORDER_STATUS`).
final class InvalidOrderStatusFailure extends ApiFailure {
  const InvalidOrderStatusFailure({
    required super.message,
    super.title = 'Status Pesanan Tidak Sesuai',
  });
}

/// Order has not been finalized yet (`422 ORDER_NOT_FINALIZED`).
final class OrderNotFinalizedFailure extends ApiFailure {
  const OrderNotFinalizedFailure({
    required super.message,
    super.title = 'Pesanan Belum Difinalisasi',
  });
}

/// Return preview is stale (`409 RETURN_PREVIEW_STALE`).
final class ReturnPreviewStaleFailure extends ApiFailure {
  const ReturnPreviewStaleFailure({
    required super.message,
    this.details,
    super.title = 'Preview Retur Perlu Diperbarui',
  });

  final Map<String, dynamic>? details;
}

/// Refund amount does not equal `refund_due` (`422 INVALID_REFUND_AMOUNT`).
final class InvalidRefundAmountFailure extends ApiFailure {
  const InvalidRefundAmountFailure({
    required super.message,
    super.title = 'Nominal Refund Tidak Sesuai',
  });
}

/// Refund is not required because `refund_due == 0` (`422 REFUND_NOT_REQUIRED`).
final class RefundNotRequiredFailure extends ApiFailure {
  const RefundNotRequiredFailure({
    required super.message,
    super.title = 'Tidak Diperlukan Pengembalian Dana',
  });
}

/// Return has already been refunded (`409 RETURN_ALREADY_REFUNDED`).
final class ReturnAlreadyRefundedFailure extends ApiFailure {
  const ReturnAlreadyRefundedFailure({
    required super.message,
    super.title = 'Refund Sudah Dicatat',
  });
}

/// Inspection quantity exceeds pending inspection pieces (`422 INSPECTION_QTY_EXCEEDED`).
final class InspectionQtyExceededFailure extends ApiFailure {
  const InspectionQtyExceededFailure({
    required super.message,
    super.title = 'Jumlah Pemeriksaan Melebihi Sisa',
  });
}

/// Report date range exceeds backend `REPORT_MAX_RANGE_DAYS` (`422 REPORT_RANGE_EXCEEDED`).
final class ReportRangeExceededFailure extends ApiFailure {
  const ReportRangeExceededFailure({
    required super.message,
    super.title = 'Rentang Tanggal Terlalu Panjang',
  });
}

/// Report date range is invalid (`422 INVALID_DATE_RANGE`).
final class InvalidDateRangeFailure extends ApiFailure {
  const InvalidDateRangeFailure({
    required super.message,
    super.title = 'Rentang Tanggal Tidak Valid',
  });
}

/// Physical adjustment below active reserved_stock
/// (`422 ADJUSTMENT_BELOW_RESERVED_STOCK`).
final class AdjustmentBelowReservedStockFailure extends ApiFailure {
  const AdjustmentBelowReservedStockFailure({
    required super.message,
    super.title = 'Terdapat Booking Aktif',
  });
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
