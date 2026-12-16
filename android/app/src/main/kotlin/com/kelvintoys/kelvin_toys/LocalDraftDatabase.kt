package com.kelvintoys.kelvin_toys

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteFullException
import android.database.sqlite.SQLiteOpenHelper
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class RevisionConflictException(message: String) : IllegalStateException(message)

/**
 * Android Keystore (AES-256-GCM) + SQLite local draft storage.
 *
 * The encryption key is generated and held inside AndroidKeyStore hardware/OS
 * keystore and is never written in plaintext beside the SQLite database file.
 */
class LocalDraftDatabase(context: Context) :
    SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION),
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "kelvin_toys/local_draft_db"
        private const val DB_NAME = "kelvin_toys_drafts.db"
        private const val DB_VERSION = 1
        private const val TABLE_NAME = "draft_records"
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEY_ALIAS = "kelvin_toys_draft_master_key_v1"
        private const val CIPHER_TRANSFORM = "AES/GCM/NoPadding"
        private const val GCM_IV_BYTES = 12
        private const val GCM_TAG_BITS = 128
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS $TABLE_NAME (
                record_key TEXT PRIMARY KEY,
                env_namespace TEXT NOT NULL,
                user_id INTEGER NOT NULL,
                local_revision INTEGER NOT NULL,
                tab_instance_id TEXT NOT NULL,
                expires_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL,
                payload_cipher TEXT NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_drafts_env_user ON $TABLE_NAME (env_namespace, user_id)"
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_drafts_expiry ON $TABLE_NAME (expires_at_ms)"
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // Future SQLite migrations go here without breaking stored rows.
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            try {
                when (call.method) {
                    "init" -> {
                        getOrCreateSecretKey()
                        writableDatabase
                        postSuccess(result, null)
                    }
                    "putRecord" -> {
                        val recordKey = call.argument<String>("record_key")
                            ?: throw IllegalArgumentException("Missing record_key")
                        val envNamespace = call.argument<String>("env_namespace")
                            ?: throw IllegalArgumentException("Missing env_namespace")
                        val userId = (call.argument<Number>("user_id")
                            ?: throw IllegalArgumentException("Missing user_id")).toLong()
                        val localRevision = (call.argument<Number>("local_revision")
                            ?: throw IllegalArgumentException("Missing local_revision")).toLong()
                        val tabInstanceId = call.argument<String>("tab_instance_id") ?: "android"
                        val expiresAtMs = (call.argument<Number>("expires_at_ms")
                            ?: throw IllegalArgumentException("Missing expires_at_ms")).toLong()
                        val updatedAtMs = (call.argument<Number>("updated_at_ms")
                            ?: throw IllegalArgumentException("Missing updated_at_ms")).toLong()
                        val expectedStoredRevision =
                            call.argument<Number>("expected_stored_revision")?.toLong()
                        val payloadJson = call.argument<String>("payload_json")
                            ?: throw IllegalArgumentException("Missing payload_json")

                        putRecordInternal(
                            recordKey = recordKey,
                            envNamespace = envNamespace,
                            userId = userId,
                            localRevision = localRevision,
                            tabInstanceId = tabInstanceId,
                            expiresAtMs = expiresAtMs,
                            updatedAtMs = updatedAtMs,
                            expectedStoredRevision = expectedStoredRevision,
                            payloadJson = payloadJson,
                        )
                        postSuccess(result, null)
                    }
                    "getRecord" -> {
                        val recordKey = call.argument<String>("record_key")
                            ?: throw IllegalArgumentException("Missing record_key")
                        postSuccess(result, getRecordInternal(recordKey))
                    }
                    "listRecords" -> {
                        val envNamespace = call.argument<String>("env_namespace")
                            ?: throw IllegalArgumentException("Missing env_namespace")
                        val userId = (call.argument<Number>("user_id")
                            ?: throw IllegalArgumentException("Missing user_id")).toLong()
                        postSuccess(result, listRecordsInternal(envNamespace, userId))
                    }
                    "deleteRecord" -> {
                        val recordKey = call.argument<String>("record_key")
                            ?: throw IllegalArgumentException("Missing record_key")
                        writableDatabase.delete(TABLE_NAME, "record_key = ?", arrayOf(recordKey))
                        postSuccess(result, null)
                    }
                    "deleteAllForUser" -> {
                        val envNamespace = call.argument<String>("env_namespace")
                            ?: throw IllegalArgumentException("Missing env_namespace")
                        val userId = (call.argument<Number>("user_id")
                            ?: throw IllegalArgumentException("Missing user_id")).toLong()
                        val deleted = writableDatabase.delete(
                            TABLE_NAME,
                            "env_namespace = ? AND user_id = ?",
                            arrayOf(envNamespace, userId.toString()),
                        )
                        postSuccess(result, deleted)
                    }
                    "deleteExpired" -> {
                        val nowMs = (call.argument<Number>("now_ms")
                            ?: throw IllegalArgumentException("Missing now_ms")).toLong()
                        val deleted = writableDatabase.delete(
                            TABLE_NAME,
                            "expires_at_ms <= ?",
                            arrayOf(nowMs.toString()),
                        )
                        postSuccess(result, deleted)
                    }
                    else -> mainHandler.post { result.notImplemented() }
                }
            } catch (e: RevisionConflictException) {
                postError(result, "REVISION_CONFLICT", e.message ?: "Draft conflict")
            } catch (e: SQLiteFullException) {
                postError(result, "QUOTA_EXCEEDED", "Ruang penyimpanan perangkat penuh.")
            } catch (e: Exception) {
                postError(result, "STORAGE_ERROR", e.message ?: "Storage error")
            }
        }
    }

    private fun putRecordInternal(
        recordKey: String,
        envNamespace: String,
        userId: Long,
        localRevision: Long,
        tabInstanceId: String,
        expiresAtMs: Long,
        updatedAtMs: Long,
        expectedStoredRevision: Long?,
        payloadJson: String,
    ) {
        val db = writableDatabase
        val cipherText = encryptString(payloadJson)
        db.beginTransaction()
        try {
            if (expectedStoredRevision != null) {
                db.rawQuery(
                    "SELECT local_revision, tab_instance_id FROM $TABLE_NAME WHERE record_key = ? LIMIT 1",
                    arrayOf(recordKey),
                ).use { cursor ->
                    if (cursor.moveToFirst()) {
                        val existingRev = cursor.getLong(0)
                        val existingTab = cursor.getString(1) ?: ""
                        if (existingRev > expectedStoredRevision && existingTab != tabInstanceId) {
                            throw RevisionConflictException(
                                "Draft lokal telah diperbarui dari sesi lain dengan revisi lebih baru."
                            )
                        }
                    }
                }
            }

            val values = ContentValues().apply {
                put("record_key", recordKey)
                put("env_namespace", envNamespace)
                put("user_id", userId)
                put("local_revision", localRevision)
                put("tab_instance_id", tabInstanceId)
                put("expires_at_ms", expiresAtMs)
                put("updated_at_ms", updatedAtMs)
                put("payload_cipher", cipherText)
            }
            db.insertWithOnConflict(TABLE_NAME, null, values, SQLiteDatabase.CONFLICT_REPLACE)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun getRecordInternal(recordKey: String): String? {
        readableDatabase.rawQuery(
            "SELECT payload_cipher FROM $TABLE_NAME WHERE record_key = ? LIMIT 1",
            arrayOf(recordKey),
        ).use { cursor ->
            if (!cursor.moveToFirst()) return null
            val encoded = cursor.getString(0) ?: return null
            return try {
                decryptString(encoded)
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun listRecordsInternal(envNamespace: String, userId: Long): List<String> {
        val results = mutableListOf<String>()
        readableDatabase.rawQuery(
            "SELECT payload_cipher FROM $TABLE_NAME WHERE env_namespace = ? AND user_id = ? ORDER BY updated_at_ms DESC",
            arrayOf(envNamespace, userId.toString()),
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val encoded = cursor.getString(0) ?: continue
                try {
                    results.add(decryptString(encoded))
                } catch (_: Exception) {
                    // Corrupted or stale-key record is safely skipped instead of crashing.
                }
            }
        }
        return results
    }

    @Synchronized
    private fun getOrCreateSecretKey(): SecretKey {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            throw IllegalStateException("AndroidKeyStore AES-GCM requires Android 6.0 (API 23)+.")
        }
        val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun encryptString(plaintext: String): String {
        val key = getOrCreateSecretKey()
        val cipher = Cipher.getInstance(CIPHER_TRANSFORM)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext.toByteArray(StandardCharsets.UTF_8))
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptString(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        if (combined.size <= GCM_IV_BYTES) {
            throw IllegalStateException("Encrypted draft payload corrupted")
        }
        val iv = combined.copyOfRange(0, GCM_IV_BYTES)
        val ciphertext = combined.copyOfRange(GCM_IV_BYTES, combined.size)
        val key = getOrCreateSecretKey()
        val cipher = Cipher.getInstance(CIPHER_TRANSFORM)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        val plaintextBytes = cipher.doFinal(ciphertext)
        return String(plaintextBytes, StandardCharsets.UTF_8)
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    fun shutdown() {
        executor.shutdown()
        close()
    }
}
