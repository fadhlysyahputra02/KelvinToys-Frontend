import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Menyimpan nilai zoom (slide) pratinjau cetak invoice di perangkat
/// ini saja, supaya ukuran pratinjau terakhir dipulihkan saat halaman
/// invoice dibuka lagi, termasuk setelah reload/hard reload browser.
///
/// Nilai zoom hanya mengubah tampilan pratinjau di layar; hasil cetak
/// fisik, PDF, dan raster Bluetooth tidak berubah. Tidak dikirim ke
/// backend dan tidak dibersihkan saat logout karena ini preferensi
/// perangkat/browser, bukan akun.
abstract interface class PdfPreviewZoomStore {
  Future<double?> readZoom();

  Future<void> saveZoom(double zoom);
}

class SecurePdfPreviewZoomStore implements PdfPreviewZoomStore {
  SecurePdfPreviewZoomStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'kelvin_toys_invoice_preview_zoom';

  final FlutterSecureStorage _storage;

  @override
  Future<double?> readZoom() async {
    final value = await _storage.read(key: _key);
    return value == null ? null : double.tryParse(value.trim());
  }

  @override
  Future<void> saveZoom(double zoom) {
    return _storage.write(key: _key, value: zoom.toString());
  }
}

final pdfPreviewZoomStoreProvider = Provider<PdfPreviewZoomStore>((ref) {
  return SecurePdfPreviewZoomStore();
});
