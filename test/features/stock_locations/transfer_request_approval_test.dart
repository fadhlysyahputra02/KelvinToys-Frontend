import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/routes.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_client.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/notifications/domain/app_notification.dart';
import 'package:kelvin_toys/features/notifications/presentation/notification_ui_helpers.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/data/warehouse_transfer_requests_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/domain/warehouse_transfer_request.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/admin_transfer_requests_page.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/warehouse_transfer_requests_page.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';

Map<String, dynamic> _requestJson({
  int id = 7,
  String status = 'pending',
  Object? reviewedBy,
  String? reviewedAt,
}) {
  return <String, dynamic>{
    'id': id,
    'product_id': 100,
    'product_name': 'Boneka Beruang',
    'product_code': 'KT-100',
    'from_stock_location_id': 2,
    'from_location_name': 'CC-02',
    'to_stock_location_id': 1,
    'to_location_name': 'Store',
    'quantity_pieces': 4,
    'reason': 'Stok Store menipis',
    'status': status,
    'requested_by': <String, dynamic>{
      'id': 9,
      'name': 'Admin Gudang CC',
      'username': 'gudang_cc',
    },
    'reviewed_by': reviewedBy,
    'reviewed_at': reviewedAt,
    'created_at': '2026-12-29T12:00:00.000Z',
  };
}

WarehouseTransferRequest _request({
  int id = 7,
  WarehouseTransferRequestStatus status =
      WarehouseTransferRequestStatus.pending,
}) {
  return WarehouseTransferRequest(
    id: id,
    productId: 100,
    productName: 'Boneka Beruang',
    productCode: 'KT-100',
    fromStockLocationId: 2,
    fromLocationName: 'CC-02',
    toStockLocationId: 1,
    toLocationName: 'Store',
    quantityPieces: 4,
    status: status,
    reason: 'Stok Store menipis',
    requestedBy: const TransferRequestActor(
      id: 9,
      name: 'Admin Gudang CC',
      username: 'gudang_cc',
    ),
    createdAt: DateTime.utc(2026, 12, 29, 12),
  );
}

void main() {
  group('model pengajuan perpindahan', () {
    test('parse kontrak persis dan label Gudang [nama] tanpa Luar', () {
      final pending = WarehouseTransferRequest.tryFromJson(_requestJson())!;
      expect(pending.id, 7);
      expect(pending.productLabel, 'KT-100 — Boneka Beruang');
      expect(pending.fromLabel, 'Gudang CC-02');
      expect(pending.toLabel, 'Store');
      expect(pending.routeLabel, 'Gudang CC-02 → Store');
      expect(pending.status, WarehouseTransferRequestStatus.pending);
      expect(pending.status.displayLabel, 'Menunggu Persetujuan');
      expect(pending.requestedBy!.displayName, 'Admin Gudang CC (gudang_cc)');
      expect(pending.reviewedBy, isNull);
      expect(pending.reviewedAt, isNull);

      final approved = WarehouseTransferRequest.tryFromJson(
        _requestJson(
          status: 'approved',
          reviewedBy: <String, dynamic>{
            'id': 1,
            'name': 'Admin Utama',
            'username': 'admin',
          },
          reviewedAt: '2026-12-29T13:00:00.000Z',
        ),
      )!;
      expect(approved.status.displayLabel, 'Disetujui');
      expect(approved.reviewedBy!.displayName, 'Admin Utama (admin)');

      final rejected = WarehouseTransferRequest.tryFromJson(
        _requestJson(status: 'rejected'),
      )!;
      expect(rejected.status.displayLabel, 'Ditolak');

      // Nama gudang yang terlanjur berawalan Gudang Luar tetap
      // tampil Gudang [nama].
      final legacy = WarehouseTransferRequest.tryFromJson(
        _requestJson()..['from_location_name'] = 'Gudang Luar CC-02',
      )!;
      expect(legacy.fromLabel, 'Gudang CC-02');
    });
  });

  group('repository pengajuan perpindahan', () {
    test('endpoint dan body persis kontrak backend', () async {
      final client = _CapturingApiClient();
      final repo = ApiWarehouseTransferRequestsRepository(apiClient: client);

      final created = await repo.createTransferRequest(
        productId: 100,
        quantityPieces: 4,
        reason: 'Stok Store menipis',
      );
      expect(client.calls.last, 'POST /warehouse-transfer-requests');
      expect(client.lastData, <String, dynamic>{
        'product_id': 100,
        'quantity_pieces': 4,
        'reason': 'Stok Store menipis',
      });
      expect(created.request!.status, WarehouseTransferRequestStatus.pending);
      expect(created.message, 'Pengajuan dari backend.');

      // Alasan kosong tidak dikirim (opsional di kontrak).
      await repo.createTransferRequest(productId: 100, quantityPieces: 1);
      expect(client.lastData, <String, dynamic>{
        'product_id': 100,
        'quantity_pieces': 1,
      });

      final pending = await repo.fetchTransferRequests(
        status: WarehouseTransferRequestStatus.pending,
      );
      expect(client.calls.last, 'GET /warehouse-transfer-requests');
      expect(client.lastQuery, <String, dynamic>{'status': 'pending'});
      expect(pending, hasLength(1));

      final approved = await repo.approveTransferRequest(id: 7);
      expect(
        client.calls.last,
        'POST /admin/warehouse-transfer-requests/7/approve',
      );
      expect(approved.request!.status, WarehouseTransferRequestStatus.approved);

      final rejected = await repo.rejectTransferRequest(
        id: 8,
        reason: 'Masih dibutuhkan',
      );
      expect(
        client.calls.last,
        'POST /admin/warehouse-transfer-requests/8/reject',
      );
      expect(client.lastData, <String, dynamic>{'reason': 'Masih dibutuhkan'});
      expect(rejected.request!.status, WarehouseTransferRequestStatus.rejected);
    });
  });

  group('halaman pengajuan Admin Gudang', () {
    testWidgets('qty melebihi tersedia ditolak, pengajuan valid terkirim dan '
        'statusnya tampil menunggu', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requestsRepo = _FakeTransferRequestsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_warehouseAdminUser),
            ),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
            warehouseTransferRequestsRepositoryProvider.overrideWithValue(
              requestsRepo,
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WarehouseTransferRequestsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pengajuan Pindah Stok'), findsOneWidget);
      expect(find.textContaining('Gudang CC-02'), findsWidgets);
      expect(find.textContaining('Gudang Luar'), findsNothing);
      expect(find.textContaining('tersedia 10 pcs'), findsWidgets);

      final qtyField = find.byKey(const ValueKey('transfer-request-qty'));
      await tester.enterText(qtyField, '11');
      await tester.tap(find.byKey(const ValueKey('transfer-request-submit')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Qty transfer melebihi stok tersedia di Gudang CC-02 '
          '(10 pcs)',
        ),
        findsOneWidget,
      );
      expect(requestsRepo.createCalls, 0);

      await tester.enterText(qtyField, '4');
      await tester.enterText(
        find.byKey(const ValueKey('transfer-request-reason')),
        'Stok Store menipis',
      );
      await tester.tap(find.byKey(const ValueKey('transfer-request-submit')));
      await tester.pumpAndSettle();
      // Konfirmasi menegaskan stok belum bergerak.
      expect(find.text('Ajukan pindah stok ke Store?'), findsOneWidget);
      expect(find.textContaining('stok belum bergerak'), findsOneWidget);
      await tester.tap(find.text('Ya, ajukan'));
      await tester.pumpAndSettle();

      expect(requestsRepo.createCalls, 1);
      expect(requestsRepo.lastCreateQty, 4);
      expect(requestsRepo.lastCreateReason, 'Stok Store menipis');
      // Status pengajuan tampil di daftar Pengajuan Saya.
      expect(find.text('Pengajuan Saya'), findsOneWidget);
      expect(find.text('Menunggu Persetujuan'), findsWidgets);
      expect(find.textContaining('Belum bergerak'), findsOneWidget);
    });
  });

  group('halaman persetujuan Admin Utama', () {
    testWidgets('daftar pending, tombol simetris, setujui dan tolak dengan '
        'konfirmasi jelas', (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requestsRepo = _FakeTransferRequestsRepository(
        initial: [_request(id: 7), _request(id: 8)],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseTransferRequestsRepositoryProvider.overrideWithValue(
              requestsRepo,
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AdminTransferRequestsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Persetujuan Perpindahan'), findsOneWidget);
      // Halaman membuka daftar yang menunggu keputusan.
      expect(
        requestsRepo.lastFetchStatus,
        WarehouseTransferRequestStatus.pending,
      );
      expect(find.textContaining('Gudang CC-02'), findsWidgets);
      expect(find.textContaining('Gudang Luar'), findsNothing);
      expect(find.text('Setujui'), findsNWidgets(2));
      expect(find.text('Tolak'), findsNWidgets(2));

      // Tombol Tolak/Setujui sama lebar di mobile.
      final rejectRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Tolak').first,
      );
      final approveRect = tester.getRect(
        find.widgetWithText(FilledButton, 'Setujui').first,
      );
      expect(rejectRect.width, closeTo(approveRect.width, 0.1));
      expect(rejectRect.left, greaterThanOrEqualTo(0));
      expect(approveRect.right, lessThanOrEqualTo(390));

      // Setujui pengajuan pertama.
      await tester.tap(find.text('Setujui').first);
      await tester.pumpAndSettle();
      expect(find.text('Setujui pengajuan pindah stok?'), findsOneWidget);
      expect(find.textContaining('stok Store bertambah'), findsOneWidget);
      await tester.tap(find.text('Ya, setujui'));
      await tester.pumpAndSettle();
      expect(requestsRepo.approvedIds, [7]);
      expect(find.text('Setujui'), findsOneWidget);

      // Tolak pengajuan kedua dengan alasan.
      await tester.tap(find.text('Tolak'));
      await tester.pumpAndSettle();
      expect(find.text('Tolak pengajuan pindah stok?'), findsOneWidget);
      expect(find.textContaining('stok tetap di Gudang CC-02'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('reject-reason')),
        'Masih dibutuhkan di gudang',
      );
      await tester.tap(find.text('Ya, tolak'));
      await tester.pumpAndSettle();
      expect(requestsRepo.rejectedIds, [8]);
      expect(requestsRepo.lastRejectReason, 'Masih dibutuhkan di gudang');
      expect(find.text('Tidak ada pengajuan menunggu'), findsOneWidget);
    });
  });

  group('riwayat narasi dan notifikasi hasil', () {
    test('narasi backend tampil dengan label Gudang [nama]', () {
      final movement = StockMovement.fromJson(<String, dynamic>{
        'id': 5,
        'product_id': 100,
        'product_code': 'KT-100',
        'product_name': 'Boneka Beruang',
        'movement_type': 'transfer',
        'quantity': 4,
        'transfer_direction': 'warehouse_to_store',
        'narrative':
            'Admin Utama menyetujui pengajuan gudang_cc dan '
            'memindahkan 4 pcs Boneka Beruang (KT-100) dari Stock '
            'Gudang Luar CC-02 ke Stock Gudang Store. Sisa Stock '
            'Gudang Luar CC-02: 6 pcs; sisa Stock Gudang Store: '
            '14 pcs. 29 Desember 2026 pukul 19.15 WIB.',
        'occurred_at': '2026-12-29T12:15:00.000Z',
      });
      expect(movement.transferDirection, 'warehouse_to_store');
      expect(
        movement.narrativeLabel,
        'Admin Utama menyetujui pengajuan gudang_cc dan '
        'memindahkan 4 pcs Boneka Beruang (KT-100) dari Gudang '
        'CC-02 ke Store. Sisa Gudang CC-02: 6 pcs; sisa Store: '
        '14 pcs. 29 Desember 2026 pukul 19.15 WIB.',
      );
      expect(movement.narrativeLabel, isNot(contains('Luar')));
    });

    test('notifikasi hasil keputusan diarahkan ke halaman yang benar', () {
      const adminNotification = AppNotification(
        id: 1,
        type: 'warehouse_transfer_request_created',
        title: 'Pengajuan pindah stok baru',
        body: 'gudang_cc mengajukan 4 pcs dari Gudang CC-02 ke Store.',
        targetType: 'warehouse_transfer_request',
        targetId: 7,
        targetPath: '/admin/persetujuan-perpindahan',
      );
      expect(notificationIconFor(adminNotification), Icons.fact_check_outlined);
      expect(
        resolveNotificationTarget(
          adminNotification,
          role: UserRole.administrator,
        ),
        AppRoutes.adminTransferRequests,
      );
      // Path admin tidak bocor ke area Admin Gudang.
      expect(
        resolveNotificationTarget(
          adminNotification,
          role: UserRole.warehouseAdmin,
        ),
        isNull,
      );

      const warehouseNotification = AppNotification(
        id: 2,
        type: 'warehouse_transfer_request_approved',
        title: 'Pengajuan disetujui',
        body: '4 pcs Boneka Beruang sudah dipindahkan ke Store.',
        targetType: 'warehouse_transfer_request',
        targetId: 7,
        targetPath: '/gudang/pengajuan-perpindahan',
      );
      expect(
        resolveNotificationTarget(
          warehouseNotification,
          role: UserRole.warehouseAdmin,
        ),
        AppRoutes.warehouseTransferRequests,
      );
    });
  });
}

const _warehouseAdminUser = UserAccount(
  id: 9,
  name: 'Admin Gudang CC',
  username: 'gudang_cc',
  role: UserRole.warehouseAdmin,
  isActive: true,
  storeId: 1,
  stockLocationId: 2,
  stockLocationName: 'CC-02',
  stockLocationType: 'external',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

class _FakeTransferRequestsRepository
    implements WarehouseTransferRequestsRepository {
  _FakeTransferRequestsRepository({
    List<WarehouseTransferRequest> initial = const [],
  }) : _requests = List.of(initial);

  final List<WarehouseTransferRequest> _requests;
  int createCalls = 0;
  int? lastCreateQty;
  String? lastCreateReason;
  WarehouseTransferRequestStatus? lastFetchStatus;
  final List<int> approvedIds = <int>[];
  final List<int> rejectedIds = <int>[];
  String? lastRejectReason;

  @override
  Future<WarehouseTransferRequestResult> createTransferRequest({
    required int productId,
    required int quantityPieces,
    String? reason,
  }) async {
    createCalls++;
    lastCreateQty = quantityPieces;
    lastCreateReason = reason;
    final request = _request(id: 7);
    _requests.add(request);
    return WarehouseTransferRequestResult(
      message:
          'Pengajuan pindah stok terkirim. Stok belum bergerak '
          'sebelum disetujui Admin Utama.',
      request: request,
    );
  }

  @override
  Future<List<WarehouseTransferRequest>> fetchTransferRequests({
    WarehouseTransferRequestStatus? status,
  }) async {
    lastFetchStatus = status;
    return _requests
        .where((request) => status == null || request.status == status)
        .toList();
  }

  @override
  Future<WarehouseTransferRequestResult> approveTransferRequest({
    required int id,
  }) async {
    approvedIds.add(id);
    _replaceStatus(id, WarehouseTransferRequestStatus.approved);
    return const WarehouseTransferRequestResult(
      message: 'Pengajuan disetujui dan stok sudah dipindahkan.',
    );
  }

  @override
  Future<WarehouseTransferRequestResult> rejectTransferRequest({
    required int id,
    String? reason,
  }) async {
    rejectedIds.add(id);
    lastRejectReason = reason;
    _replaceStatus(id, WarehouseTransferRequestStatus.rejected);
    return const WarehouseTransferRequestResult(
      message: 'Pengajuan ditolak. Stok tidak berpindah.',
    );
  }

  void _replaceStatus(int id, WarehouseTransferRequestStatus status) {
    final index = _requests.indexWhere((request) => request.id == id);
    if (index < 0) return;
    final old = _requests[index];
    _requests[index] = WarehouseTransferRequest(
      id: old.id,
      productId: old.productId,
      productName: old.productName,
      productCode: old.productCode,
      fromStockLocationId: old.fromStockLocationId,
      fromLocationName: old.fromLocationName,
      toStockLocationId: old.toStockLocationId,
      toLocationName: old.toLocationName,
      quantityPieces: old.quantityPieces,
      status: status,
      reason: old.reason,
      requestedBy: old.requestedBy,
      createdAt: old.createdAt,
    );
  }
}

class _FakeStockLocationsRepository extends Fake
    implements StockLocationsRepository {
  @override
  Future<
    ({
      List<WarehouseProduct> items,
      PaginationMeta pagination,
      StockLocation? stockLocation,
    })
  >
  fetchExternalWarehouseProducts({
    String? search,
    bool? hasStock,
    int page = 1,
    int perPage = 25,
  }) async {
    return (
      items: const <WarehouseProduct>[
        WarehouseProduct(
          id: 100,
          itemCode: 'KT-100',
          name: 'Boneka Beruang',
          piecesPerBox: 12,
          sellableStock: 12,
          reservedStock: 2,
          tempReservedStock: 0,
          availableStock: 10,
          unsellableStock: 0,
          isActive: true,
          version: 1,
          stockLocationId: 2,
          stockLocationName: 'CC-02',
        ),
      ],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 100,
        total: 1,
        lastPage: 1,
      ),
      stockLocation: const StockLocation(
        id: 2,
        name: 'CC-02',
        type: StockLocationType.external,
      ),
    );
  }
}

class _CapturingApiClient extends ApiClient {
  _CapturingApiClient()
    : super(config: AppConfig.fromRaw('http://localhost:8000/api/v1'));

  final List<String> calls = <String>[];
  Map<String, dynamic>? lastData;
  Map<String, dynamic>? lastQuery;

  Map<String, dynamic> _envelope(String method, String path) {
    calls.add('$method $path');
    if (method == 'GET' && path == '/warehouse-transfer-requests') {
      return <String, dynamic>{
        'success': true,
        'data': <Map<String, dynamic>>[_requestJson()],
      };
    }
    if (path.endsWith('/approve')) {
      return <String, dynamic>{
        'success': true,
        'data': _requestJson(
          status: 'approved',
          reviewedBy: <String, dynamic>{
            'id': 1,
            'name': 'Admin Utama',
            'username': 'admin',
          },
          reviewedAt: '2026-12-29T13:00:00.000Z',
        ),
      };
    }
    if (path.endsWith('/reject')) {
      return <String, dynamic>{
        'success': true,
        'data': _requestJson(id: 8, status: 'rejected'),
      };
    }
    return <String, dynamic>{
      'success': true,
      'data': <String, dynamic>{
        'message': 'Pengajuan dari backend.',
        'request': _requestJson(),
      },
    };
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool notifyAuthFailure = true,
  }) async {
    lastQuery = queryParameters;
    return _envelope('GET', path);
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    bool notifyAuthFailure = true,
  }) async {
    lastData = data is Map<String, dynamic> ? data : null;
    return _envelope('POST', path);
  }
}
