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

  group('AppFilterChips', () {
    testWidgets('tapping a pill selects that option', (tester) async {
      bool? selected;
      var tapCount = 0;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) {
              return AppFilterChips<bool?>(
                options: const [
                  AppFilterOption<bool?>(value: null, label: 'Semua'),
                  AppFilterOption<bool?>(value: true, label: 'Aktif'),
                  AppFilterOption<bool?>(value: false, label: 'Nonaktif'),
                ],
                selected: selected,
                onSelected: (value) {
                  tapCount++;
                  setState(() => selected = value);
                },
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Nonaktif'));
      await tester.pumpAndSettle();

      expect(selected, isFalse);
      expect(tapCount, 1);
      // No checkmark icon is rendered for the selected pill.
      expect(find.byIcon(Icons.check), findsNothing);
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
                AppFilterChips<bool?>(
                  options: const [
                    AppFilterOption<bool?>(value: null, label: 'Semua'),
                    AppFilterOption<bool?>(value: true, label: 'Aktif'),
                  ],
                  selected: null,
                  onSelected: (_) {},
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
