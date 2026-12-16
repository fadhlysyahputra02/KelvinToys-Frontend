package com.kelvintoys.kelvin_toys

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var localDraftDatabase: LocalDraftDatabase? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val db = localDraftDatabase ?: LocalDraftDatabase(applicationContext).also {
            localDraftDatabase = it
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LocalDraftDatabase.CHANNEL_NAME,
        ).setMethodCallHandler(db)
    }

    override fun onDestroy() {
        localDraftDatabase?.shutdown()
        localDraftDatabase = null
        super.onDestroy()
    }
}
