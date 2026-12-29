import 'dart:async';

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
import 'package:kelvin_toys/features/auth/presentation/auth_controller.dart';
import 'package:kelvin_toys/features/auth/presentation/splash_gate.dart';
import 'package:kelvin_toys/features/reports/data/reports_repository.dart';
import 'package:kelvin_toys/features/reports/domain/report_models.dart';
import 'package:kelvin_toys/features/reports/presentation/admin_reports_page.dart';
import 'package:kelvin_toys/features/returns/domain/sales_return.dart';
import 'package:kelvin_toys/features/sales/domain/sale.dart';
import 'package:kelvin_toys/features/sales_management/data/sales_management_repository.dart';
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

class _FakeSalesMgmtRepo implements SalesManagementRepository {
  @override
  Future<SalesPageResult> fetchSales({
    int page = 1,
    int perPage = 25,
    String? search,
    bool? isActive,
  }) async {
    return const SalesPageResult(
      items: [
        UserAccount(
          id: 2,
          name: 'Sales Satu',
          username: 'sales1',
          role: UserRole.sales,
          isActive: true,
        ),
      ],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 1,
        lastPage: 1,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReportsRepo implements ReportsRepository {
  Future<ReportSummaryData> Function({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  })?
  onFetchSummary;

  Future<List<ReportTrendPoint>> Function({
    String? dateFrom,
    String? dateTo,
    required ReportGrouping grouping,
    int? salesId,
  })?
  onFetchTrends;

  Future<ReportProductPageResult> Function({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page,
    int perPage,
    String sortBy,
    String sortDir,
  })?
  onFetchByProduct;

  @override
  Future<ReportSummaryData> fetchSummary({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  }) {
    return onFetchSummary!(
      dateFrom: dateFrom,
      dateTo: dateTo,
      salesId: salesId,
    );
  }

  @override
  Future<List<ReportTrendPoint>> fetchTrends({
    String? dateFrom,
    String? dateTo,
    required ReportGrouping grouping,
    int? salesId,
  }) async {
    if (onFetchTrends != null) {
      return onFetchTrends!(
        dateFrom: dateFrom,
        dateTo: dateTo,
        grouping: grouping,
        salesId: salesId,
      );
    }
    return const <ReportTrendPoint>[];
  }

  @override
  Future<List<ReportSalesBreakdownRow>> fetchBySales({
    String? dateFrom,
    String? dateTo,
    int? salesId,
  }) async => const <ReportSalesBreakdownRow>[];

  @override
  Future<ReportProductPageResult> fetchByProduct({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'net_sales',
    String sortDir = 'desc',
  }) async {
    if (onFetchByProduct != null) {
      return onFetchByProduct!(
        dateFrom: dateFrom,
        dateTo: dateTo,
        salesId: salesId,
        page: page,
        perPage: perPage,
        sortBy: sortBy,
        sortDir: sortDir,
      );
    }
    return const ReportProductPageResult(
      items: <ReportProductBreakdownRow>[],
      pagination: PaginationMeta(
        currentPage: 1,
        perPage: 25,
        total: 0,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<SalePageResult> fetchSalesDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'finalized_at',
    String sortDir = 'desc',
  }) async => const SalePageResult(
    items: <Sale>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );

  @override
  Future<ReturnPageResult> fetchReturnsDetail({
    String? dateFrom,
    String? dateTo,
    int? salesId,
    int page = 1,
    int perPage = 25,
    String sortBy = 'posted_at',
    String sortDir = 'desc',
  }) async => const ReturnPageResult(
    items: <SalesReturn>[],
    pagination: PaginationMeta(
      currentPage: 1,
      perPage: 25,
      total: 0,
      lastPage: 1,
    ),
  );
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
  group('Tahap 7A Parsing & Signed Decimal Formatting', () {
    test(
      'parses negative decimals, null margin as dash, and verified fixture without recalculation',
      () {
        expect(DecimalPrice.formatSignedIdr('-15000.00'), '-Rp 15.000');
        expect(DecimalPrice.formatSignedIdr('63000.00'), 'Rp 63.000');
        expect(DecimalPrice.isNegative('-15000.00'), isTrue);

        final fixture = ReportSummaryData.fromJson({
          'metadata': {
            'date_from': '2026-12-01',
            'date_to': '2026-12-15',
            'business_timezone': 'Asia/Jakarta',
          },
          'profit_summary': {
            'gross_sales_before_discount': '100000.00',
            'sales_discount': '10000.00',
            'sales_after_discount': '90000.00',
            'posted_return_value': '27000.00',
            'net_sales': '63000.00',
            'sales_cogs': '70000.00',
            'return_cogs_reversal': '21000.00',
            'net_cogs': '49000.00',
            'gross_profit': '14000.00',
            'gross_margin_percent': '22.22',
            'sale_count': 1,
            'return_document_count': 1,
          },
          'payment_and_refund_movements': {
            'cash_received_applied': '90000.00',
            'transfer_received': '0.00',
            'cash_refunded': '27000.00',
            'transfer_refunded': '0.00',
            'net_cash_movement': '63000.00',
            'net_transfer_movement': '0.00',
          },
        });

        expect(fixture.profitSummary.netSales, '63000.00');
        expect(fixture.profitSummary.netCogs, '49000.00');
        expect(fixture.profitSummary.grossProfit, '14000.00');
        expect(fixture.profitSummary.formattedMargin, '22,22%');

        // Margin 21.0526... -> 21,05%, and missing counts stay null (never 0)
        final missingCountsAndRounding = ReportSummaryData.fromJson({
          'metadata': {
            'date_from': '2026-12-01',
            'date_to': '2026-12-15',
            'business_timezone': 'Asia/Jakarta',
          },
          'profit_summary': {
            'gross_sales_before_discount': '100000.00',
            'sales_discount': '6000.00',
            'sales_after_discount': '94000.00',
            'posted_return_value': '18000.00',
            'net_sales': '76000.00',
            'sales_cogs': '74000.00',
            'return_cogs_reversal': '14000.00',
            'net_cogs': '60000.00',
            'gross_profit': '16000.00',
            'gross_margin_percent': '21.052631',
          },
          'payment_and_refund_movements': {
            'cash_received_applied': '74000.00',
            'transfer_received': '20000.00',
            'cash_refunded': '8000.00',
            'transfer_refunded': '10000.00',
            'net_cash_movement': '66000.00',
            'net_transfer_movement': '10000.00',
          },
        });
        expect(
          missingCountsAndRounding.profitSummary.formattedMargin,
          '21,05%',
        );
        expect(missingCountsAndRounding.profitSummary.salesCount, isNull);
        expect(missingCountsAndRounding.profitSummary.returnCount, isNull);
        expect(missingCountsAndRounding.profitSummary.pcsSold, isNull);
        expect(missingCountsAndRounding.profitSummary.pcsReturned, isNull);
        expect(missingCountsAndRounding.movements.totalNetMovement, '76000.00');

        // Wrong type on count throws InvalidResponseFormatFailure
        expect(
          () => ReportProfitSummary.fromJson({
            'net_sales': '1000.00',
            'net_cogs': '500.00',
            'gross_profit': '500.00',
            'sale_count': true,
          }),
          throwsA(isA<InvalidResponseFormatFailure>()),
        );

        // Verified contract JSON for summary & trend with sale_count + return_document_count
        final contractSummary = ReportSummaryData.fromJson({
          'metadata': {
            'date_from': '2026-12-14',
            'date_to': '2026-12-15',
            'business_timezone': 'Asia/Jakarta',
            'generated_at': '2026-12-15T16:56:00+07:00',
          },
          'profit_summary': {
            'gross_sales_before_discount': '108000.00',
            'sales_discount': '0.00',
            'sales_after_discount': '108000.00',
            'posted_return_value': '22000.00',
            'net_sales': '86000.00',
            'sales_cogs': '64000.00',
            'return_cogs_reversal': '13000.00',
            'net_cogs': '51000.00',
            'gross_profit': '35000.00',
            'gross_margin_percent': '40.70',
            'sale_count': 2,
            'return_document_count': 1,
            'pcs_sold': 10,
            'pcs_returned': 2,
          },
          'payment_and_refund_movements': {
            'cash_received_applied': '108000.00',
            'transfer_received': '0.00',
            'cash_refunded': '22000.00',
            'transfer_refunded': '0.00',
            'net_cash_movement': '86000.00',
            'net_transfer_movement': '0.00',
          },
        });
        expect(contractSummary.metadata.generatedAtBusinessDate, '2026-12-15');
        expect(contractSummary.profitSummary.salesCount, 2);
        expect(contractSummary.profitSummary.returnCount, 1);
        expect(contractSummary.profitSummary.pcsSold, 10);
        expect(contractSummary.profitSummary.pcsReturned, 2);
        expect(contractSummary.profitSummary.hasMissingCounts, isFalse);

        final contractTrend = ReportTrendPoint.fromJson({
          'period': '2026-12-14',
          'net_sales': '108000.00',
          'net_cogs': '64000.00',
          'gross_profit': '44000.00',
          'gross_margin_percent': '40.74',
          'sale_count': 2,
          'return_document_count': 0,
          'pcs_sold': 10,
          'pcs_returned': 0,
          'net_cash_movement': '108000.00',
          'net_transfer_movement': '0.00',
        });
        expect(contractTrend.salesCount, 2);
        expect(contractTrend.returnCount, 0);
        expect(contractTrend.pcsSold, 10);
        expect(contractTrend.pcsReturned, 0);

        final negativeOnlyReturn = ReportSummaryData.fromJson({
          'metadata': {
            'date_from': '2026-12-01',
            'date_to': '2026-12-15',
            'business_timezone': 'Asia/Jakarta',
          },
          'profit_summary': {
            'gross_sales_before_discount': '0.00',
            'sales_discount': '0.00',
            'sales_after_discount': '0.00',
            'posted_return_value': '27000.00',
            'net_sales': '-27000.00',
            'sales_cogs': '0.00',
            'return_cogs_reversal': '21000.00',
            'net_cogs': '-21000.00',
            'gross_profit': '-6000.00',
            'gross_margin_percent': null,
            'sales_count': 0,
            'return_count': 1,
          },
          'payment_and_refund_movements': {
            'cash_received_applied': '0.00',
            'transfer_received': '0.00',
            'cash_refunded': '27000.00',
            'transfer_refunded': '0.00',
            'net_cash_movement': '-27000.00',
            'net_transfer_movement': '0.00',
          },
        });

        expect(negativeOnlyReturn.profitSummary.formattedMargin, '—');
        expect(
          DecimalPrice.formatSignedIdr(
            negativeOnlyReturn.profitSummary.grossProfit,
          ),
          '-Rp 6.000',
        );
      },
    );
  });

  group('Tahap 7A AdminReportsPage State, Out-of-Order, Pagination & Role', () {
    testWidgets(
      'displays verified fixture, movement disclaimer, handles out-of-order responses, and paginates byProduct',
      (tester) async {
        final slowFirstCompleter = Completer<ReportSummaryData>();
        var callCount = 0;

        final repo = _FakeReportsRepo()
          ..onFetchSummary = ({dateFrom, dateTo, salesId}) {
            callCount++;
            if (callCount == 1) {
              return slowFirstCompleter.future;
            }
            return Future.value(
              const ReportSummaryData(
                metadata: ReportMetadata(
                  dateFrom: '2026-12-15',
                  dateTo: '2026-12-15',
                  businessTimezone: 'Asia/Jakarta',
                ),
                profitSummary: ReportProfitSummary(
                  grossSalesBeforeDiscount: '100000.00',
                  salesDiscount: '10000.00',
                  salesAfterDiscount: '90000.00',
                  postedReturnValue: '27000.00',
                  netSales: '63000.00',
                  salesCogs: '70000.00',
                  returnCogsReversal: '21000.00',
                  netCogs: '49000.00',
                  grossProfit: '14000.00',
                  grossMarginPercent: '22.22',
                  salesCount: 1,
                  returnCount: 1,
                ),
                movements: ReportPaymentRefundMovements(
                  cashReceivedApplied: '90000.00',
                  transferReceived: '0.00',
                  cashRefunded: '27000.00',
                  transferRefunded: '0.00',
                  netCashMovement: '63000.00',
                  netTransferMovement: '0.00',
                ),
              ),
            );
          }
          ..onFetchByProduct =
              ({
                dateFrom,
                dateTo,
                salesId,
                page = 1,
                perPage = 25,
                sortBy = 'net_sales',
                sortDir = 'desc',
              }) async {
                return ReportProductPageResult(
                  items: [
                    ReportProductBreakdownRow(
                      productId: page == 1 ? 101 : 202,
                      itemCode: page == 1 ? 'CAR-01' : 'BNK-02',
                      productName: page == 1 ? 'Mobil Hitam' : 'Boneka Baru',
                      pcsSold: 10,
                      pcsReturned: 3,
                      netPcs: 7,
                      netSales: '63000.00',
                      netCogs: '49000.00',
                      grossProfit: '14000.00',
                    ),
                  ],
                  pagination: PaginationMeta(
                    currentPage: page,
                    perPage: 25,
                    total: 2,
                    lastPage: 2,
                  ),
                );
              };

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            reportsRepositoryProvider.overrideWithValue(repo),
            salesManagementRepositoryProvider.overrideWithValue(
              _FakeSalesMgmtRepo(),
            ),
          ],
        );
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AdminReportsPage()),
          ),
        );
        await tester.pump();

        // Switch preset to Hari Ini and apply BEFORE first slow response finishes
        await tester.tap(find.text('Bulan Ini'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Hari Ini').last);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Terapkan'));
        await tester.pumpAndSettle();

        // Now complete slow stale response with different netSales -> must be ignored
        slowFirstCompleter.complete(
          const ReportSummaryData(
            metadata: ReportMetadata(
              dateFrom: '2026-12-01',
              dateTo: '2026-12-15',
              businessTimezone: 'Asia/Jakarta',
            ),
            profitSummary: ReportProfitSummary(
              grossSalesBeforeDiscount: '999999.00',
              salesDiscount: '0.00',
              salesAfterDiscount: '999999.00',
              postedReturnValue: '0.00',
              netSales: '999999.00',
              salesCogs: '0.00',
              returnCogsReversal: '0.00',
              netCogs: '999999.00',
              grossProfit: '999999.00',
              salesCount: 99,
              returnCount: 0,
            ),
            movements: ReportPaymentRefundMovements(
              cashReceivedApplied: '0.00',
              transferReceived: '0.00',
              cashRefunded: '0.00',
              transferRefunded: '0.00',
              netCashMovement: '0.00',
              netTransferMovement: '0.00',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rp 999.999'), findsNothing);
        expect(find.text('Ringkasan Utama'), findsOneWidget);
        expect(find.text('Modal Bersih Barang Terjual'), findsOneWidget);
        expect(find.text('Persentase laba kotor'), findsOneWidget);
        expect(find.text('Rp 63.000'), findsWidgets);
        expect(find.text('Rp 49.000'), findsWidgets);
        expect(find.text('Rp 14.000'), findsWidgets);
        expect(find.text('22,22%'), findsOneWidget);
        expect(find.textContaining('Bukan Saldo Kas/Bank'), findsOneWidget);
        expect(
          find.textContaining(
            'Modal mengikuti nilai saat penjualan diselesaikan.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'belum termasuk biaya operasional dan kerugian barang rusak.',
          ),
          findsOneWidget,
        );

        // Switch to Per Produk tab & paginate to page 2
        await tester.ensureVisible(find.text('Per Produk'));
        await tester.tap(find.text('Per Produk'));
        await tester.pumpAndSettle();
        expect(find.text('Mobil Hitam'), findsOneWidget);

        await tester.ensureVisible(find.text('Berikutnya'));
        await tester.tap(find.text('Berikutnya'));
        await tester.pumpAndSettle();
        expect(find.text('Boneka Baru'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    testWidgets(
      'shows error card with retry without mistaking error for empty',
      (tester) async {
        var fail = true;
        final repo = _FakeReportsRepo()
          ..onFetchSummary = ({dateFrom, dateTo, salesId}) async {
            if (fail) {
              throw const NetworkConnectionFailure(
                message: 'Koneksi ke server gagal.',
                isTimeout: false,
              );
            }
            return const ReportSummaryData(
              metadata: ReportMetadata(
                dateFrom: '2026-12-01',
                dateTo: '2026-12-15',
                businessTimezone: 'Asia/Jakarta',
              ),
              profitSummary: ReportProfitSummary(
                grossSalesBeforeDiscount: '0.00',
                salesDiscount: '0.00',
                salesAfterDiscount: '0.00',
                postedReturnValue: '0.00',
                netSales: '0.00',
                salesCogs: '0.00',
                returnCogsReversal: '0.00',
                netCogs: '0.00',
                grossProfit: '0.00',
                grossMarginPercent: null,
                salesCount: 0,
                returnCount: 0,
              ),
              movements: ReportPaymentRefundMovements(
                cashReceivedApplied: '0.00',
                transferReceived: '0.00',
                cashRefunded: '0.00',
                transferRefunded: '0.00',
                netCashMovement: '0.00',
                netTransferMovement: '0.00',
              ),
            );
          };

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            reportsRepositoryProvider.overrideWithValue(repo),
            salesManagementRepositoryProvider.overrideWithValue(
              _FakeSalesMgmtRepo(),
            ),
          ],
        );
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AdminReportsPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Koneksi ke server gagal.'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('Coba Lagi'));
        await tester.pumpAndSettle();

        expect(find.text('0 transaksi'), findsOneWidget);
        expect(find.text('0 dokumen'), findsOneWidget);
        expect(find.text('—'), findsNWidgets(3));
        expect(
          find.text('Tidak ada data pada periode dan filter yang dipilih.'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    testWidgets(
      'Sales role does not see Laporan menu and cannot deep-link /admin/reports',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_salesUser)),
            reportsRepositoryProvider.overrideWithValue(_FakeReportsRepo()),
          ],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const KelvinToysApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Laporan Penjualan & Laba Kotor'), findsNothing);

        container.read(appRouterProvider).go('/admin/reports');
        await tester.pumpAndSettle();
        expect(find.byType(AdminReportsPage), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    testWidgets(
      'displays 2 sales, 1 return, 10 pcs sold, 2 pcs returned, 21,05% margin, 76000 net movement without overflow on 360px screen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final requestedRanges = <(String?, String?)>[];
        final repo = _FakeReportsRepo()
          ..onFetchSummary = ({dateFrom, dateTo, salesId}) async {
            requestedRanges.add((dateFrom, dateTo));
            final isToday = dateFrom == '2026-12-15' && dateTo == '2026-12-15';
            return ReportSummaryData(
              metadata: ReportMetadata(
                dateFrom: isToday ? '2026-12-15' : '2026-12-01',
                dateTo: '2026-12-15',
                businessTimezone: 'Asia/Jakarta',
                generatedAtBusinessDate: '2026-12-15',
              ),
              profitSummary: const ReportProfitSummary(
                grossSalesBeforeDiscount: '100000.00',
                salesDiscount: '6000.00',
                salesAfterDiscount: '94000.00',
                postedReturnValue: '18000.00',
                netSales: '76000.00',
                salesCogs: '74000.00',
                returnCogsReversal: '14000.00',
                netCogs: '60000.00',
                grossProfit: '16000.00',
                grossMarginPercent: '21.0526',
                salesCount: 2,
                returnCount: 1,
                pcsSold: 10,
                pcsReturned: 2,
              ),
              movements: ReportPaymentRefundMovements(
                cashReceivedApplied: '74000.00',
                transferReceived: '20000.00',
                cashRefunded: '8000.00',
                transferRefunded: '10000.00',
                netCashMovement: '66000.00',
                netTransferMovement: '10000.00',
              ),
            );
          }
          ..onFetchTrends =
              ({dateFrom, dateTo, required grouping, salesId}) async {
                return const [
                  ReportTrendPoint(
                    periodLabel: '2026-12-15',
                    salesCount: 2,
                    returnCount: 1,
                    pcsSold: 10,
                    pcsReturned: 2,
                    netSales: '76000.00',
                    netCogs: '60000.00',
                    grossProfit: '16000.00',
                    grossMarginPercent: '21.0526',
                    netCashMovement: '66000.00',
                    netTransferMovement: '10000.00',
                  ),
                ];
              };

        final container = ProviderContainer(
          overrides: [
            splashDurationProvider.overrideWithValue(Duration.zero),
            appConfigProvider.overrideWithValue(
              AppConfig.fromRaw('http://localhost:8000/api/v1'),
            ),
            authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_adminUser)),
            reportsRepositoryProvider.overrideWithValue(repo),
            salesManagementRepositoryProvider.overrideWithValue(
              _FakeSalesMgmtRepo(),
            ),
          ],
        );
        await container.read(authControllerProvider.notifier).restoreSession();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AdminReportsPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2 transaksi'), findsOneWidget);
        expect(find.text('1 dokumen'), findsOneWidget);
        expect(find.text('10 pcs'), findsOneWidget);
        expect(find.text('2 pcs'), findsOneWidget);
        expect(find.text('8 pcs'), findsOneWidget);
        expect(find.text('21,05%'), findsWidgets);
        expect(find.text('Rp 76.000'), findsWidgets);
        expect(find.text('Transaksi penjualan'), findsWidgets);
        expect(find.text('Dokumen retur'), findsWidgets);
        expect(find.text('15 Desember 2026'), findsOneWidget);
        expect(
          find.textContaining(
            'Sebagian data jumlah transaksi/barang belum tersedia',
          ),
          findsNothing,
        );

        // Selecting "Hari Ini" shows pending notice while keeping loaded period banner
        await tester.tap(find.text('Bulan Ini'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hari Ini').last);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Pilihan filter berubah. Tekan Terapkan untuk memperbarui laporan.',
          ),
          findsOneWidget,
        );
        expect(find.text('Periode: 1–15 Desember 2026'), findsOneWidget);

        // Pressing "Terapkan" sends business today (2026-12-15..2026-12-15) and clears notice
        await tester.tap(find.text('Terapkan'));
        await tester.pumpAndSettle();
        expect(requestedRanges.last, ('2026-12-15', '2026-12-15'));
        expect(find.text('Periode: 15 Desember 2026'), findsOneWidget);
        expect(
          find.text(
            'Pilihan filter berubah. Tekan Terapkan untuk memperbarui laporan.',
          ),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  });
}
