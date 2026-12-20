import 'dart:typed_data';

import 'product_import_file_delegate_stub.dart'
    if (dart.library.js_interop) 'product_import_file_delegate_web.dart'
    if (dart.library.io) 'product_import_file_delegate_io.dart'
    as platform_impl;

/// File yang dipilih admin untuk diimport.
class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  int get sizeBytes => bytes.length;
}

/// Abstraksi pemilih/penyimpan file agar alur halaman dapat dites tanpa
/// plugin platform.
///
/// Di web implementasinya memakai DOM langsung (input file + unduhan
/// Blob), BUKAN plugin file_picker: bundle web yang ter-deploy pernah
/// tidak memuat implementasi web file_picker (registrant plugin hasil
/// generate tidak mendaftarkannya), sehingga pickFiles/saveFile jatuh
/// ke method channel dan selalu gagal dengan MissingPluginException.
/// Implementasi DOM sendiri selalu ikut ter-bundle karena terjangkau
/// langsung dari halaman import. Di Android/IO tetap file_picker.
abstract interface class ProductImportFileDelegate {
  Future<PickedImportFile?> pickSpreadsheet();

  /// Simpan template; mengembalikan true bila tersimpan/terunduh.
  Future<bool> saveTemplate(Uint8List bytes);
}

ProductImportFileDelegate createProductImportFileDelegate() =>
    platform_impl.createDelegate();
