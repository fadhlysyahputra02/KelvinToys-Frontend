package com.kelvintoys.kelvin_toys

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * Bluetooth Classic (SPP) transport for the thermal receipt printer.
 *
 * Replaces the `print_bluetooth_thermal` plugin, which only tried a single
 * secure RFCOMM connection, swallowed every exception into a boolean, and
 * could refuse all later connects when a stale output stream was left over.
 * Many inexpensive thermal printers reject the secure (authenticated) socket
 * but accept an insecure one, so connecting here tries, in order:
 *
 *   1. secure RFCOMM (SPP UUID)
 *   2. insecure RFCOMM (SPP UUID)
 *   3. insecure RFCOMM again after a short pause
 *
 * Discovery cancellation is attempted before every attempt (active discovery
 * is a classic cause of RFCOMM connect failures), but only as best effort:
 * on Android 12+ cancelDiscovery() requires BLUETOOTH_SCAN, which this app
 * deliberately does not declare (paired devices only, never discovery), so
 * its SecurityException must never fail or misclassify the connect. Each
 * attempt has a hard timeout, failed
 * sockets are always closed, and the result carries a short diagnostic code
 * so the UI can show *why* connecting failed instead of a generic message.
 */
class PrinterBluetooth(private val context: Context) : MethodChannel.MethodCallHandler {

    private val mainHandler = Handler(Looper.getMainLooper())

    // All socket work runs on one thread so connect/disconnect/write can
    // never race each other or open two sockets at once.
    private val executor = Executors.newSingleThreadExecutor()

    private var socket: BluetoothSocket? = null
    private var outputStream: OutputStream? = null
    private var connectedAddress: String? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "bluetoothStatus" -> result.success(bluetoothStatus())
            "pairedDevices" -> runAsync(
                result,
                onError = { code -> mapOf("code" to code, "devices" to emptyList<Any>()) },
            ) { pairedDevices() }
            "connect" -> {
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.success(failure("alamat_tidak_valid", 0, null))
                } else {
                    runAsync(
                        result,
                        onError = { code -> failure(code, 0, null) },
                    ) { connect(address) }
                }
            }
            "disconnect" -> runAsync(result, onError = { false }) {
                disconnectInternal(); true
            }
            "isConnected" -> result.success(isSocketConnected())
            // Lets Dart recover which printer the native socket is bound
            // to after a hot restart or a lost saved selection, instead
            // of guessing from a boolean.
            "connectedAddress" -> result.success(
                if (isSocketConnected()) connectedAddress else null,
            )
            "writeBytes" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.success(false)
                } else {
                    runAsync(result, onError = { false }) { writeBytes(bytes) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun shutdown() {
        executor.execute { disconnectInternal() }
        executor.shutdown()
    }

    private fun <T> runAsync(
        result: MethodChannel.Result,
        onError: (String) -> T,
        block: () -> T,
    ) {
        executor.execute {
            val value = try {
                block()
            } catch (e: SecurityException) {
                onError("izin_ditolak")
            } catch (e: Exception) {
                onError("kesalahan_tidak_dikenal")
            }
            mainHandler.post { result.success(value) }
        }
    }

    private fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    /**
     * Adapter lookup through BluetoothManager first, with the deprecated
     * static lookup as fallback, remembering which path produced it. Either
     * path may throw or return null on some devices; that is reported as an
     * unknown state with its source, never as proof Bluetooth is off.
     */
    private fun adapterWithSource(): Pair<BluetoothAdapter?, String> {
        try {
            val manager =
                context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            manager?.adapter?.let { return it to "manager" }
        } catch (_: Exception) {
            // Fall through to the legacy lookup below.
        }
        val legacy = try {
            @Suppress("DEPRECATION")
            BluetoothAdapter.getDefaultAdapter()
        } catch (_: Exception) {
            null
        }
        return if (legacy != null) legacy to "legacy" else null to "none"
    }

    private fun adapter(): BluetoothAdapter? = adapterWithSource().first

    private fun stateName(state: Int): String = when (state) {
        BluetoothAdapter.STATE_OFF -> "STATE_OFF"
        BluetoothAdapter.STATE_TURNING_ON -> "STATE_TURNING_ON"
        BluetoothAdapter.STATE_ON -> "STATE_ON"
        BluetoothAdapter.STATE_TURNING_OFF -> "STATE_TURNING_OFF"
        14 -> "STATE_BLE_TURNING_ON" // hidden API value
        15 -> "STATE_BLE_ON" // hidden API
        16 -> "STATE_BLE_TURNING_OFF" // hidden API value
        else -> "STATE_$state"
    }

    /**
     * Status map: `status` is one of `menyala`, `mati`, `tidak_diketahui`,
     * `izin_ditolak`, `tidak_tersedia`; `state` is the raw adapter state
     * name and `source` which lookup found the adapter, so the UI can show
     * exactly what Android reported. Only STATE_OFF counts as off:
     * transitional states (turning on/off, BLE-only transitions) and a null
     * adapter are unknown and must not block a connect attempt. Permission
     * is checked before touching adapter APIs that need BLUETOOTH_CONNECT
     * on Android 12+. The old boolean check collapsed every one of these
     * into "Bluetooth Mati" while Bluetooth was on and paired.
     */
    private fun bluetoothStatus(): Map<String, Any?> {
        if (!hasConnectPermission()) {
            return mapOf(
                "status" to "izin_ditolak",
                "code" to "izin_ditolak",
                "operation" to "cek_izin_connect",
                "state" to null,
                "source" to null,
            )
        }
        val (adapter, source) = adapterWithSource()
        if (adapter == null) {
            return mapOf(
                "status" to "tidak_diketahui",
                "code" to "adapter_null",
                "state" to null,
                "source" to source,
            )
        }
        return try {
            val state = adapter.state
            val status = when (state) {
                BluetoothAdapter.STATE_ON, 15 -> "menyala" // 15 = STATE_BLE_ON (hidden)
                BluetoothAdapter.STATE_OFF -> "mati"
                else -> "tidak_diketahui"
            }
            mapOf(
                "status" to status,
                "code" to when (status) {
                    "menyala" -> null
                    "mati" -> "bluetooth_mati"
                    else -> "status_tidak_diketahui"
                },
                "state" to stateName(state),
                "source" to source,
            )
        } catch (_: SecurityException) {
            mapOf(
                "status" to "izin_ditolak",
                "code" to "izin_ditolak",
                "operation" to "adapter_state",
                "state" to null,
                "source" to source,
            )
        } catch (_: Exception) {
            mapOf(
                "status" to "tidak_diketahui",
                "code" to "status_tidak_diketahui",
                "state" to null,
                "source" to source,
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun pairedDevices(): Map<String, Any?> {
        if (!hasConnectPermission()) {
            return mapOf("code" to "izin_ditolak", "operation" to "cek_izin_connect", "devices" to emptyList<Any>())
        }
        val adapter = adapter()
            ?: return mapOf(
                "code" to "bluetooth_tidak_tersedia",
                "devices" to emptyList<Any>(),
            )
        return try {
            // No isEnabled gate: bonded devices are readable regardless,
            // and a wrong "off" reading must not hide the paired printer.
            val devices = adapter.bondedDevices.orEmpty().map { device ->
                mapOf(
                    "name" to (device.name ?: "Perangkat Bluetooth"),
                    "address" to device.address,
                )
            }
            mapOf("code" to "ok", "devices" to devices)
        } catch (_: SecurityException) {
            mapOf(
                "code" to "izin_ditolak",
                "operation" to "bonded_devices",
                "devices" to emptyList<Any>(),
            )
        } catch (_: Exception) {
            mapOf(
                "code" to "kesalahan_tidak_dikenal",
                "devices" to emptyList<Any>(),
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String): Map<String, Any?> {
        if (!hasConnectPermission()) return failure("izin_ditolak", 0, null, operation = "cek_izin_connect")
        val adapter = adapter() ?: return failure("bluetooth_tidak_tersedia", 0, null)
        // Deliberately no isEnabled gate here: the Dart side only calls
        // connect when the radio is on or its state is unknown, and the
        // socket attempts below report the real diagnostic code. Gating on
        // isEnabled is what blocked connecting while Bluetooth was on.

        // Already connected to this printer: keep the existing socket.
        if (isSocketConnected() && connectedAddress == address) {
            return success(attempts = 0, method = "sudah_terhubung")
        }
        // Never keep a previous (possibly half-dead) socket around; the old
        // plugin left one behind and then refused every later connect.
        disconnectInternal()

        val device = try {
            adapter.getRemoteDevice(address)
        } catch (e: SecurityException) {
            return failure("izin_ditolak", 0, null, operation = "get_remote_device")
        } catch (e: IllegalArgumentException) {
            return failure("alamat_tidak_valid", 0, null)
        }

        val bonded = try {
            device.bondState == BluetoothDevice.BOND_BONDED
        } catch (_: SecurityException) {
            return failure("izin_ditolak", 0, null, operation = "bond_state")
        }
        val plan = listOf(
            Attempt(secure = true, delayBeforeMs = 0),
            Attempt(secure = false, delayBeforeMs = 700),
            Attempt(secure = false, delayBeforeMs = 1_400),
        )

        var lastCode = "socket_ditolak"
        var lastMethod: String? = null
        var lastOperation: String? = null
        plan.forEachIndexed { index, attempt ->
            if (attempt.delayBeforeMs > 0) Thread.sleep(attempt.delayBeforeMs)
            lastMethod = if (attempt.secure) "aman" else "insecure"
            val outcome = tryConnect(adapter, device, attempt.secure)
            if (outcome.socket != null) {
                socket = outcome.socket
                outputStream = outcome.socket.outputStream
                connectedAddress = address
                return success(attempts = index + 1, method = lastMethod)
            }
            lastCode = outcome.code
            lastOperation = outcome.operation
            // A permission problem will not fix itself by retrying.
            if (lastCode == "izin_ditolak") {
                return failure(lastCode, index + 1, lastMethod, bonded, lastOperation)
            }
        }
        return failure(lastCode, plan.size, lastMethod, bonded, lastOperation)
    }

    @SuppressLint("MissingPermission")
    private fun tryConnect(
        adapter: BluetoothAdapter,
        device: BluetoothDevice,
        secure: Boolean,
    ): ConnectOutcome {
        var candidate: BluetoothSocket? = null
        var operation = "buat_socket"
        return try {
            // Active discovery slows and often breaks RFCOMM connects, so
            // cancel it best-effort. On Android 12+ cancelDiscovery()
            // requires BLUETOOTH_SCAN; this app only uses paired devices and
            // deliberately does not declare that permission, so Android
            // throws SecurityException here even when BLUETOOTH_CONNECT is
            // granted. That must not fail the connect, and must never be
            // reported as the connect permission being denied.
            try {
                adapter.cancelDiscovery()
            } catch (_: SecurityException) {
                // No BLUETOOTH_SCAN: nothing to cancel for us; continue.
            } catch (_: Exception) {
                // Best effort only; the socket attempt decides the outcome.
            }
            candidate = if (secure) {
                device.createRfcommSocketToServiceRecord(SPP_UUID)
            } else {
                device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            }
            operation = "socket_connect"
            connectWithTimeout(candidate)
            if (candidate.isConnected && candidate.outputStream != null) {
                ConnectOutcome(socket = candidate, code = "ok")
            } else {
                candidate.closeQuietly()
                ConnectOutcome(socket = null, code = "socket_tidak_terhubung")
            }
        } catch (e: SecurityException) {
            candidate?.closeQuietly()
            ConnectOutcome(socket = null, code = "izin_ditolak", operation = operation)
        } catch (e: TimeoutException) {
            candidate?.closeQuietly()
            ConnectOutcome(socket = null, code = "timeout")
        } catch (e: IOException) {
            candidate?.closeQuietly()
            ConnectOutcome(socket = null, code = classify(e))
        } catch (e: Exception) {
            candidate?.closeQuietly()
            ConnectOutcome(socket = null, code = "kesalahan_tidak_dikenal")
        }
    }

    /**
     * BluetoothSocket.connect() has no timeout parameter and can block for a
     * long time when the printer is off or out of range. Run it on a helper
     * thread and close the socket to unblock it when time runs out.
     */
    private fun connectWithTimeout(candidate: BluetoothSocket) {
        val pool = Executors.newSingleThreadExecutor()
        try {
            val future = pool.submit<Unit> { candidate.connect() }
            try {
                future.get(CONNECT_TIMEOUT_MS, TimeUnit.MILLISECONDS)
            } catch (e: TimeoutException) {
                candidate.closeQuietly()
                throw e
            } catch (e: Exception) {
                // Unwrap the exception raised by connect() itself, so a
                // SecurityException there is still classified as a
                // permission refusal instead of an unknown error.
                throw (e.cause as? IOException)
                    ?: (e.cause as? SecurityException)
                    ?: e
            }
        } finally {
            pool.shutdownNow()
        }
    }

    private fun classify(e: IOException): String {
        val message = (e.message ?: "").lowercase()
        return when {
            "refused" in message -> "socket_ditolak"
            "service discovery" in message || "sdp" in message -> "layanan_spp_tidak_ditemukan"
            "read failed" in message || "might closed" in message ||
                "socket closed" in message -> "koneksi_ditutup_printer"
            "timeout" in message || "timed out" in message -> "timeout"
            "permission" in message -> "izin_ditolak"
            else -> "socket_ditolak"
        }
    }

    private fun writeBytes(bytes: ByteArray): Boolean {
        val stream = outputStream
        if (stream == null || !isSocketConnected()) return false
        return try {
            var offset = 0
            while (offset < bytes.size) {
                val end = minOf(offset + WRITE_CHUNK_BYTES, bytes.size)
                stream.write(bytes, offset, end - offset)
                stream.flush()
                offset = end
            }
            true
        } catch (e: IOException) {
            disconnectInternal()
            false
        }
    }

    private fun isSocketConnected(): Boolean =
        socket?.isConnected == true && outputStream != null

    private fun disconnectInternal() {
        try {
            outputStream?.close()
        } catch (_: IOException) {
        }
        socket?.closeQuietly()
        outputStream = null
        socket = null
        connectedAddress = null
    }

    private fun BluetoothSocket.closeQuietly() {
        try {
            close()
        } catch (_: IOException) {
        }
    }

    private fun success(attempts: Int, method: String?): Map<String, Any?> = mapOf(
        "connected" to true,
        "code" to "ok",
        "attempts" to attempts,
        "method" to method,
    )

    private fun failure(
        code: String,
        attempts: Int,
        method: String?,
        bonded: Boolean = true,
        operation: String? = null,
    ): Map<String, Any?> = mapOf(
        "connected" to false,
        "code" to code,
        "attempts" to attempts,
        "method" to method,
        "bonded" to bonded,
        // Which Android operation was refused, so a permission failure can
        // never again be blamed on the wrong permission.
        "operation" to operation,
    )

    private data class Attempt(val secure: Boolean, val delayBeforeMs: Long)

    private class ConnectOutcome(val socket: BluetoothSocket?, val code: String, val operation: String? = null)

    companion object {
        const val CHANNEL_NAME = "kelvin_toys/printer_bluetooth"
        private val SPP_UUID: UUID =
            UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private const val CONNECT_TIMEOUT_MS = 10_000L
        private const val WRITE_CHUNK_BYTES = 2_048
    }
}
