import 'dart:async';
import 'dart:developer' as developer;
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../data/product_import_repository.dart';
import 'product_import_file_delegate.dart';

ProductImportFileDelegate createDelegate() => const _WebImportFileDelegate();

/// Pemilih/penyimpan file web lewat DOM langsung, tanpa plugin.
///
/// Lihat alasan di [ProductImportFileDelegate]: registrant plugin web
/// hasil generate pernah tidak mendaftarkan file_picker pada bundle
/// ter-deploy, jadi jalur ini sengaja tidak bergantung padanya.
class _WebImportFileDelegate implements ProductImportFileDelegate {
  const _WebImportFileDelegate();

  @override
  Future<PickedImportFile?> pickSpreadsheet() async {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.xlsx,.csv'
      ..style.display = 'none';
    web.document.body?.appendChild(input);

    final completer = Completer<PickedImportFile?>();
    var settled = false;

    void settle(PickedImportFile? file) {
      if (settled) return;
      settled = true;
      input.remove();
      completer.complete(file);
    }

    Future<void> readPickedFile() async {
      try {
        final files = input.files;
        if (files == null || files.length == 0) {
          settle(null);
          return;
        }
        final file = files.item(0);
        if (file == null) {
          settle(null);
          return;
        }
        final buffer = await file.arrayBuffer().toDart;
        final bytes = buffer.toDart.asUint8List();
        if (bytes.isEmpty) {
          settle(null);
          return;
        }
        settle(PickedImportFile(name: file.name, bytes: bytes));
      } catch (error, stackTrace) {
        developer.log(
          'Memilih file import di web gagal: $error',
          name: 'ProductImportFileDelegate.web',
          error: error,
          stackTrace: stackTrace,
        );
        if (!settled) {
          settled = true;
          input.remove();
          completer.completeError(error, stackTrace);
        }
      }
    }

    void onChange(web.Event _) => unawaited(readPickedFile());

    void onCancel(web.Event _) => settle(null);

    input.addEventListener('change', onChange.toJS);
    input.addEventListener('cancel', onCancel.toJS);
    // Browser lama tanpa event 'cancel': bila jendela kembali fokus dan
    // tidak ada file terpilih setelah jeda singkat, anggap batal.
    web.window.addEventListener(
      'focus',
      ((web.Event _) {
        Future<void>.delayed(const Duration(seconds: 1), () {
          final files = input.files;
          if (files == null || files.length == 0) settle(null);
        });
      }).toJS,
    );

    input.click();
    return completer.future;
  }

  @override
  Future<bool> saveTemplate(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw ArgumentError('Bytes template kosong, tidak bisa diunduh.');
    }
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(
        type:
            'application/vnd.openxmlformats-officedocument.'
            'spreadsheetml.sheet',
      ),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = ApiProductImportRepository.templateFileName
      ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
    // Beri browser waktu memulai unduhan sebelum URL dicabut.
    Future<void>.delayed(
      const Duration(seconds: 5),
      () => web.URL.revokeObjectURL(url),
    );
    return true;
  }
}
