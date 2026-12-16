import 'local_draft_storage.dart';
import 'local_draft_storage_stub.dart'
    if (dart.library.js_interop) 'local_draft_storage_web.dart'
    if (dart.library.io) 'local_draft_storage_io.dart';

LocalDraftStorage createLocalDraftStorage() => createPlatformDraftStorage();
