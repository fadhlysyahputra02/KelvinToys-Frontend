package com.kelvintoys.kelvin_toys

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var localDraftDatabase: LocalDraftDatabase? = null
    private var printerBluetooth: PrinterBluetooth? = null
    private var appUpdate: AppUpdate? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val db = localDraftDatabase ?: LocalDraftDatabase(applicationContext).also {
            localDraftDatabase = it
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LocalDraftDatabase.CHANNEL_NAME,
        ).setMethodCallHandler(db)

        val printer = printerBluetooth ?: PrinterBluetooth(applicationContext).also {
            printerBluetooth = it
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PrinterBluetooth.CHANNEL_NAME,
        ).setMethodCallHandler(printer)

        val update = appUpdate ?: AppUpdate(applicationContext).also {
            appUpdate = it
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AppUpdate.CHANNEL_NAME,
        ).setMethodCallHandler(update)

        // Android 12+ BLUETOOTH_CONNECT permission requests happen here;
        // BLUETOOTH_CONNECT permission; requesting it (and opening the app
        // settings screen after a permanent denial) happens here.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PRINTER_PERMISSION_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasBluetoothConnectPermission" ->
                    result.success(hasBluetoothConnectPermission())
                "requestBluetoothConnectPermission" ->
                    requestBluetoothConnectPermission(result)
                "openAppSettings" -> {
                    openAppSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestBluetoothConnectPermission(result: MethodChannel.Result) {
        if (hasBluetoothConnectPermission()) {
            result.success("granted")
            return
        }
        if (pendingPermissionResult != null) {
            result.success("denied")
            return
        }
        pendingPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
            BLUETOOTH_CONNECT_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != BLUETOOTH_CONNECT_REQUEST_CODE) return
        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        when {
            granted -> result.success("granted")
            // No rationale after a denial means Android will not show the
            // dialog again; the user must enable it from app settings.
            !shouldShowRequestPermissionRationale(
                Manifest.permission.BLUETOOTH_CONNECT,
            ) -> result.success("permanentlyDenied")
            else -> result.success("denied")
        }
    }

    private fun openAppSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.fromParts("package", packageName, null)
        }
        startActivity(intent)
    }

    override fun onDestroy() {
        localDraftDatabase?.shutdown()
        localDraftDatabase = null
        printerBluetooth?.shutdown()
        printerBluetooth = null
        appUpdate = null
        super.onDestroy()
    }

    companion object {
        private const val PRINTER_PERMISSION_CHANNEL =
            "kelvin_toys/printer_permission"
        private const val BLUETOOTH_CONNECT_REQUEST_CODE = 4101
    }
}
