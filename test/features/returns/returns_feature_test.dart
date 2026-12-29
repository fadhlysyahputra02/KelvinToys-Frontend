import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/app/app.dart';
import 'package:kelvin_toys/app/router.dart';
import 'package:kelvin_toys/core/config/app_config.dart';
import 'package:kelvin_toys/core/network/api_failure.dart';
import 'package:kelvin_toys/features/auth/data/auth_repository.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/inventory/data/inventory_repository.dart';
import 'package:kelvin_toys/features/orders/data/orders_repository.dart';
import 'package:kelvin_toys/features/orders/presentation/orders_controller.dart';
import 'package:kelvin_toys/features/orders/domain/order.dart';
import 'package:kelvin_toys/features/returns/data/returns_repository.dart';
import 'package:kelvin_toys/features/returns/domain/sales_return.dart';
import 'package:kelvin_toys/features/returns/presentation/return_create_page.dart';
import 'package:kelvin_toys/features/returns/presentation/return_detail_page.dart';
import 'package:kelvin_toys/features/returns/presentation/return_receipt_pdf_renderer.dart';
import 'package:kelvin_toys/features/returns/presentation/return_receipt_preview_page.dart';
import 'package:kelvin_toys/features/sales/data/sales_repository.dart';
import 'package:kelvin_toys/features/sales/domain/invoice.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_pdf_renderer.dart';
import 'package:kelvin_toys/features/sales/presentation/invoice_preview_page.dart';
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> deleteDraftOrder({
    required int orderId,
    required bool asAdmin,
  }) => throw UnimplementedError();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesRepo implements SalesRepository {
  _FakeSalesRepo(this.sale);

  final Sale sale;

  @override
  Future<SalePageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
  }) async {
    return SalePageResult(
      items: [sale],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<Sale> fetchSaleDetail(int saleId) async => sale;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrintDelegate implements InvoicePrintDelegate {
  int layoutCalls = 0;
  int shareCalls = 0;
  String? lastFilename;

  @override
  Future<bool> layoutPdf({
    required String filename,
    required Uint8List bytes,
  }) async {
    layoutCalls++;
    lastFilename = filename;
    return false;
  }

  @override
  Future<bool> sharePdf({
    required Uint8List bytes,
    required String filename,
  }) async {
    shareCalls++;
    lastFilename = filename;
    return true;
  }
}

class _FakeReturnsRepo implements ReturnsRepository {
  final List<String> createKeys = <String>[];
  final List<String> refundKeys = <String>[];
  final List<String> inspectKeys = <String>[];

  bool throwTimeoutOnCreate = false;
  SalesReturn? storedReturn;
  ReturnableSaleSummary? returnableSale;
  ReturnPreview? nextPreview;
  ReturnReceiptData? receiptData;

  @override
  Future<ReturnableSaleSummary> fetchSaleReturnable(int saleId) async {
    return returnableSale!;
  }

  @override
  Future<ReturnPreview> previewReturn({
    required int saleId,
    required List<Map<String, dynamic>> items,
  }) async {
    return nextPreview!;
  }

  @override
  Future<SalesReturn> createReturn({
    required int saleId,
    required String idempotencyKey,
    required String previewFingerprint,
    required String reason,
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    createKeys.add(idempotencyKey);
    if (throwTimeoutOnCreate) {
      throw const NetworkConnectionFailure(
        message: 'Koneksi timeout.',
        isTimeout: true,
      );
    }
    return storedReturn!;
  }

  @override
  Future<ReturnPageResult> fetchReturns({
    int page = 1,
    int perPage = 25,
    int? saleId,
    ReturnInspectionStatus? inspectionStatus,
    ReturnRefundStatus? refundStatus,
    String? search,
    required bool includeAdminCostFields,
  }) async {
    return ReturnPageResult(
      items: storedReturn != null ? [storedReturn!] : const [],
      pagination: const PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<SalesReturn> fetchReturnDetail(
    int returnId, {
    required bool includeAdminCostFields,
  }) async {
    return storedReturn!;
  }

  @override
  Future<SalesReturn> settleRefund({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    required String cashAmount,
    required String transferAmount,
    String? transferReference,
    String? notes,
  }) async {
    refundKeys.add(idempotencyKey);
    storedReturn = SalesReturn(
      id: storedReturn!.id,
      returnNumber: storedReturn!.returnNumber,
      saleId: storedReturn!.saleId,
      saleNumber: storedReturn!.saleNumber,
      customerName: storedReturn!.customerName,
      salesOwnerName: storedReturn!.salesOwnerName,
      processedByName: storedReturn!.processedByName,
      status: 'posted',
      inspectionStatus: storedReturn!.inspectionStatus,
      refundStatus: ReturnRefundStatus.settled,
      overallStatus:
          storedReturn!.inspectionStatus == ReturnInspectionStatus.completed
          ? ReturnOverallStatus.completed
          : ReturnOverallStatus.open,
      version: storedReturn!.version + 1,
      reason: storedReturn!.reason,
      totalReturnedPieces: storedReturn!.totalReturnedPieces,
      grossReturnTotal: storedReturn!.grossReturnTotal,
      discountAllocatedTotal: storedReturn!.discountAllocatedTotal,
      refundDue: storedReturn!.refundDue,
      refundPaid: storedReturn!.refundDue,
      refundMethod: RefundMethod.mixed,
      refundCashAmount: cashAmount,
      refundTransferAmount: transferAmount,
      refundTransferReference: transferReference,
      refundedByName: 'Admin',
      items: storedReturn!.items,
    );
    return storedReturn!;
  }

  @override
  Future<SalesReturn> inspectReturn({
    required int returnId,
    required String idempotencyKey,
    required int expectedVersion,
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    inspectKeys.add(idempotencyKey);
    final first = storedReturn!.items.first;
    final req = items.first;
    final sellableAdd = req['sellable_pieces'] as int;
    final unsellableAdd = req['unsellable_pieces'] as int;
    final newPending =
        first.pendingInspectionPieces - sellableAdd - unsellableAdd;
    final newStatus = newPending == 0
        ? ReturnInspectionStatus.completed
        : ReturnInspectionStatus.partial;

    storedReturn = SalesReturn(
      id: storedReturn!.id,
      returnNumber: storedReturn!.returnNumber,
      saleId: storedReturn!.saleId,
      saleNumber: storedReturn!.saleNumber,
      customerName: storedReturn!.customerName,
      salesOwnerName: storedReturn!.salesOwnerName,
      processedByName: storedReturn!.processedByName,
      status: 'posted',
      inspectionStatus: newStatus,
      refundStatus: storedReturn!.refundStatus,
      overallStatus:
          newStatus == ReturnInspectionStatus.completed &&
              (storedReturn!.refundStatus == ReturnRefundStatus.settled ||
                  storedReturn!.refundStatus == ReturnRefundStatus.notRequired)
          ? ReturnOverallStatus.completed
          : ReturnOverallStatus.open,
      version: storedReturn!.version + 1,
      reason: storedReturn!.reason,
      totalReturnedPieces: storedReturn!.totalReturnedPieces,
      grossReturnTotal: storedReturn!.grossReturnTotal,
      discountAllocatedTotal: storedReturn!.discountAllocatedTotal,
      refundDue: storedReturn!.refundDue,
      refundPaid: storedReturn!.refundPaid,
      refundMethod: storedReturn!.refundMethod,
      refundCashAmount: storedReturn!.refundCashAmount,
      refundTransferAmount: storedReturn!.refundTransferAmount,
      items: [
        SalesReturnItem(
          id: first.id,
          saleItemId: first.saleItemId,
          productId: first.productId,
          itemCode: first.itemCode,
          productName: first.productName,
          inputUnit: first.inputUnit,
          piecesPerBox: first.piecesPerBox,
          soldPieces: first.soldPieces,
          returnPieces: first.returnPieces,
          pendingInspectionPieces: newPending,
          sellablePieces: first.sellablePieces + sellableAdd,
          unsellablePieces: first.unsellablePieces + unsellableAdd,
          grossReturnAmount: first.grossReturnAmount,
          discountAllocated: first.discountAllocated,
          netRefundAmount: first.netRefundAmount,
          isProductActive: first.isProductActive,
        ),
      ],
    );
    return storedReturn!;
  }

  @override
  Future<ReturnReceiptData> fetchReturnReceipt(int returnId) async {
    return receiptData!;
  }
}

const _adminUser = UserAccount(
  id: 1,
  name: 'Admin Utama',
  username: 'admin1',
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

void main() {
  group('Tahap 6B Domain Parsing & Role Data Isolation', () {
    test(
      'parses box->pcs partial return preview with discount rounding and omits cost fields for sales',
      () {
        final preview = ReturnPreview.fromJson({
          'rounding_rule': 'cumulative_half_up_to_cents_with_discount_residual',
          'preview_fingerprint': 'a' * 64,
          'lines': [
            {
              'sale_item_id': 10,
              'item_code': 'BNK-01',
              'product_name': 'Boneka Panda',
              'sold_pieces': 3,
              'previously_returned_pieces': 0,
              'remaining_returnable_pieces': 3,
              'return_pieces': 1,
              'gross_return_amount': '43.33',
              'discount_allocated': '10.00',
              'net_refund_amount': '33.33',
              'unit_cost_snapshot': '20.00',
              'cost_reversal_amount': '20.00',
            },
          ],
          'totals': {
            'total_returned_pieces': 1,
            'gross_return_total': '43.33',
            'discount_allocated_total': '10.00',
            'refund_due': '33.33',
            'refund_required': true,
            'cost_reversal_total': '20.00',
          },
        });

        expect(preview.refundDue, '33.33');
        expect(preview.discountAllocatedTotal, '10.00');
        expect(preview.costReversalTotal, '20.00');

        final salesReturnJson = {
          'id': 5,
          'return_number': 'RTN-20261215-0001',
          'sale_id': 12,
          'sale_number': 'SL-20261215-0012',
          'customer_name': 'Toko Bahagia',
          'status': 'posted',
          'inspection_status': 'pending',
          'refund_status': 'pending',
          'overall_status': 'open',
          'version': 1,
          'reason': 'Penyok',
          'total_returned_pieces': 1,
          'gross_return_total': '43.33',
          'discount_allocated_total': '10.00',
          'refund_due': '33.33',
          'refund_paid': '0.00',
          'cost_reversal_total': '20.00',
          'items': [
            {
              'id': 15,
              'sale_item_id': 10,
              'product_id': 1,
              'item_code': 'BNK-01',
              'product_name': 'Boneka Panda',
              'return_pieces': 1,
              'pending_inspection_pieces': 1,
              'sellable_pieces': 0,
              'unsellable_pieces': 0,
              'gross_return_amount': '43.33',
              'discount_allocated': '10.00',
              'net_refund_amount': '33.33',
              'unit_cost_snapshot': '20.00',
              'cost_reversal_amount': '20.00',
            },
          ],
        };

        final salesView = SalesReturn.fromJson(
          salesReturnJson,
          includeAdminCostFields: false,
        );
        expect(salesView.costReversalTotal, isNull);
        expect(salesView.items.first.unitCostSnapshot, isNull);
        expect(salesView.items.first.costReversalAmount, isNull);
      },
    );
  });

  group('Tahap 6B Return Create, Refund, Inspection, & Bukti Retur', () {
    testWidgets(
      'ReturnCreatePage keeps idempotency key on timeout retry and prevents duplicate submit',
      (tester) async {
        final repo = _FakeReturnsRepo()
          ..throwTimeoutOnCreate = true
          ..returnableSale = const ReturnableSaleSummary(
            saleId: 12,
            saleNumber: 'SL-0012',
            customerName: 'Toko Jaya',
            grossSale: '130.00',
            postedReturnValue: '0.00',
            netSales: '100.00',
            refundDue: '0.00',
            refundPaid: '0.00',
            pendingRefund: '0.00',
            items: [
              ReturnableSaleItem(
                saleItemId: 10,
                productId: 1,
                itemCode: 'BNK-01',
                productName: 'Boneka Panda',
                inputUnit: 'box',
                inputQuantity: 1,
                piecesPerBox: 3,
                unitPriceSnapshot: '130.00',
                grossLineAmount: '130.00',
                discountAmount: '30.00',
                netLineAmount: '100.00',
                soldPieces: 3,
                previouslyReturnedPieces: 0,
                remainingReturnablePieces: 3,
              ),
            ],
          )
          ..nextPreview = const ReturnPreview(
            roundingRule: 'cumulative_half_up_to_cents_with_discount_residual',
            lines: [
              ReturnPreviewLine(
                saleItemId: 10,
                itemCode: 'BNK-01',
                productName: 'Boneka Panda',
                soldPieces: 3,
                previouslyReturnedPieces: 0,
                remainingReturnablePieces: 3,
                returnPieces: 1,
                grossReturnAmount: '43.33',
                discountAllocated: '10.00',
                netRefundAmount: '33.33',
              ),
            ],
            totalReturnedPieces: 1,
            grossReturnTotal: '43.33',
            discountAllocatedTotal: '10.00',
            refundDue: '33.33',
            refundRequired: true,
            previewFingerprint:
                '1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef',
          );

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            returnsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ReturnCreatePage(saleId: 12)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('1 dus (3 pcs @ 3 pcs/dus)'),
          findsOneWidget,
        );

        await tester.enterText(find.byType(TextFormField).first, '1');
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Alasan Retur *'),
          'Rusak 1 pcs',
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Total Pengembalian Uang Bersih'),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.text('Barang sudah diterima di gudang'),
        );
        await tester.tap(find.text('Barang sudah diterima di gudang'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Simpan Retur'));
        await tester.tap(find.text('Simpan Retur'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Posting Retur'));
        await tester.pumpAndSettle();

        expect(repo.createKeys.length, 1);
        expect(find.text('Periksa Status Retur'), findsOneWidget);

        // Retry identical payload -> must reuse same idempotency key
        await tester.ensureVisible(find.text('Simpan Retur'));
        await tester.tap(find.text('Simpan Retur'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Posting Retur'));
        await tester.pumpAndSettle();

        expect(repo.createKeys.length, 2);
        expect(repo.createKeys[0], repo.createKeys[1]);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    testWidgets(
      'ReturnDetailPage settles mixed refund, performs partial inspection, and blocks over-inspection',
      (tester) async {
        final repo = _FakeReturnsRepo()
          ..storedReturn = const SalesReturn(
            id: 7,
            returnNumber: 'RTN-20261215-0007',
            saleId: 12,
            saleNumber: 'SL-0012',
            customerName: 'Toko Jaya',
            salesOwnerName: 'Sales Satu',
            processedByName: 'Admin Utama',
            status: 'posted',
            inspectionStatus: ReturnInspectionStatus.pending,
            refundStatus: ReturnRefundStatus.pending,
            overallStatus: ReturnOverallStatus.open,
            version: 1,
            reason: 'Rusak kemasan',
            totalReturnedPieces: 3,
            grossReturnTotal: '50000.00',
            discountAllocatedTotal: '0.00',
            refundDue: '50000.00',
            refundPaid: '0.00',
            items: [
              SalesReturnItem(
                id: 15,
                saleItemId: 10,
                productId: 1,
                itemCode: 'BNK-01',
                productName: 'Boneka Panda',
                inputUnit: 'piece',
                piecesPerBox: 1,
                soldPieces: 5,
                returnPieces: 3,
                pendingInspectionPieces: 3,
                sellablePieces: 0,
                unsellablePieces: 0,
                grossReturnAmount: '50000.00',
                discountAllocated: '0.00',
                netRefundAmount: '50000.00',
                isProductActive: false,
              ),
            ],
          );

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            returnsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ReturnDetailPage(returnId: 7)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Retur Belum Selesai'), findsOneWidget);
        expect(
          find.textContaining('Produk Nonaktif — tetap nonaktif'),
          findsOneWidget,
        );

        // Switch to Mixed refund and enter 20000 + 30000
        await tester.tap(find.text('Campuran'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Nominal Tunai (Rp)'),
          '20000',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Nominal Transfer (Rp)'),
          '30000',
        );
        await tester.ensureVisible(find.text('Catat Pengembalian Uang'));
        await tester.tap(find.text('Catat Pengembalian Uang'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Pastikan uang sudah dikembalikan kepada pelanggan',
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.widgetWithText(FilledButton, 'Catat Pengembalian Uang'),
        );
        await tester.pumpAndSettle();

        expect(repo.refundKeys.length, 1);
        expect(find.text('Pengembalian Uang Dicatat'), findsOneWidget);
        // Inspection still pending -> overall must remain Belum Selesai
        expect(find.text('Retur Belum Selesai'), findsOneWidget);

        // Partial inspection: 2 sellable + 0 unsellable
        await tester.ensureVisible(
          find.widgetWithText(TextField, 'Layak Jual (pcs)'),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Layak Jual (pcs)'),
          '2',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Catatan Pemeriksaan Umum *'),
          'Cek fisik tahap 1',
        );
        await tester.ensureVisible(find.text('Simpan Pemeriksaan Barang'));
        await tester.tap(find.text('Simpan Pemeriksaan Barang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Simpan Pemeriksaan'));
        await tester.pumpAndSettle();

        expect(repo.inspectKeys.length, 1);
        expect(find.text('Sebagian Diperiksa'), findsOneWidget);
        expect(find.textContaining('Belum Diperiksa: 1 pcs'), findsOneWidget);

        // Over-inspection rejected
        await tester.ensureVisible(
          find.widgetWithText(TextField, 'Layak Jual (pcs)'),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Layak Jual (pcs)'),
          '5',
        );
        await tester.ensureVisible(find.text('Simpan Pemeriksaan Barang'));
        await tester.tap(find.text('Simpan Pemeriksaan Barang'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('melebihi sisa pending (1 pcs)'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    test(
      'ReturnReceiptPdfRenderer paginates 1, 10, 15, 16, 30, 31 items across 58mm, 80mm, and custom widths without cost/HPP and marks pending refund clearly',
      () async {
        final expectedCounts = <int, List<int>>{
          1: <int>[1],
          10: <int>[10],
          15: <int>[15],
          16: <int>[15, 1],
          30: <int>[15, 15],
          31: <int>[15, 15, 1],
        };

        for (final preset in ReceiptPaperPreset.values) {
          final renderer = ReturnReceiptPdfRenderer(
            config: InvoiceLayoutConfig(preset: preset, customWidthMm: 105),
          );
          for (final entry in expectedCounts.entries) {
            final count = entry.key;
            final sizedItems = List<ReturnReceiptItem>.generate(
              count,
              (i) => ReturnReceiptItem(
                lineNumber: i + 1,
                itemCode: 'K-${i + 1}',
                productName: 'Produk Retur Panjang Nomor ${i + 1}',
                returnPieces: 20,
                grossReturnAmount: '200000.00',
                discountAllocated: '10000.00',
                netRefundAmount: '190000.00',
                sellablePieces: 0,
                unsellablePieces: 0,
                pendingInspectionPieces: 20,
              ),
            );
            final sizedReceipt = ReturnReceiptData(
              documentTitle: 'Bukti Retur',
              store: const InvoiceStore(name: 'Kelvin Toys'),
              returnId: 9,
              returnNumber: 'RTN-20261215-0009',
              saleNumber: 'SL-0012',
              returnedAt: DateTime(2026, 12, 15, 11, 0),
              customerName: 'Toko Maju',
              salesOwnerName: 'Sales 1',
              processedByName: 'Admin 1',
              reason: 'Barang cacat',
              inspectionStatus: ReturnInspectionStatus.pending,
              refundStatus: count.isEven
                  ? ReturnRefundStatus.settled
                  : ReturnRefundStatus.pending,
              overallStatus: ReturnOverallStatus.open,
              items: sizedItems,
              grossReturnTotal: '320000.00',
              discountAllocatedTotal: '0.00',
              refundDue: '320000.00',
              refundPaid: count.isEven ? '320000.00' : '0.00',
              refundMethod: count.isEven ? RefundMethod.mixed : null,
              refundCashAmount: count.isEven ? '120000.00' : null,
              refundTransferAmount: count.isEven ? '200000.00' : null,
            );

            final output = await renderer.renderDetailed(sizedReceipt);
            expect(output.itemCountsPerPage, entry.value);
            expect(output.pageFormats.length, entry.value.length);
            for (final f in output.pageFormats) {
              expect(f.width, closeTo(renderer.config.pageWidthPt, 0.01));
              expect(f.height, greaterThan(40.0));
              expect(f.height, lessThan(4000.0));
            }
            if (count == 16 || count == 31) {
              expect(
                output.pageFormats.last.height,
                lessThan(output.pageFormats.first.height),
              );
            }
            final raw = latin1.decode(output.bytes);
            expect(raw, contains('%PDF-'));
            expect(raw, isNot(contains('Lunas refund')));
            expect(raw, isNot(contains('cost_reversal')));
            expect(raw, isNot(contains('HPP')));
          }
        }
      },
    );

    testWidgets(
      'Sales role does not see Retur Barang button and cannot deep-link /admin/sales/12/return',
      (tester) async {
        const sale = Sale(
          id: 12,
          saleNumber: 'SL-0012',
          orderId: 5,
          salesOwner: OrderUserSummary(
            id: 2,
            name: 'Sales Satu',
            username: 'sales1',
          ),
          finalizedBy: OrderUserSummary(
            id: 1,
            name: 'Admin Utama',
            username: 'admin1',
          ),
          customerId: null,
          customerType: OrderCustomerType.manual,
          customerNameSnapshot: 'Toko Satu',
          grossTotal: '100000.00',
          discountTotal: '0.00',
          netTotal: '100000.00',
          payment: SalePayment(
            paymentMethod: PaymentMethod.cash,
            cashApplied: '100000.00',
            transferAmount: '0.00',
            cashTendered: '100000.00',
            changeAmount: '0.00',
          ),
          items: <SaleItem>[],
        );
        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesUser)),
            salesRepositoryProvider.overrideWithValue(_FakeSalesRepo(sale)),
            ordersRepositoryProvider.overrideWithValue(_FakeOrdersRepo()),
            inventoryRepositoryProvider.overrideWithValue(_FakeInventoryRepo()),
            invoicePrintDelegateProvider.overrideWithValue(
              _FakePrintDelegate(),
            ),
            orderPollingIntervalProvider.overrideWithValue(Duration.zero),
          ],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ringkasan Retur'), findsOneWidget);

        container.read(appRouterProvider).go('/transactions/12');
        await tester.pumpAndSettle();

        expect(find.text('Retur Barang'), findsNothing);

        // Deep link to admin return creation should redirect sales away
        container.read(appRouterProvider).go('/admin/sales/12/return');
        await tester.pumpAndSettle();
        expect(find.byType(ReturnCreatePage), findsNothing);
        expect(find.byType(ReturnReceiptPreviewPage), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  });
}
