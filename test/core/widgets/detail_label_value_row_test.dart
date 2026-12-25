import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/widgets/detail_label_value_row.dart';

void main() {
  testWidgets('titik dua sejajar antarbaris rincian pembayaran', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DetailLabelValueRow(label: 'Metode', value: 'Tunai + Transfer'),
                DetailLabelValueRow(label: 'Transfer', value: 'Rp100.000'),
                DetailLabelValueRow(
                  label: 'Tunai Diterima',
                  value: 'Rp200.000',
                ),
                DetailLabelValueRow(
                  label: 'Referensi Transfer',
                  value: 'TRX-123',
                  bottomPadding: 0,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final colons = find.text(':');
    expect(colons, findsNWidgets(4));
    final lefts = <double>[
      for (var i = 0; i < 4; i++) tester.getTopLeft(colons.at(i)).dx,
    ];
    for (final left in lefts) {
      expect(left, lefts.first);
    }
    expect(tester.takeException(), isNull);
  });
}
