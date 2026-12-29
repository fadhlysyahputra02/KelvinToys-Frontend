import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_movement.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_operation.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/inventory/presentation/stock_movements_page.dart';
import 'package:kelvin_toys/features/products/data/products_repository.dart';
import 'package:kelvin_toys/features/products/domain/product.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';
import 'package:kelvin_toys/features/stock_locations/data/stock_locations_repository.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_location.dart';
import 'package:kelvin_toys/features/stock_locations/domain/stock_transfer.dart';
import 'package:kelvin_toys/features/stock_locations/presentation/admin_stock_transfer_page.dart';
import 'package:kelvin_toys/features/warehouse/data/warehouse_repository.dart';
import 'package:kelvin_toys/features/warehouse/domain/warehouse_models.dart';
import 'package:kelvin_toys/features/warehouse/presentation/warehouse_checklist_detail_page.dart';

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _adminGudangA = UserAccount(
  id: 3,
  name: 'Admin Gudang A',
  username: 'gudang_a',
  role: UserRole.warehouseAdmin,
  isActive: true,
  stockLocationId: 2,
  stockLocationName: 'A',
);

class _FakeAuthController extends AuthController {
  _FakeAuthController(this.user);

  final UserAccount user;

  @override
  AuthState build() => AuthAuthenticated(user);
}

const _store = StockLocation(
  id: 1,
  name: 'Store',
  type: StockLocationType.store,
);
const _externalA = StockLocation(
  id: 2,
  name: 'A',
  type: StockLocationType.external,
);
const _externalB = StockLocation(
  id: 3,
  name: 'B',
  type: StockLocationType.external,
);

class _FakeWarehouseRepository implements WarehouseRepository {
  final Set<String> checkedKeys = <String>{};
  int? lastCheckedLocationId;

  WarehouseChecklistItem _item(int id, String code, StockLocation location) {
    return WarehouseChecklistItem(
      id: id,
      productId: id,
      itemCode: code,
      productName: 'Barang $code',
      inputQuantity: 5,
      inputUnit: 'pcs',
      snapshotPiecesPerBox: 12,
      totalPieces: 5,
      isChecked: checkedKeys.contains('${location.id}-$id'),
      checkedBy: checkedKeys.contains('${location.id}-$id')
          ? const WarehouseActorRef(id: 3, name: 'Admin Gudang A')
          : null,
    );
  }

  WarehouseChecklistDetail _detail() {
    return WarehouseChecklistDetail(
      summary: const WarehouseChecklistSummary(
        orderId: 7,
        orderNumber: 'ORD-7',
        orderStatus: 'confirmed',
        customerName: 'Toko Pelanggan',
        status: WarehouseChecklistStatus.inProgress,
        totalItems: 3,
        checkedItems: 1,
      ),
      items: [
        _item(11, 'KT-001', _store),
        _item(11, 'KT-001', _externalA),
        _item(12, 'KT-002', _externalB),
      ],
      groups: [
        WarehouseChecklistLocationGroup(
          location: _store,
          items: [_item(11, 'KT-001', _store)],
          deductionStatus: StockDeductionStatus.pendingChecklist,
        ),
        WarehouseChecklistLocationGroup(
          location: _externalA,
          items: [_item(11, 'KT-001', _externalA)],
          deductionStatus: StockDeductionStatus.pendingChecklist,
        ),
        WarehouseChecklistLocationGroup(
          location: _externalB,
          items: [_item(12, 'KT-002', _externalB)],
          status: WarehouseChecklistStatus.completed,
          deductionStatus: StockDeductionStatus.deducted,
          completedBy: const WarehouseActorRef(id: 4, name: 'Admin Gudang B'),
        ),
      ],
    );
  }

  @override
  Future<WarehouseChecklistDetail> fetchChecklistDetail(int orderId) async =>
      _detail();

  @override
  Future<WarehouseChecklistDetail> setItemChecked({
    required int orderId,
    required int itemId,
    required bool isChecked,
    int? stockLocationId,
  }) async {
    lastCheckedLocationId = stockLocationId;
    final key = '$stockLocationId-$itemId';
    if (isChecked) {
      checkedKeys.add(key);
    } else {
      checkedKeys.remove(key);
    }
    return _detail();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStockLocationsRepository implements StockLocationsRepository {
  Map<String, dynamic>? lastTransfer;
  ApiFailure? transferFailure;

  @override
  Future<List<StockLocation>> fetchStockLocations() async =>
      const <StockLocation>[_store, _externalA, _externalB];

  @override
  Future<StockTransferResult> transferStock({
    required int productId,
    required int warehouseStockLocationId,
    required int quantityPieces,
    required String reason,
    required StockTransferDirection direction,
  }) async {
    final failure = transferFailure;
    if (failure != null) throw failure;
    lastTransfer = <String, dynamic>{
      'productId': productId,
      'warehouseStockLocationId': warehouseStockLocationId,
      'destinationStockLocationId': warehouseStockLocationId,
      'quantityPieces': quantityPieces,
      'reason': reason,
      'direction': direction,
    };
    return const StockTransferResult(
      message: 'Transfer stok berhasil dicatat.',
      transferId: 99,
    );
  }

  @override
  Future<StockTransferResult> transferStockToExternalWarehouse({
    required int productId,
    required int destinationStockLocationId,
    required int quantityPieces,
    required String reason,
  }) {
    return transferStock(
      productId: productId,
      warehouseStockLocationId: destinationStockLocationId,
      quantityPieces: quantityPieces,
      reason: reason,
      direction: StockTransferDirection.storeToWarehouse,
    );
  }

  @override
  Future<List<StockTransferRecord>> fetchStockTransfers({
    int page = 1,
    int perPage = 10,
  }) async => const <StockTransferRecord>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProductsRepository implements ProductsRepository {
  @override
  Future<ProductPageResult> fetchProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async {
    return const ProductPageResult(
      items: <Product>[
        Product(
          id: 5,
          itemCode: 'KT-001',
          name: 'Boneka',
          piecesPerBox: 12,
          sellingPricePiece: '10000',
          sellingPriceBox: '110000',
          isActive: true,
          version: 1,
          stockLocations: <ProductStockLocation>[
            ProductStockLocation(
              id: 1,
              name: 'Store',
              type: StockLocationType.store,
              quantityPieces: 10,
              physicalPieces: 10,
              availablePieces: 7,
              reservedPieces: 3,
            ),
            ProductStockLocation(
              id: 2,
              name: 'A',
              type: StockLocationType.external,
              quantityPieces: 4,
              availablePieces: 4,
            ),
          ],
          totalAvailablePieces: 11,
        ),
      ],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 100,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

StockMovement _movement({
  required int id,
  required String type,
  String code = 'KT-001',
  Map<String, dynamic> extra = const <String, dynamic>{},
}) {
  return StockMovement.fromJson(<String, dynamic>{
    'id': id,
    'product_id': 5,
    'product': <String, dynamic>{'item_code': code, 'name': 'Boneka'},
    'movement_type': type,
    'quantity_delta': -5,
    'balance_before': 10,
    'balance_after': 5,
    'actor': <String, dynamic>{'name': 'Admin Utama', 'username': 'admin'},
    'created_at': '2026-12-28T10:00:00.000Z',
    ...extra,
  });
}

class _FakeInventoryRepository implements InventoryRepository {
  String? lastMovementType;
  int? lastLocationId;
  String? lastSearch;
  String? lastDateFrom;
  String? lastDateTo;
  bool usedAdminGudangEndpoint = false;

  @override
  Future<StockMovementPageResult> fetchMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    StockReceiptType? movementType,
    StockBucket? stockBucket,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) async {
    lastMovementType = movementTypeValue;
    lastLocationId = stockLocationId;
    lastSearch = search;
    lastDateFrom = dateFrom;
    lastDateTo = dateTo;
    final items = <StockMovement>[
      _movement(
        id: 1,
        type: 'transfer_out',
        extra: const <String, dynamic>{
          'from_stock_location': <String, dynamic>{
            'id': 1,
            'name': 'Store',
            'type': 'store',
          },
          'to_stock_location': <String, dynamic>{
            'id': 2,
            'name': 'A',
            'type': 'external',
          },
          'reason': 'Stok gudang luar menipis',
          'reference_label': 'TRF-1',
        },
      ),
      _movement(
        id: 2,
        type: 'checklist_deduction',
        code: 'KT-002',
        extra: const <String, dynamic>{
          'stock_location': <String, dynamic>{
            'id': 2,
            'name': 'A',
            'type': 'external',
          },
          'order_number': 'ORD-7',
        },
      ),
    ];
    return StockMovementPageResult(
      items: items,
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 2,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<StockMovementPageResult> fetchAdminGudangMovements({
    int page = 1,
    int perPage = 25,
    int? productId,
    String? dateFrom,
    String? dateTo,
    String? movementTypeValue,
    int? stockLocationId,
    String? search,
  }) {
    usedAdminGudangEndpoint = true;
    return fetchMovements(
      page: page,
      perPage: perPage,
      productId: productId,
      dateFrom: dateFrom,
      dateTo: dateTo,
      movementTypeValue: movementTypeValue,
      stockLocationId: stockLocationId,
      search: search,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('checklist per lokasi', () {
    test('status pengurangan dan status lokasi tersinkron terparse', () {
      final summary = WarehouseChecklistSummary.fromJson(<String, dynamic>{
        'order_id': 7,
        'order_number': 'ORD-7',
        'order_status': 'confirmed',
        'customer_name_snapshot': 'Toko Pelanggan',
        'checklist': <String, dynamic>{
          'status': 'in_progress',
          'total_items': 2,
          'checked_items': 1,
        },
        'checklists': <Map<String, dynamic>>[
          <String, dynamic>{
            'location': <String, dynamic>{
              'id': 1,
              'name': 'Store',
              'type': 'store',
            },
            'status': 'pending',
            'total_items': 1,
            'checked_items': 0,
            'stock_deducted': false,
            'stock_deduction': <String, dynamic>{'stock_deducted': false},
          },
          <String, dynamic>{
            'location': <String, dynamic>{
              'id': 2,
              'name': 'A',
              'type': 'external',
            },
            'status': 'completed',
            'total_items': 1,
            'checked_items': 1,
            'stock_deducted': true,
            'stock_deducted_at': '2026-12-28T10:05:00.000Z',
            'stock_deducted_by': <String, dynamic>{
              'id': 3,
              'name': 'Admin Gudang A',
            },
            'completed_by': <String, dynamic>{
              'id': 3,
              'name': 'Admin Gudang A',
            },
          },
        ],
      });

      expect(summary.locationStatuses, hasLength(2));
      expect(
        summary.locationStatuses.first.deductionStatus,
        StockDeductionStatus.pendingChecklist,
      );
      expect(
        summary.locationStatuses.last.deductionStatus,
        StockDeductionStatus.deducted,
      );
      expect(summary.locationStatuses.last.label, contains('Admin Gudang A'));
      expect(
        summary.locationStatuses.last.label,
        contains('Stok sudah berkurang'),
      );
      expect(
        summary.locationStatuses.last.deductedBy?.displayName,
        'Admin Gudang A',
      );
      expect(summary.locationStatuses.last.deductedAt, isNotNull);
    });

    test('grup detail membaca can_mutate dan stock_deduction', () {
      final detail = WarehouseChecklistDetail.fromJson(<String, dynamic>{
        'order_id': 7,
        'order_number': 'ORD-7',
        'order_status': 'confirmed',
        'customer_name_snapshot': 'Toko Pelanggan',
        'checklist': <String, dynamic>{
          'status': 'in_progress',
          'total_items': 1,
          'checked_items': 0,
        },
        'groups': <Map<String, dynamic>>[
          <String, dynamic>{
            'location': <String, dynamic>{
              'id': 2,
              'name': 'A',
              'type': 'external',
            },
            'status': 'pending',
            'total_items': 1,
            'checked_items': 0,
            'can_mutate': false,
            'stock_deduction': <String, dynamic>{'stock_deducted': false},
            'items': <dynamic>[],
          },
        ],
      });
      expect(detail.groups.single.canCheck, isFalse);
      expect(
        detail.groups.single.deductionStatus,
        StockDeductionStatus.pendingChecklist,
      );
    });

    test('payload lama tanpa status pengurangan tidak mengklaim apa pun', () {
      expect(
        StockDeductionStatus.fromJsonFields(const <String, dynamic>{}),
        StockDeductionStatus.unknown,
      );
      expect(StockDeductionStatus.unknown.displayLabel, isNull);
    });

    Future<void> pumpDetail(
      WidgetTester tester, {
      required _FakeWarehouseRepository repository,
      required UserAccount user,
      bool adminMode = false,
    }) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            warehouseRepositoryProvider.overrideWithValue(repository),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(user),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: WarehouseChecklistDetailPage(
                orderId: 7,
                adminMode: adminMode,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin utama bisa checklist semua lokasi', (tester) async {
      final repository = _FakeWarehouseRepository();
      await pumpDetail(
        tester,
        repository: repository,
        user: _adminUser,
        adminMode: true,
      );

      expect(find.text('Stock Gudang Store'), findsOneWidget);
      expect(find.text('Stock Gudang A'), findsOneWidget);
      expect(find.text('Stock Gudang B'), findsOneWidget);
      expect(
        find.text('Menunggu checklist — stok belum berkurang'),
        findsNWidgets(2),
      );
      expect(find.text('Stok sudah berkurang'), findsOneWidget);
      // Kelompok B selesai: checkbox-nya terkunci, Store/A bisa dicentang.
      final checkboxes = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .toList();
      expect(checkboxes, hasLength(3));
      expect(checkboxes[0].onChanged, isNotNull);
      expect(checkboxes[1].onChanged, isNotNull);
      expect(checkboxes[2].onChanged, isNull);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(repository.lastCheckedLocationId, 1);
    });

    testWidgets('admin gudang hanya checklist gudang luar tugasnya', (
      tester,
    ) async {
      final repository = _FakeWarehouseRepository();
      await pumpDetail(tester, repository: repository, user: _adminGudangA);

      final checkboxes = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .toList();
      expect(checkboxes, hasLength(3));
      // Store dan gudang luar B hanya-baca, gudang luar A bisa dicentang.
      expect(checkboxes[0].onChanged, isNull);
      expect(checkboxes[1].onChanged, isNotNull);
      expect(checkboxes[2].onChanged, isNull);
      expect(find.textContaining('Hanya-baca'), findsNWidgets(2));
      expect(find.textContaining('tersinkron'), findsWidgets);

      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();
      expect(repository.lastCheckedLocationId, 2);
      expect(repository.checkedKeys, contains('2-11'));
    });
  });

  group('transfer stok dua arah store dan gudang', () {
    test('validasi qty terhadap stok tersedia store', () {
      const product = Product(
        id: 5,
        itemCode: 'KT-001',
        name: 'Boneka',
        piecesPerBox: 12,
        sellingPricePiece: '10000',
        sellingPriceBox: '110000',
        isActive: true,
        version: 1,
        stockLocations: <ProductStockLocation>[
          ProductStockLocation(
            id: 1,
            name: 'Store',
            type: StockLocationType.store,
            quantityPieces: 10,
            availablePieces: 7,
            reservedPieces: 3,
          ),
        ],
        totalAvailablePieces: 11,
      );
      expect(storeAvailablePieces(product), 7);
      expect(storePhysicalPieces(product), 10);
      expect(
        validateTransferQuantity(quantityPieces: 8, availablePieces: 7),
        contains('melebihi stok tersedia'),
      );
      expect(
        validateTransferQuantity(quantityPieces: 7, availablePieces: 7),
        isNull,
      );
      expect(
        validateTransferQuantity(quantityPieces: 0, availablePieces: 7),
        isNotNull,
      );
      expect(
        product.stockLocations.single.breakdownLabel,
        contains('fisik 10 pcs'),
      );
      expect(
        product.stockLocations.single.breakdownLabel,
        contains('reservasi 3 pcs'),
      );
    });

    testWidgets('form transfer menolak qty melebihi tersedia lalu sukses', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final locationsRepo = _FakeStockLocationsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockLocationsRepositoryProvider.overrideWithValue(locationsRepo),
            productsRepositoryProvider.overrideWithValue(
              _FakeProductsRepository(),
            ),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
          ],
          child: const MaterialApp(home: AdminStockTransferPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transfer Stok'), findsOneWidget);
      expect(find.textContaining('fisik 10 pcs'), findsOneWidget);
      expect(find.textContaining('tersedia 7 pcs'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('transfer-qty')), '8');
      await tester.enterText(
        find.byKey(const ValueKey('transfer-reason')),
        'Stok gudang luar menipis',
      );
      await tester.tap(find.byKey(const ValueKey('transfer-submit')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('melebihi stok tersedia di Store (7 pcs)'),
        findsOneWidget,
      );
      expect(locationsRepo.lastTransfer, isNull);

      await tester.enterText(find.byKey(const ValueKey('transfer-qty')), '5');
      await tester.tap(find.byKey(const ValueKey('transfer-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Transfer stok ke Gudang A?'), findsOneWidget);
      await tester.tap(find.text('Ya, transfer'));
      await tester.pumpAndSettle();

      expect(locationsRepo.lastTransfer?['productId'], 5);
      expect(locationsRepo.lastTransfer?['destinationStockLocationId'], 2);
      expect(locationsRepo.lastTransfer?['quantityPieces'], 5);
      expect(locationsRepo.lastTransfer?['reason'], 'Stok gudang luar menipis');
      expect(
        locationsRepo.lastTransfer?['direction'],
        StockTransferDirection.storeToWarehouse,
      );
    });

    test('validasi qty tarik gudang ke store terhadap stok gudang asal', () {
      const product = Product(
        id: 5,
        itemCode: 'KT-001',
        name: 'Boneka',
        piecesPerBox: 12,
        sellingPricePiece: '10000',
        sellingPriceBox: '110000',
        isActive: true,
        version: 1,
        stockLocations: <ProductStockLocation>[
          ProductStockLocation(
            id: 1,
            name: 'Store',
            type: StockLocationType.store,
            quantityPieces: 10,
            availablePieces: 7,
          ),
          ProductStockLocation(
            id: 2,
            name: 'Gudang Luar A',
            type: StockLocationType.external,
            quantityPieces: 6,
            physicalPieces: 6,
            availablePieces: 4,
            reservedPieces: 2,
          ),
        ],
        totalAvailablePieces: 11,
      );
      expect(warehouseAvailablePieces(product, warehouseStockLocationId: 2), 4);
      expect(warehousePhysicalPieces(product, warehouseStockLocationId: 2), 6);
      // Gudang lain yang belum punya baris stok barang ini: 0.
      expect(warehouseAvailablePieces(product, warehouseStockLocationId: 3), 0);
      expect(
        transferSourceAvailablePieces(
          product,
          direction: StockTransferDirection.warehouseToStore,
          warehouseStockLocationId: 2,
        ),
        4,
      );
      expect(
        transferSourceAvailablePieces(
          product,
          direction: StockTransferDirection.storeToWarehouse,
          warehouseStockLocationId: 2,
        ),
        7,
      );
      expect(
        validateTransferQuantity(
          quantityPieces: 5,
          availablePieces: 4,
          sourceLabel: 'Gudang A',
        ),
        contains('melebihi stok tersedia di Gudang A (4 pcs)'),
      );
      expect(
        validateTransferQuantity(
          quantityPieces: 4,
          availablePieces: 4,
          sourceLabel: 'Gudang A',
        ),
        isNull,
      );
      // Label lokasi transfer: Gudang [nama] tanpa kata Luar.
      expect(_externalA.transferLabel, 'Gudang A');
      expect(product.stockLocations.last.transferLabel, 'Gudang A');
      expect(_store.transferLabel, 'Store');
      expect(
        StockTransferDirection.storeToWarehouse.apiValue,
        'store_to_warehouse',
      );
      expect(
        StockTransferDirection.warehouseToStore.apiValue,
        'warehouse_to_store',
      );
    });

    Future<_FakeStockLocationsRepository> pumpTransferPage(
      WidgetTester tester, {
      Size size = const Size(1000, 1600),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final locationsRepo = _FakeStockLocationsRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockLocationsRepositoryProvider.overrideWithValue(locationsRepo),
            productsRepositoryProvider.overrideWithValue(
              _FakeProductsRepository(),
            ),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
          ],
          child: const MaterialApp(home: AdminStockTransferPage()),
        ),
      );
      await tester.pumpAndSettle();
      return locationsRepo;
    }

    testWidgets(
      'form transfer gudang ke store: asal/tujuan jelas, qty dibatasi '
      'stok gudang, direction terkirim',
      (tester) async {
        final locationsRepo = await pumpTransferPage(tester);

        // Arah awal Store ke Gudang, label gudang tanpa kata Luar.
        expect(find.text('Store ke Gudang'), findsOneWidget);
        expect(find.text('Gudang ke Store'), findsOneWidget);
        expect(find.text('Gudang Tujuan'), findsOneWidget);
        expect(find.textContaining('Gudang Luar'), findsNothing);

        await tester.tap(find.text('Gudang ke Store'));
        await tester.pumpAndSettle();

        expect(find.text('Gudang Asal'), findsOneWidget);
        expect(find.text('Lokasi Asal'), findsOneWidget);
        expect(find.text('Lokasi Tujuan'), findsOneWidget);
        expect(find.text('Gudang A'), findsWidgets);
        expect(find.text('Stok tersedia: 4 pcs'), findsOneWidget);
        expect(find.textContaining('Gudang Luar'), findsNothing);
        expect(find.text('Tarik dari Gudang A ke Store'), findsOneWidget);

        // Qty melebihi stok tersedia gudang asal ditolak di form.
        await tester.enterText(find.byKey(const ValueKey('transfer-qty')), '5');
        await tester.enterText(
          find.byKey(const ValueKey('transfer-reason')),
          'Stok Store menipis',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('transfer-submit')),
        );
        await tester.tap(find.byKey(const ValueKey('transfer-submit')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('melebihi stok tersedia di Gudang A (4 pcs)'),
          findsOneWidget,
        );
        expect(locationsRepo.lastTransfer, isNull);

        await tester.enterText(find.byKey(const ValueKey('transfer-qty')), '3');
        await tester.tap(find.byKey(const ValueKey('transfer-submit')));
        await tester.pumpAndSettle();
        expect(find.text('Tarik stok dari Gudang A ke Store?'), findsOneWidget);
        expect(find.textContaining('Dari: Gudang A'), findsOneWidget);
        expect(find.textContaining('Ke: Store'), findsOneWidget);
        await tester.tap(find.text('Ya, transfer'));
        await tester.pumpAndSettle();

        expect(locationsRepo.lastTransfer?['productId'], 5);
        expect(locationsRepo.lastTransfer?['warehouseStockLocationId'], 2);
        expect(locationsRepo.lastTransfer?['quantityPieces'], 3);
        expect(locationsRepo.lastTransfer?['reason'], 'Stok Store menipis');
        expect(
          locationsRepo.lastTransfer?['direction'],
          StockTransferDirection.warehouseToStore,
        );
      },
    );

    testWidgets('error backend transfer tampil jelas di form', (tester) async {
      final locationsRepo = await pumpTransferPage(tester);
      locationsRepo.transferFailure = const ValidationFailure(
        message: 'Qty melebihi stok tersedia di Gudang A.',
        fieldErrors: <String, List<String>>{
          'quantity_pieces': <String>['Stok tersedia Gudang A tinggal 2 pcs.'],
        },
      );

      await tester.tap(find.text('Gudang ke Store'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('transfer-qty')), '3');
      await tester.enterText(
        find.byKey(const ValueKey('transfer-reason')),
        'Stok Store menipis',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('transfer-submit')));
      await tester.tap(find.byKey(const ValueKey('transfer-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya, transfer'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Qty melebihi stok tersedia di Gudang A.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Stok tersedia Gudang A tinggal 2 pcs.'),
        findsOneWidget,
      );
      expect(locationsRepo.lastTransfer, isNull);
    });

    testWidgets('form transfer mobile sempit tidak overflow', (tester) async {
      await pumpTransferPage(tester, size: const Size(390, 1600));
      expect(find.text('Store ke Gudang'), findsOneWidget);
      expect(find.text('Gudang ke Store'), findsOneWidget);
      await tester.tap(find.text('Gudang ke Store'));
      await tester.pumpAndSettle();
      expect(find.text('Lokasi Asal'), findsOneWidget);
      expect(find.text('Lokasi Tujuan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('riwayat pergerakan stok', () {
    test('kategori dan lokasi dari-ke terparse toleran', () {
      final transfer = _movement(
        id: 1,
        type: 'transfer_out',
        extra: const <String, dynamic>{
          'from_stock_location_id': 1,
          'from_stock_location_name': 'Store',
          'from_stock_location_type': 'store',
          'destination_stock_location_id': 2,
          'destination_stock_location_name': 'A',
          'destination_stock_location_type': 'external',
          'reason': 'Stok gudang luar menipis',
          'reference_label': 'TRF-1',
        },
      );
      expect(transfer.category, StockMovementCategory.transfer);
      expect(transfer.locationLabel, 'Store → Gudang A');
      expect(transfer.referenceLabel, 'TRF-1');
      expect(transfer.reasonLabel, 'Stok gudang luar menipis');

      expect(
        _movement(id: 2, type: 'checklist_deduction').category,
        StockMovementCategory.checklistDeduction,
      );
      expect(
        _movement(id: 3, type: 'quantity_edit').category,
        StockMovementCategory.quantityEdit,
      );
      expect(
        _movement(id: 4, type: 'product_deleted').category,
        StockMovementCategory.addDelete,
      );
      expect(
        _movement(id: 5, type: 'reservation_release').category,
        StockMovementCategory.cancelRelease,
      );
      expect(
        _movement(id: 6, type: 'sales_return').category,
        StockMovementCategory.salesReturn,
      );
      expect(
        _movement(id: 7, type: 'restock').category,
        StockMovementCategory.other,
      );
    });

    test(
      'narasi transfer dua arah: admin utama tarik vs admin gudang turun',
      () {
        Map<String, dynamic> pullJson(
          String role,
          String username,
        ) => <String, dynamic>{
          'id': 21,
          'product_id': 5,
          'product': <String, dynamic>{'item_code': 'KT-001', 'name': 'Boneka'},
          'type': 'transfer',
          'movement_type': 'transfer',
          'quantity': 3,
          'quantity_delta': 0,
          'from_location': <String, dynamic>{
            'id': 2,
            'name': 'Gudang Luar A',
            'type': 'external',
          },
          'to_location': <String, dynamic>{
            'id': 1,
            'name': 'Store',
            'type': 'store',
          },
          'from_balance_before': 4,
          'from_balance_after': 1,
          'to_balance_before': 7,
          'to_balance_after': 10,
          'total_before': 11,
          'total_after': 11,
          'actor': <String, dynamic>{
            'name': username,
            'username': username,
            'role': role,
          },
          'occurred_at': '2026-12-29T12:00:00+07:00',
        };

        // Admin Utama menarik dari gudang ke Store: narasi transfer
        // biasa, label Gudang A tanpa kata Luar, sisa tiap lokasi.
        final pull = StockMovement.fromJson(pullJson('administrator', 'admin'));
        expect(pull.isReturnToStoreTransfer, isTrue);
        expect(pull.isAdminPullToStoreTransfer, isTrue);
        expect(
          pull.narrativeLabel,
          'admin memindahkan sebanyak 3 pcs dari Gudang A ke Store, '
          'sisa Gudang A 1 pcs, Store jadi 10 pcs.',
        );
        expect(pull.locationLabel, 'Gudang A → Store');
        expect(
          pull.balanceSummaryLabel,
          'Gudang A 4→1 pcs • Store 7→10 pcs • Total tetap 11 pcs',
        );

        // Admin Gudang menurunkan qty gudangnya: narasi lama tetap.
        final turun = StockMovement.fromJson(
          pullJson('admin_gudang', 'gudang_a'),
        );
        expect(turun.isAdminPullToStoreTransfer, isFalse);
        expect(
          turun.narrativeLabel,
          'gudang_a menurunkan qty Gudang A sebanyak 3 pcs dan '
          'memindahkan kembali ke Store, sisa Gudang A 1 pcs, '
          'Store jadi 10 pcs.',
        );
      },
    );

    testWidgets('filter jenis pergerakan dan lokasi menyaring daftar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final inventoryRepo = _FakeInventoryRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            inventoryRepositoryProvider.overrideWithValue(inventoryRepo),
            stockLocationsRepositoryProvider.overrideWithValue(
              _FakeStockLocationsRepository(),
            ),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(_adminUser),
            ),
          ],
          child: const MaterialApp(home: StockMovementsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('KT-001'), findsOneWidget);
      expect(find.textContaining('KT-002'), findsOneWidget);
      // Chip lokasi + baris detail Lokasi pada kartu event.
      expect(find.text('Store → Gudang A'), findsWidgets);
      expect(find.textContaining('Saldo'), findsWidgets);

      // Filter movement_type transfer: entri checklist tersaring
      // di klien walau backend mengabaikan query; baris transfer_out
      // lama tetap cocok dengan filter transfer gabungan.
      await tester.tap(find.text('Semua jenis'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transfer Stok').last);
      await tester.pumpAndSettle();
      expect(inventoryRepo.lastMovementType, 'transfer');
      expect(find.textContaining('KT-001'), findsOneWidget);
      expect(find.textContaining('KT-002'), findsNothing);

      // Filter lokasi gudang luar A tetap menampilkan transfer ke A.
      await tester.tap(find.text('Semua lokasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stock Gudang A').last);
      await tester.pumpAndSettle();
      expect(inventoryRepo.lastLocationId, 2);
      expect(find.textContaining('KT-001'), findsOneWidget);
    });
  });
}
