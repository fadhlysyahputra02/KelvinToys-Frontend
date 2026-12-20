import 'dart:typed_data';

import 'product_import_file_delegate.dart';

ProductImportFileDelegate createDelegate() => const _StubImportFileDelegate();

class _StubImportFileDelegate implements ProductImportFileDelegate {
  const _StubImportFileDelegate();

  @override
  Future<PickedImportFile?> pickSpreadsheet() {
    throw UnsupportedError('Memilih file tidak didukung di platform ini.');
  }

  @override
  Future<bool> saveTemplate(Uint8List bytes) {
    throw UnsupportedError('Menyimpan file tidak didukung di platform ini.');
  }
}
