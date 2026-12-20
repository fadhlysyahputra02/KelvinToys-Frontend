import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../data/product_import_repository.dart';
import 'product_import_file_delegate.dart';

ProductImportFileDelegate createDelegate() => const _IoImportFileDelegate();

/// Pemilih/penyimpan file Android/IO lewat plugin file_picker.
class _IoImportFileDelegate implements ProductImportFileDelegate {
  const _IoImportFileDelegate();

  @override
  Future<PickedImportFile?> pickSpreadsheet() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Pilih file Excel/CSV barang',
      type: FileType.custom,
      allowedExtensions: const <String>['xlsx', 'csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return null;
    return PickedImportFile(name: file.name, bytes: bytes);
  }

  @override
  Future<bool> saveTemplate(Uint8List bytes) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Simpan template import barang',
      fileName: ApiProductImportRepository.templateFileName,
      bytes: bytes,
    );
    return path != null;
  }
}
