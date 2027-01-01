package com.gelv.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "gelv/secure_store"
        private const val PREFS_NAME = "gelv_secure_store_ciphertext"
        private const val KEY_ALIAS = "gelv.secure_store.aes_gcm.v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        ).setMethodCallHandler { call, result -> handleSecureStoreCall(call, result) }
    }

    private fun handleSecureStoreCall(call: MethodCall, result: MethodChannel.Result) {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val keyId = call.argument<String>("keyId") ?: "gelv.byok.api_key.v1"
        try {
            when (call.method) {
                "write" -> {
                    val value = call.argument<String>("value")
                    if (value.isNullOrEmpty()) {
                        result.error("INVALID_ARGUMENT", "密钥不能为空", null)
                        return
                    }
                    val cipher = Cipher.getInstance(TRANSFORMATION)
                    cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
                    val ciphertext = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
                    val committed = prefs.edit()
                        .putString("$keyId.iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
                        .putString("$keyId.ct", Base64.encodeToString(ciphertext, Base64.NO_WRAP))
                        .commit()
                    if (!committed) {
                        result.error("SECURE_STORE_ERROR", "系统安全存储写入失败", null)
                        return
                    }
                    result.success(null)
                }

                "read" -> result.success(readSecret(prefs, keyId))

                "exists" -> {
                    val exists = prefs.contains("$keyId.iv") && prefs.contains("$keyId.ct")
                    result.success(exists)
                }

                "delete" -> {
                    val committed = prefs.edit()
                        .remove("$keyId.iv")
                        .remove("$keyId.ct")
                        .commit()
                    if (!committed) {
                        result.error("SECURE_STORE_ERROR", "系统安全存储删除失败", null)
                        return
                    }
                    result.success(null)
                }

                "backendInfo" -> {
                    result.success(
                        mapOf(
                            "backendId" to "android_keystore_aes_gcm",
                            "displayName" to "Android Keystore (AES/GCM)",
                            "platform" to "android",
                            "isAvailable" to true,
                            "details" to "SharedPreferences ciphertext; app backup disabled",
                        ),
                    )
                }

                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error(
                "SECURE_STORE_ERROR",
                "系统安全存储操作失败，未回显任何密钥材料",
                null,
            )
        }
    }

    private fun readSecret(
        prefs: android.content.SharedPreferences,
        keyId: String,
    ): String? {
        val ivEncoded = prefs.getString("$keyId.iv", null) ?: return null
        val ciphertextEncoded = prefs.getString("$keyId.ct", null) ?: return null
        val iv = Base64.decode(ivEncoded, Base64.NO_WRAP)
        val ciphertext = Base64.decode(ciphertextEncoded, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(
            Cipher.DECRYPT_MODE,
            getOrCreateSecretKey(),
            GCMParameterSpec(GCM_TAG_BITS, iv),
        )
        return String(cipher.doFinal(ciphertext), Charsets.UTF_8)
    }

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null)
        if (existing is SecretKey) {
            return existing
        }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(false)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }
}
