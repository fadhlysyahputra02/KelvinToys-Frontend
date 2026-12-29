import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/core/utils/decimal_price.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/inventory/domain/inventory_product.dart';
import 'package:kelvin_toys/features/inventory/domain/stock_receipt.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales_management/domain/sales_page_result.dart';

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.user);

  UserAccount? user;

  @override
  Future<UserAccount?> restoreSession() async => user;

  @override
  Future<UserAccount> fetchMe() async => user!;

  @override
  Future<UserAccount> login({
    required String username,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    user = null;
  }
}

class _FakeInventoryRepo implements InventoryRepository {
  @override
  Future<InventoryProductPageResult> fetchInventoryProducts({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
    String? sortBy,
    String? sortDir,
  }) async => const InventoryProductPageResult(
    items: <InventoryProduct>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  Order order = Order(
    id: 5,
    orderNumber: 'ORD-20261214-0005',
    status: OrderStatus.confirmed,
    version: 2,
    holdRevision: 2,
    customerId: 1,
    customerType: OrderCustomerType.master,
    customerNameSnapshot: 'Toko Ceria',
    notes: null,
    totalAmount: '60000.00',
    owner: const OrderUserSummary(
      id: 2,
      name: 'Sales Satu',
      username: 'sales1',
    ),
    updatedBy: null,
    cancelledBy: null,
    lastRevisionReason: null,
    cancellationReason: null,
    confirmedAt: DateTime(2026, 12, 14, 15, 45),
    cancelledAt: null,
    createdAt: DateTime(2026, 12, 14, 15, 45),
    updatedAt: DateTime(2026, 12, 14, 15, 45),
    items: const <OrderItem>[
      OrderItem(
        id: 12,
        productId: 10,
        itemCode: 'KT-FIN-01',
        productName: 'Mainan Finalisasi',
        inputQuantity: 6,
        inputUnit: StockInputUnit.pcs,
        snapshotPiecesPerBox: 10,
        totalPieces: 6,
        unitPriceSnapshot: '10000.00',
        lineTotal: '60000.00',
        reservedPieces: 6,
      ),
    ],
  );

  @override
  Future<OrderPageResult> fetchOrders({
    int page = 1,
    int perPage = 25,
    OrderStatus? status,
    int? ownerId,
    int? customerId,
    String? search,
    String? dateFrom,
    String? dateTo,
  }) async => OrderPageResult(
    items: <Order>[order],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<Order> fetchOrderDetail(int id) async => order;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesRepo implements SalesRepository {
  bool hasUnsetCost = false;
  int previewCalls = 0;
  int submitCalls = 0;
  final List<String> submitKeys = <String>[];
  String? lastSubmittedDiscount;
  bool? lastAckBelowCost;

  Future<FinalizeSaleResult> Function({
    required String idempotencyKey,
    required bool acknowledgeBelowCost,
    required String transferAmount,
    required String cashTendered,
  })?
  onSubmit;

  Sale _makeSale({required bool includeAdminCost}) => Sale(
    id: 1,
    saleNumber: 'SL-20261214155000-XY12AB',
    orderId: 5,
    salesOwner: const OrderUserSummary(
      id: 2,
      name: 'Sales Satu',
      username: 'sales1',
    ),
    finalizedBy: const OrderUserSummary(
      id: 1,
      name: 'Admin Utama',
      username: 'admin',
    ),
    customerId: 1,
    customerType: OrderCustomerType.master,
    customerNameSnapshot: 'Toko Ceria',
    grossTotal: '60000.00',
    discountTotal: '5000.00',
    netTotal: '55000.00',
    costTotal: includeAdminCost ? '36000.00' : null,
    grossProfit: includeAdminCost ? '19000.00' : null,
    payment: SalePayment(
      paymentMethod: PaymentMethod.mixed,
      transferAmount: '15000.00',
      cashTendered: '50000.00',
      cashApplied: '40000.00',
      changeAmount: '10000.00',
      transferReference: 'BCA-REF-8821',
      paidAt: DateTime(2026, 12, 14, 15, 50),
    ),
    items: <SaleItem>[
      SaleItem(
        id: 1,
        productId: 10,
        itemCodeSnapshot: 'KT-FIN-01',
        productNameSnapshot: 'Mainan Finalisasi',
        inputQuantity: 6,
        inputUnit: StockInputUnit.pcs,
        snapshotPiecesPerBox: 10,
        totalPieces: 6,
        unitPriceSnapshot: '10000.00',
        grossLineAmount: '60000.00',
        discountAmount: '5000.00',
        netLineAmount: '55000.00',
        unitCostSnapshot: includeAdminCost ? '6000.00' : null,
        lineCostTotal: includeAdminCost ? '36000.00' : null,
        lineGrossProfit: includeAdminCost ? '19000.00' : null,
      ),
    ],
  );

  @override
  Future<FinalizePreview> previewFinalize({
    required int orderId,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
  }) async {
    previewCalls++;
    final disc = discounts.isEmpty ? '0.00' : discounts.first.discountAmount;
    final net = DecimalPrice.subtractDecimals('60000.00', disc) ?? '60000.00';
    return FinalizePreview(
      orderId: 5,
      orderNumber: 'ORD-20261214-0005',
      status: OrderStatus.confirmed,
      version: 2,
      owner: const OrderUserSummary(
        id: 2,
        name: 'Sales Satu',
        username: 'sales1',
      ),
      customerId: 1,
      customerType: OrderCustomerType.master,
      customerNameSnapshot: 'Toko Ceria',
      previewFingerprint: 'fp-abc-123',
      items: <FinalizePreviewItem>[
        FinalizePreviewItem(
          orderItemId: 12,
          productId: 10,
          itemCodeSnapshot: 'KT-FIN-01',
          productNameSnapshot: 'Mainan Finalisasi',
          inputQuantity: 6,
          inputUnit: StockInputUnit.pcs,
          snapshotPiecesPerBox: 10,
          totalPieces: 6,
          unitPriceSnapshot: '10000.00',
          grossLineAmount: '60000.00',
          discountAmount: disc,
          netLineAmount: net,
          latestCostPiece: hasUnsetCost ? null : '6000.00',
          lineCostTotal: hasUnsetCost ? null : '36000.00',
          lineGrossProfit: hasUnsetCost ? null : '19000.00',
          belowCost: DecimalPrice.compareDecimals(net, '36000.00') < 0,
        ),
      ],
      totals: FinalizePreviewTotals(
        grossTotal: '60000.00',
        discountTotal: disc,
        netTotal: net,
        costTotal: hasUnsetCost ? null : '36000.00',
        grossProfit: hasUnsetCost ? null : '19000.00',
      ),
      unsetCostItems: hasUnsetCost
          ? <Map<String, dynamic>>[
              <String, dynamic>{
                'product_id': 10,
                'item_code': 'KT-FIN-01',
                'product_name': 'Mainan Finalisasi',
              },
            ]
          : const <Map<String, dynamic>>[],
      belowCostItems: const <Map<String, dynamic>>[],
    );
  }

  @override
  Future<FinalizeSaleResult> submitFinalize({
    required int orderId,
    required String idempotencyKey,
    required int expectedVersion,
    required String previewFingerprint,
    List<FinalizeDiscountInput> discounts = const <FinalizeDiscountInput>[],
    bool acknowledgeBelowCost = false,
    required String transferAmount,
    required String cashTendered,
    String? transferReference,
    String? notes,
  }) async {
    submitCalls++;
    submitKeys.add(idempotencyKey);
    lastSubmittedDiscount = discounts.isEmpty
        ? '0.00'
        : discounts.first.discountAmount;
    lastAckBelowCost = acknowledgeBelowCost;

    if (onSubmit != null) {
      return onSubmit!(
        idempotencyKey: idempotencyKey,
        acknowledgeBelowCost: acknowledgeBelowCost,
        transferAmount: transferAmount,
        cashTendered: cashTendered,
      );
    }
    return FinalizeSaleResult(
      sale: _makeSale(includeAdminCost: true),
      idempotentReplay: false,
    );
  }

  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async => SalePageResult(
    items: <Sale>[_makeSale(includeAdminCost: false)],
    pagination: const PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 1,
      lastPage: 1,
    ),
  );

  @override
  Future<Sale> fetchSaleDetail(int saleId) async =>
      _makeSale(includeAdminCost: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin',
  role: UserRole.administrator,
  isActive: true,
);

const _salesUser = UserAccount(
  id: 2,
  name: 'Sales Satu',
  username: 'sales1',
  role: UserRole.sales,
  isActive: true,
);

Widget _buildApp({
  required AuthRepository authRepo,
  required OrdersRepository ordersRepo,
  required SalesRepository salesRepo,
}) {
  return ProviderScope(
    overrides: [
      splashDurationProvider.overrideWithValue(Duration.zero),
      appConfigProvider.overrideWithValue(
        AppConfig.fromRaw('http://localhost:8000/api/v1'),
      ),
      authRepositoryProvider.overrideWithValue(authRepo),
      ordersRepositoryProvider.overrideWithValue(ordersRepo),
      salesRepositoryProvider.overrideWithValue(salesRepo),
      inventoryRepositoryProvider.overrideWithValue(_FakeInventoryRepo()),
      orderPollingIntervalProvider.overrideWithValue(Duration.zero),
    ],
    child: const KelvinToysApp(),
  );
}

void main() {
  group('Tahap 5B Domain & Decimal Math', () {
    test(
      'DecimalPrice subtractDecimals & compareDecimals use exact BigInt math',
      () {
        expect(
          DecimalPrice.subtractDecimals('55000.00', '15000.00'),
          '40000.00',
        );
        expect(DecimalPrice.subtractDecimals('10000.00', '15000.00'), isNull);
        expect(
          DecimalPrice.compareDecimals('60000.00', '55000.00'),
          greaterThan(0),
        );
      },
    );

    test(
      'SalePageResult parses data.items and omits cost for sales response',
      () {
        final page = SalePageResult.fromJson(<String, dynamic>{
          'success': true,
          'data': <String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'sale_number': 'SL-20261214155000-XY12AB',
                'order_id': 5,
                'sales_owner': <String, dynamic>{
                  'id': 2,
                  'name': 'Sales Satu',
                  'username': 'sales1',
                },
                'finalized_by': <String, dynamic>{
                  'id': 1,
                  'name': 'Admin Utama',
                  'username': 'admin',
                },
                'customer_id': 1,
                'customer_type': 'master',
                'customer_name_snapshot': 'Toko Ceria',
                'gross_total': '60000.00',
                'discount_total': '5000.00',
                'net_total': '55000.00',
                'payment': <String, dynamic>{
                  'payment_method': 'mixed',
                  'transfer_amount': '15000.00',
                  'cash_tendered': '50000.00',
                  'cash_applied': '40000.00',
                  'change_amount': '10000.00',
                  'paid_at': '2026-12-14T15:50:00+07:00',
                },
                'finalized_at': '2026-12-14T15:50:00+07:00',
                'created_at': '2026-12-14T15:50:00+07:00',
                'items': const <dynamic>[],
              },
            ],
            'pagination': <String, dynamic>{
              'current_page': 1,
              'per_page': 25,
              'total': 1,
              'last_page': 1,
            },
          },
        });
        expect(page.items.single.costTotal, isNull);
        expect(page.items.single.grossProfit, isNull);
        expect(page.items.single.finalizedAt, isNotNull);
        expect(page.items.single.saleDate, page.items.single.finalizedAt);
      },
    );
  });

  group('Tahap 5B Finalization & Role Flows', () {
    testWidgets(
      'Admin reviews confirmed order, applies line discount (not x qty), validates mixed payment, handles below-cost ack, and opens SaleDetailPage',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var submitAttempt = 0;
        final salesRepo = _FakeSalesRepo()
          ..onSubmit =
              ({
                required String idempotencyKey,
                required bool acknowledgeBelowCost,
                required String transferAmount,
                required String cashTendered,
              }) async {
                submitAttempt++;
                if (submitAttempt == 1) {
                  throw const BelowCostConfirmationFailure(
                    message: 'Harga net di bawah modal.',
                    warnings: <BelowCostWarning>[],
                  );
                }
                return FinalizeSaleResult(
                  sale: Sale(
                    id: 1,
                    saleNumber: 'SL-20261214155000-XY12AB',
                    orderId: 5,
                    salesOwner: const OrderUserSummary(
                      id: 2,
                      name: 'Sales Satu',
                      username: 'sales1',
                    ),
                    finalizedBy: const OrderUserSummary(
                      id: 1,
                      name: 'Admin Utama',
                      username: 'admin',
                    ),
                    customerId: 1,
                    customerType: OrderCustomerType.master,
                    customerNameSnapshot: 'Toko Ceria',
                    grossTotal: '60000.00',
                    discountTotal: '5000.00',
                    netTotal: '55000.00',
                    costTotal: '36000.00',
                    grossProfit: '19000.00',
                    payment: SalePayment(
                      paymentMethod: PaymentMethod.mixed,
                      transferAmount: transferAmount,
                      cashTendered: cashTendered,
                      cashApplied: '40000.00',
                      changeAmount: '10000.00',
                      paidAt: DateTime(2026, 12, 14, 15, 50),
                    ),
                    items: const <SaleItem>[],
                  ),
                  idempotentReplay: false,
                );
              };

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepo(_adminUser),
            ordersRepo: _FakeOrdersRepo(),
            salesRepo: salesRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Semua Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ORD-20261214-0005'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Proses Pembayaran'));
        await tester.pumpAndSettle();

        // Enter line discount = 5000 (not 5000 * 6)
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Potongan total baris (Rp)'),
          '5000',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.text('Net Baris: Rp 55.000'), findsOneWidget);

        // Select Campuran (Cash + Transfer)
        await tester.ensureVisible(find.text('Campuran (Cash + Transfer)'));
        await tester.tap(find.text('Campuran (Cash + Transfer)'));
        await tester.pumpAndSettle();

        // Over-transfer validation
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nominal Transfer (Rp) *'),
          '60000',
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Nominal transfer melebihi atau sama dengan tagihan',
          ),
          findsOneWidget,
        );

        // Valid mixed payment: transfer 15000, cash tendered 50000 -> cash applied 40000, change 10000
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nominal Transfer (Rp) *'),
          '15000',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Uang Tunai Diterima (Rp) *'),
          '50000',
        );
        await tester.tap(
          find.textContaining('Saya telah memeriksa mutasi/bukti penerimaan'),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Cash Digunakan Rp 40.000 • Kembalian Rp 10.000'),
          findsOneWidget,
        );

        // Submit -> confirms -> triggers BelowCost -> ack -> retries with SAME idempotency_key
        await tester.ensureVisible(find.text('Selesaikan Penjualan'));
        await tester.tap(find.text('Selesaikan Penjualan'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Selesaikan Penjualan'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Peringatan Harga di Bawah Modal'), findsOneWidget);
        await tester.tap(find.text('Tetap Finalisasi'));
        await tester.pumpAndSettle();

        expect(salesRepo.submitCalls, 2);
        expect(salesRepo.submitKeys[0], salesRepo.submitKeys[1]);
        expect(salesRepo.lastSubmittedDiscount, '5000.00');
        expect(salesRepo.lastAckBelowCost, isTrue);

        // Navigated to SaleDetailPage (read-only, no Print/Retur buttons)
        expect(find.text('SL-20261214155000-XY12AB'), findsWidgets);
        expect(find.text('Penjualan Selesai'), findsOneWidget);
        expect(find.text('Print'), findsNothing);
        expect(find.text('Retur'), findsNothing);
      },
    );

    testWidgets(
      'Unset cost blocks finalization, and timeout reconciliation opens SaleDetailPage via GET /orders/{id}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeOrdersRepo();
        final salesRepo = _FakeSalesRepo()..hasUnsetCost = true;

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepo(_adminUser),
            ordersRepo: ordersRepo,
            salesRepo: salesRepo,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        container.read(appRouterProvider).go('/admin/orders/5/finalize');
        await tester.pumpAndSettle();

        expect(
          find.text('Modal Belum Ditetapkan — Finalisasi Diblokir'),
          findsOneWidget,
        );

        // Resolve cost, reload preview, then simulate timeout on submit -> reconcile via order
        salesRepo.hasUnsetCost = false;
        await tester.tap(find.byTooltip('Muat Ulang Preview'));
        await tester.pumpAndSettle();

        salesRepo.onSubmit =
            ({
              required String idempotencyKey,
              required bool acknowledgeBelowCost,
              required String transferAmount,
              required String cashTendered,
            }) async {
              ordersRepo.order = Order(
                id: 5,
                orderNumber: 'ORD-20261214-0005',
                status: OrderStatus.finalized,
                version: 3,
                saleId: 1,
                customerId: 1,
                customerType: OrderCustomerType.master,
                customerNameSnapshot: 'Toko Ceria',
                notes: null,
                totalAmount: '60000.00',
                owner: ordersRepo.order.owner,
                updatedBy: null,
                cancelledBy: null,
                lastRevisionReason: null,
                cancellationReason: null,
                confirmedAt: null,
                cancelledAt: null,
                createdAt: null,
                updatedAt: null,
                items: ordersRepo.order.items,
              );
              throw const NetworkConnectionFailure(
                isTimeout: true,
                message: 'Timeout',
              );
            };

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Uang Tunai Diterima (Rp) *'),
          '60000',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Selesaikan Penjualan'));
        await tester.tap(find.text('Selesaikan Penjualan'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Selesaikan Penjualan'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cek Hasil Penjualan'), findsOneWidget);
        await tester.tap(find.text('Cek Hasil Penjualan'));
        await tester.pumpAndSettle();

        expect(find.text('SL-20261214155000-XY12AB'), findsWidgets);
      },
    );

    testWidgets(
      'Sales role cannot see Proses Pembayaran, cannot deep-link /admin/orders/5/finalize, and sees no cost/profit on SaleDetailPage',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ordersRepo = _FakeOrdersRepo();
        final salesRepo = _FakeSalesRepo();

        await tester.pumpWidget(
          _buildApp(
            authRepo: _FakeAuthRepo(_salesUser),
            ordersRepo: ordersRepo,
            salesRepo: salesRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Sales cannot see Proses Pembayaran on confirmed order
        await tester.tap(find.text('Pesanan Saya'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ORD-20261214-0005'));
        await tester.pumpAndSettle();
        expect(find.text('Proses Pembayaran'), findsNothing);

        // Deep link blocked
        final container = ProviderScope.containerOf(
          tester.element(find.byType(KelvinToysApp)),
        );
        container.read(appRouterProvider).go('/admin/orders/5/finalize');
        await tester.pumpAndSettle();
        expect(find.text('Kelvin Toys — Sales'), findsOneWidget);

        // Sales opens Penjualan Saya -> SaleDetailPage without cost/HPP.
        // Riwayat menampilkan tanggal penjualan, nomor invoice pendamping.
        await tester.ensureVisible(find.text('Penjualan Saya'));
        await tester.tap(find.text('Penjualan Saya'));
        await tester.pumpAndSettle();
        expect(find.text('14 Desember 2026, 15.50'), findsOneWidget);
        expect(
          find.textContaining('No. Invoice: SL-20261214155000-XY12AB'),
          findsOneWidget,
        );
        await tester.tap(find.text('14 Desember 2026, 15.50'));
        await tester.pumpAndSettle();
        expect(find.text('14 Desember 2026, 15.50'), findsWidgets);
        expect(
          find.text('No. Invoice: SL-20261214155000-XY12AB'),
          findsOneWidget,
        );
        expect(
          find.text('Tanggal Penjualan: 14 Desember 2026, 15.50'),
          findsOneWidget,
        );
        expect(find.text('Total HPP'), findsNothing);
        expect(find.textContaining('HPP Baris'), findsNothing);
      },
    );
  });
}
