package com.kelvintoys.kelvin_toys

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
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
 * Discovery is cancelled before every attempt (active discovery is a classic
 * cause of RFCOMM connect failures), each attempt has a hard timeout, failed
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
            "bluetoothEnabled" -> result.success(adapter()?.isEnabled == true)
            "pairedDevices" -> runAsync(result) { pairedDevices() }
            "connect" -> {
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.success(failure("alamat_tidak_valid", 0, null))
                } else {
                    runAsync(result) { connect(address) }
                }
            }
            "disconnect" -> runAsync(result) { disconnectInternal(); true }
            "isConnected" -> result.success(isSocketConnected())
            "writeBytes" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.success(false)
                } else {
                    runAsync(result) { writeBytes(bytes) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun shutdown() {
        executor.execute { disconnectInternal() }
        executor.shutdown()
    }

    private fun <T> runAsync(result: MethodChannel.Result, block: () -> T) {
        executor.execute {
            val value = try {
                block()
            } catch (e: SecurityException) {
                @Suppress("UNCHECKED_CAST")
                failure("izin_ditolak", 0, null) as T
            } catch (e: Exception) {
                @Suppress("UNCHECKED_CAST")
                failure("kesalahan_tidak_dikenal", 0, null) as T
            }
            mainHandler.post { result.success(value) }
        }
    }

    private fun adapter(): BluetoothAdapter? {
        val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter ?: @Suppress("DEPRECATION") BluetoothAdapter.getDefaultAdapter()
    }

    @SuppressLint("MissingPermission")
    private fun pairedDevices(): List<Map<String, String>> {
        val adapter = adapter() ?: return emptyList()
        if (!adapter.isEnabled) return emptyList()
        return adapter.bondedDevices.orEmpty().map { device ->
            mapOf(
                "name" to (device.name ?: "Perangkat Bluetooth"),
                "address" to device.address,
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String): Map<String, Any?> {
        val adapter = adapter() ?: return failure("bluetooth_tidak_tersedia", 0, null)
        if (!adapter.isEnabled) return failure("bluetooth_mati", 0, null)

        // Already connected to this printer: keep the existing socket.
        if (isSocketConnected() && connectedAddress == address) {
            return success(attempts = 0, method = "sudah_terhubung")
        }
        // Never keep a previous (possibly half-dead) socket around; the old
        // plugin left one behind and then refused every later connect.
        disconnectInternal()

        val device = try {
            adapter.getRemoteDevice(address)
        } catch (e: IllegalArgumentException) {
            return failure("alamat_tidak_valid", 0, null)
        }

        val bonded = device.bondState == BluetoothDevice.BOND_BONDED
        val plan = listOf(
            Attempt(secure = true, delayBeforeMs = 0),
            Attempt(secure = false, delayBeforeMs = 700),
            Attempt(secure = false, delayBeforeMs = 1_400),
        )

        var lastCode = "socket_ditolak"
        var lastMethod: String? = null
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
            // A permission problem will not fix itself by retrying.
            if (lastCode == "izin_ditolak") {
                return failure(lastCode, index + 1, lastMethod, bonded)
            }
        }
        return failure(lastCode, plan.size, lastMethod, bonded)
    }

    @SuppressLint("MissingPermission")
    private fun tryConnect(
        adapter: BluetoothAdapter,
        device: BluetoothDevice,
        secure: Boolean,
    ): ConnectOutcome {
        var candidate: BluetoothSocket? = null
        return try {
            // Active discovery slows and often breaks RFCOMM connects.
            adapter.cancelDiscovery()
            candidate = if (secure) {
                device.createRfcommSocketToServiceRecord(SPP_UUID)
            } else {
                device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            }
            connectWithTimeout(candidate)
            if (candidate.isConnected && candidate.outputStream != null) {
                ConnectOutcome(socket = candidate, code = "ok")
            } else {
                candidate.closeQuietly()
                ConnectOutcome(socket = null, code = "socket_tidak_terhubung")
            }
        } catch (e: SecurityException) {
            candidate?.closeQuietly()
            ConnectOutcome(socket = null, code = "izin_ditolak")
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
                // Unwrap the IOException raised by connect() itself.
                throw (e.cause as? IOException) ?: e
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
    ): Map<String, Any?> = mapOf(
        "connected" to false,
        "code" to code,
        "attempts" to attempts,
        "method" to method,
        "bonded" to bonded,
    )

    private data class Attempt(val secure: Boolean, val delayBeforeMs: Long)

    private class ConnectOutcome(val socket: BluetoothSocket?, val code: String)

    companion object {
        const val CHANNEL_NAME = "kelvin_toys/printer_bluetooth"
        private val SPP_UUID: UUID =
            UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private const val CONNECT_TIMEOUT_MS = 10_000L
        private const val WRITE_CHUNK_BYTES = 2_048
    }
}
