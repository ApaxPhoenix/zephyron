package com.aveloux.zephyron

import android.annotation.TargetApi
import android.app.Activity
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Unlocks an identity with the phone's own fingerprint, face or screen lock.
 *
 * The passphrase is sealed with an AES-256 key made inside the Keystore's
 * secure hardware, in StrongBox where the phone has one. The key never
 * leaves that hardware, and it seals or opens anything only right after the
 * person proves it is them, so the sealed passphrase is worthless anywhere
 * else. Needs Android 11, the first to allow both biometrics and the screen
 * lock for a key like this.
 */
class Passkey(private val activity: Activity) {
    private companion object {
        const val STORE = "AndroidKeyStore"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val NONCE = 12
        const val TAG = 128
        const val ALLOWED =
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
    }

    private var signal: CancellationSignal? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val alias = call.argument<String>("alias")
        val title = call.argument<String>("title") ?: "Zephyron"
        val reason = call.argument<String>("reason") ?: ""
        try {
            when (call.method) {
                "support" -> result.success(support())
                "seal" -> {
                    val secret = call.argument<String>("secret")
                    if (Build.VERSION.SDK_INT < 30 || alias == null || secret == null) {
                        result.error("unsupported", "This phone can't hold a passkey", null)
                        return
                    }
                    seal(alias, secret, title, reason, result)
                }
                "unseal" -> {
                    val sealed = call.argument<ByteArray>("sealed")
                    if (Build.VERSION.SDK_INT < 30 || alias == null || sealed == null) {
                        result.error("unsupported", "This phone can't hold a passkey", null)
                        return
                    }
                    unseal(alias, sealed, title, reason, result)
                }
                "forget" -> {
                    if (alias != null) discard(alias)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: KeyPermanentlyInvalidatedException) {
            alias?.let { discard(it) }
            result.error("invalidated", error.message, null)
        } catch (error: Exception) {
            result.error("failed", error.message, null)
        }
    }

    /** Whether a passkey can be made: "ready", "unset" with no screen lock, or "unsupported". */
    private fun support(): String {
        if (Build.VERSION.SDK_INT < 30) return "unsupported"
        val manager = activity.getSystemService(BiometricManager::class.java) ?: return "unsupported"
        return when (manager.canAuthenticate(ALLOWED)) {
            BiometricManager.BIOMETRIC_SUCCESS -> "ready"
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "unset"
            else -> "unsupported"
        }
    }

    private fun keystore(): KeyStore = KeyStore.getInstance(STORE).apply { load(null) }

    private fun discard(alias: String) {
        val store = keystore()
        if (store.containsAlias(alias)) store.deleteEntry(alias)
    }

    @TargetApi(30)
    private fun forge(alias: String): SecretKey {
        fun spec(strongbox: Boolean) =
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                // Every use asks again; nothing stays open for a while after.
                .setUserAuthenticationParameters(
                    0,
                    KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL,
                )
                .setUnlockedDeviceRequired(true)
                .setIsStrongBoxBacked(strongbox)
                .build()

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE)
        if (activity.packageManager.hasSystemFeature(PackageManager.FEATURE_STRONGBOX_KEYSTORE)) {
            try {
                generator.init(spec(true))
                return generator.generateKey()
            } catch (error: StrongBoxUnavailableException) {
                // Falls back to the phone's trusted execution environment.
            }
        }
        generator.init(spec(false))
        return generator.generateKey()
    }

    @TargetApi(30)
    private fun seal(alias: String, secret: String, title: String, reason: String, result: MethodChannel.Result) {
        // A new passkey always gets a new key.
        discard(alias)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, forge(alias))
        prompt(cipher, title, reason, result) { ready ->
            ready.iv + ready.doFinal(secret.toByteArray(Charsets.UTF_8))
        }
    }

    @TargetApi(30)
    private fun unseal(alias: String, sealed: ByteArray, title: String, reason: String, result: MethodChannel.Result) {
        val key = keystore().getKey(alias, null) as? SecretKey
        if (key == null || sealed.size <= NONCE) {
            result.error("missing", "This phone no longer holds the passkey", null)
            return
        }
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG, sealed, 0, NONCE))
        prompt(cipher, title, reason, result) { ready ->
            String(ready.doFinal(sealed, NONCE, sealed.size - NONCE), Charsets.UTF_8)
        }
    }

    /** Shows the system's own prompt, then runs [finish] with the key unlocked. */
    @TargetApi(30)
    private fun prompt(
        cipher: Cipher,
        title: String,
        reason: String,
        result: MethodChannel.Result,
        finish: (Cipher) -> Any,
    ) {
        signal?.cancel()
        val cancel = CancellationSignal()
        signal = cancel
        val builder = BiometricPrompt.Builder(activity)
            .setTitle(title)
            .setAllowedAuthenticators(ALLOWED)
            .setConfirmationRequired(false)
        if (reason.isNotEmpty()) builder.setSubtitle(reason)
        builder.build().authenticate(
            BiometricPrompt.CryptoObject(cipher),
            cancel,
            activity.mainExecutor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(outcome: BiometricPrompt.AuthenticationResult) {
                    if (signal === cancel) signal = null
                    try {
                        result.success(finish(outcome.cryptoObject?.cipher ?: cipher))
                    } catch (error: Exception) {
                        result.error("failed", error.message, null)
                    }
                }

                override fun onAuthenticationError(code: Int, message: CharSequence?) {
                    if (signal === cancel) signal = null
                    when (code) {
                        // Turned down, or another prompt took its place.
                        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                        BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                        BiometricPrompt.BIOMETRIC_ERROR_TIMEOUT -> result.success(null)
                        else -> result.error("failed", message?.toString(), null)
                    }
                }
            },
        )
    }
}
