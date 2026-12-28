import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/theme/app_theme.dart';
import 'package:kelvin_toys/core/widgets/app_filter_widgets.dart';
import 'package:kelvin_toys/core/widgets/responsive_layout.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

void main() {
  group('AppSearchField', () {
    testWidgets('clear button empties text and reports empty query', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final changes = <String>[];

      await tester.pumpWidget(
        _wrap(
          AppSearchField(
            controller: controller,
            hintText: 'Cari barang...',
            onChanged: changes.add,
          ),
        ),
      );

      expect(find.byTooltip('Hapus pencarian'), findsNothing);

      await tester.enterText(find.byType(TextField), 'mobil');
      await tester.pump();
      expect(changes, <String>['mobil']);
      expect(find.byTooltip('Hapus pencarian'), findsOneWidget);

      await tester.tap(find.byTooltip('Hapus pencarian'));
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(changes, <String>['mobil', '']);
      expect(find.byTooltip('Hapus pencarian'), findsNothing);
    });
  });

  group('AppFilterDropdown', () {
    testWidgets('memilih opsi dari menu dropdown mengubah nilai', (
      tester,
    ) async {
      bool? selected;
      var changeCount = 0;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) {
              return AppFilterDropdown<bool?>(
                label: 'Status Barang',
                options: const [
                  AppFilterOption<bool?>(value: null, label: 'Semua'),
                  AppFilterOption<bool?>(value: true, label: 'Aktif'),
                  AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                ],
                value: selected,
                onChanged: (value) {
                  changeCount++;
                  setState(() => selected = value);
                },
              );
            },
          ),
        ),
      );

      expect(find.text('Status Barang'), findsOneWidget);
      expect(find.text('Semua'), findsOneWidget);
      // Pilihan lain belum tampil sebelum menu dibuka (bukan chips geser).
      expect(find.text('Nonaktif'), findsNothing);

      await tester.tap(find.byType(DropdownButtonFormField<bool?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nonaktif').last);
      await tester.pumpAndSettle();

      expect(selected, isFalse);
      expect(changeCount, 1);
      expect(find.text('Nonaktif'), findsOneWidget);
    });

    testWidgets('label pilihan panjang tidak overflow di lebar sempit', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: AppFilterDropdown<String?>(
              label: 'Status Pengembalian Uang',
              options: const [
                AppFilterOption<String?>(value: null, label: 'Semua Status'),
                AppFilterOption<String?>(
                  value: 'pending',
                  label: 'Menunggu Pengembalian Uang',
                ),
                AppFilterOption<String?>(
                  value: 'not_required',
                  label: 'Tidak Perlu Pengembalian Uang',
                ),
              ],
              value: 'pending',
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Menunggu Pengembalian Uang'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      expect(find.text('Tidak Perlu Pengembalian Uang'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AppSearchableDropdown', () {
    Widget picker({required ValueChanged<int?> onChanged, int? value = 1}) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AppSearchableDropdown<int>(
            label: 'Barang',
            value: value,
            searchHint: 'Cari kode atau nama barang',
            emptyMessage: 'Barang tidak ditemukan. Coba kata kunci lain.',
            options: const [
              AppFilterOption<int>(value: 1, label: 'OCT-2000 — BLOCK 120PCS'),
              AppFilterOption<int>(value: 2, label: 'OCT-123 — MOBIL REMOTE'),
              AppFilterOption<int>(value: 3, label: 'KT-9 — BONEKA BERUANG'),
            ],
            onChanged: (next) {
              onChanged(next);
              setState(() => value = next);
            },
          );
        },
      );
    }

    testWidgets('filter berdasarkan kode menyisakan barang cocok saja', (
      tester,
    ) async {
      int? selected = 1;
      await tester.pumpWidget(_wrap(picker(onChanged: (v) => selected = v)));

      await tester.enterText(find.byType(TextField), 'oct-123');
      await tester.pump();

      expect(find.text('OCT-123 — MOBIL REMOTE'), findsOneWidget);
      expect(find.text('1 barang cocok'), findsOneWidget);
      expect(selected, 2);
    });

    testWidgets('filter berdasarkan nama lalu memilih hasil dari menu', (
      tester,
    ) async {
      int? selected = 1;
      await tester.pumpWidget(_wrap(picker(onChanged: (v) => selected = v)));

      await tester.enterText(find.byType(TextField), 'boneka');
      await tester.pump();
      expect(find.text('KT-9 — BONEKA BERUANG'), findsOneWidget);
      expect(selected, 3);

      await tester.enterText(find.byType(TextField), 'oct');
      await tester.pump();
      expect(find.text('2 barang cocok'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OCT-2000 — BLOCK 120PCS').last);
      await tester.pumpAndSettle();
      expect(selected, 1);
    });

    testWidgets('kata kunci tanpa hasil menampilkan pesan tidak ditemukan', (
      tester,
    ) async {
      int? selected = 1;
      await tester.pumpWidget(_wrap(picker(onChanged: (v) => selected = v)));

      await tester.enterText(find.byType(TextField), 'tidakada');
      await tester.pump();

      expect(
        find.text('Barang tidak ditemukan. Coba kata kunci lain.'),
        findsOneWidget,
      );
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);
      expect(selected, isNull);
    });
  });

  group('AppEmptyState', () {
    testWidgets('shows icon, title, and message', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const AppEmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'Belum ada barang yang sesuai pencarian.',
            message: 'Coba ubah kata kunci pencarian atau filter status.',
          ),
        ),
      );

      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
      expect(
        find.text('Belum ada barang yang sesuai pencarian.'),
        findsOneWidget,
      );
      expect(
        find.text('Coba ubah kata kunci pencarian atau filter status.'),
        findsOneWidget,
      );
    });
  });

  group('PageHeader', () {
    testWidgets('soft circular back button triggers onBack', (tester) async {
      var backTaps = 0;

      await tester.pumpWidget(
        _wrap(
          PageHeader(
            title: 'Semua Pesanan',
            subtitle: 'Pantau dan kelola pesanan pelanggan.',
            onBack: () => backTaps++,
            backTooltip: 'Kembali ke Beranda',
          ),
        ),
      );

      expect(find.text('Semua Pesanan'), findsOneWidget);
      expect(find.text('Pantau dan kelola pesanan pelanggan.'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
      expect(find.byTooltip('Kembali ke Beranda'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump();

      expect(backTaps, 1);
    });

    testWidgets('wide layout keeps all actions on one row at right edge', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          PageHeader(
            title: 'Barang & Stok',
            subtitle: 'Stok, harga, dan status barang dalam satu daftar.',
            onBack: () {},
            actions: [
              FilledButton.tonal(
                onPressed: () {},
                child: const Text('Penerimaan'),
              ),
              FilledButton.tonal(
                onPressed: () {},
                child: const Text('Pergerakan'),
              ),
              FilledButton.tonal(
                onPressed: () {},
                child: const Text('Import Excel'),
              ),
              FilledButton(
                onPressed: () {},
                child: const Text('Tambah Barang'),
              ),
            ],
          ),
        ),
      );
      final tops = [
        for (final label in [
          'Penerimaan',
          'Pergerakan',
          'Import Excel',
          'Tambah Barang',
        ])
          tester.getTopLeft(find.text(label)).dy,
      ];
      expect(tops.toSet(), hasLength(1));
      // Primary action ends at the content right edge (16px page padding).
      expect(
        tester.getBottomRight(find.text('Tambah Barang')).dx,
        greaterThan(1300),
      );
    });
  });

  group('AppFilterBar', () {
    testWidgets('stacks search above filters on compact widths', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 360,
            child: AppFilterBar(
              search: AppSearchField(
                controller: controller,
                hintText: 'Cari...',
              ),
              filters: [
                AppFilterDropdown<bool?>(
                  label: 'Status',
                  options: const [
                    AppFilterOption<bool?>(value: null, label: 'Semua'),
                    AppFilterOption<bool?>(value: true, label: 'Aktif'),
                  ],
                  value: null,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      );

      final searchTop = tester.getTopLeft(find.byType(TextField)).dy;
      final chipTop = tester.getTopLeft(find.text('Semua')).dy;
      expect(chipTop, greaterThan(searchTop));
      expect(tester.takeException(), isNull);
    });
  });
}
