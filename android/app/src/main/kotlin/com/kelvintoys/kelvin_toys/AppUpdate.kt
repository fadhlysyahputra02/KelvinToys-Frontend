package com.kelvintoys.kelvin_toys

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Native side of the in-app update feature (Android only).
 *
 * Dart checks `GET {API_BASE_URL}/app-update`, downloads the APK that
 * matches the device ABI into the app cache, and verifies its SHA-256.
 * This handler only reports what Dart cannot know (installed version,
 * `Build.SUPPORTED_ABIS`, cache directory) and hands the verified APK
 * to the Android package installer through a FileProvider URI, so the
 * user confirms the update with one tap on Install. No plugin needed.
 */
class AppUpdate(private val context: Context) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installedInfo" -> result.success(installedInfo())
            "canInstallPackages" -> result.success(canInstallPackages())
            "openInstallPermissionSettings" -> {
                openInstallPermissionSettings(result)
            }
            "installApk" -> installApk(call, result)
            else -> result.notImplemented()
        }
    }

    private fun installedInfo(): Map<String, Any?> {
        val packageInfo = context.packageManager.getPackageInfo(
            context.packageName,
            0,
        )
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            packageInfo.versionCode.toLong()
        }
        return mapOf(
            "versionCode" to versionCode,
            "versionName" to (packageInfo.versionName ?: ""),
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "cacheDirectoryPath" to context.cacheDir.absolutePath,
        )
    }

    private fun canInstallPackages(): Boolean {
        // Before Android 8 the unknown-sources toggle is global and the
        // installer itself guides the user; nothing to pre-check.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return context.packageManager.canRequestPackageInstalls()
    }

    private fun openInstallPermissionSettings(result: MethodChannel.Result) {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${context.packageName}"),
                )
            } else {
                Intent(Settings.ACTION_SECURITY_SETTINGS)
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error(
                "pengaturan_tidak_tersedia",
                "Pengaturan izin install tidak bisa dibuka. Buka " +
                    "Pengaturan Android > Aplikasi > Kelvin Toys > " +
                    "Install aplikasi tidak dikenal, lalu izinkan.",
                null,
            )
        }
    }

    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error(
                "path_kosong",
                "File pembaruan tidak ditemukan. Unduh ulang pembaruan.",
                null,
            )
            return
        }
        val apkFile = File(path)
        if (!apkFile.exists() || apkFile.length() == 0L) {
            result.error(
                "file_tidak_ditemukan",
                "File pembaruan tidak ditemukan. Unduh ulang pembaruan.",
                null,
            )
            return
        }
        if (!canInstallPackages()) {
            result.error(
                "izin_install_belum_diberikan",
                "Android belum mengizinkan Kelvin Toys memasang " +
                    "pembaruan. Aktifkan izin \"Install aplikasi tidak " +
                    "dikenal\" untuk Kelvin Toys di Pengaturan.",
                null,
            )
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                apkFile,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error(
                "installer_tidak_tersedia",
                "Installer Android tidak tersedia di perangkat ini. " +
                    "Pasang file pembaruan secara manual.",
                null,
            )
        } catch (error: IllegalArgumentException) {
            result.error(
                "file_tidak_valid",
                "File pembaruan tidak valid. Unduh ulang pembaruan.",
                null,
            )
        }
    }

    companion object {
        const val CHANNEL_NAME = "kelvin_toys/app_update"
    }
}
