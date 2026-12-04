package com.dw.scrobr

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey

/**
 * Tokens/API keys in Android EncryptedSharedPreferences. The Flutter side and
 * the background workers both read this store, so no credential is written to
 * the plain FlutterSharedPreferences file.
 */
object SecurePrefs {
    private const val FILE = "scrobr_secure_credentials"

    @Volatile
    private var instance: SharedPreferences? = null

    private fun prefs(context: Context): SharedPreferences {
        instance?.let { return it }
        synchronized(this) {
            instance?.let { return it }
            val masterKey = MasterKey.Builder(context)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build()
            val created = EncryptedSharedPreferences.create(
                context,
                FILE,
                masterKey,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
            )
            instance = created
            return created
        }
    }

    fun get(context: Context, key: String): String? =
        prefs(context).getString(key, null)

    fun set(context: Context, key: String, value: String) {
        prefs(context).edit().putString(key, value).commit()
    }

    fun remove(context: Context, key: String) {
        prefs(context).edit().remove(key).commit()
    }
}
