package eu.byphil.aishcompanion

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.json.JSONObject
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** When a session of the account ends and when it is renewed; the same rules as the e-reader (cloud.lua). */
object SessionRules {
    const val RENEW_WITHIN = 30L * 86_400   // renewed when less than this is left …
    const val RENEW_EVERY = 86_400L         // … at most this often

    /** What to ask byPhil's AI with, as the extension does: the session while it runs, else the license key. */
    fun aiKey(session: String?, license: String, now: Long): String =
        session?.takeIf { it.isNotBlank() && (expiresAt(it) ?: Long.MAX_VALUE) > now } ?: license

    /** Seconds since 1970, or null when the token does not say. */
    fun expiresAt(token: String?): Long? = runCatching {
        val claims = String(Base64.getUrlDecoder().decode(token!!.split('.')[1]), Charsets.UTF_8)
        JSONObject(claims).getLong("exp")
    }.getOrNull()

    /** [last]: when it last was. A phone's clock may jump, so both ways count. */
    fun renewDue(token: String?, last: Long, now: Long): Boolean {
        val ends = expiresAt(token) ?: return false
        return Math.abs(now - last) >= RENEW_EVERY && ends - now < RENEW_WITHIN
    }
}

/**
 * The session byPhil Cloud needs, kept in app-private storage and sealed with a key that never leaves the Android Keystore. Never part of a
 * backup or a settings export. A value that cannot be opened any more (a restored phone) counts as signed out.
 */
class CloudSession(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("aish-session", Context.MODE_PRIVATE)

    var token: String?
        get() = prefs.getString("token", null)?.let { runCatching { open(it) }.getOrNull() }
        set(value) { prefs.edit().apply { if (value.isNullOrBlank()) remove("token") else putString("token", seal(value)); remove("renewed") }.apply() }

    val signedIn get() = !token.isNullOrBlank()

    /** The session for a request, renewed first when it is time. Blocking. */
    fun fresh(): String? {
        val current = token ?: return null
        val now = System.currentTimeMillis() / 1000
        if (!SessionRules.renewDue(current, prefs.getLong("renewed", 0), now)) return current
        val next = Login.renew(current)
        if (next != null) token = next
        prefs.edit().putLong("renewed", now).apply()
        return next ?: current
    }

    /** The account's session where there is one, else the license key (empty when there is neither). Blocking. */
    fun aiKey(license: String): String = SessionRules.aiKey(runCatching { fresh() }.getOrNull(), license, System.currentTimeMillis() / 1000)

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }

    private fun seal(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        return Base64.getEncoder().encodeToString(cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8)))
    }

    private fun open(sealed: String): String {
        val all = Base64.getDecoder().decode(sealed)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, all, 0, 12)) }
        return String(cipher.doFinal(all, 12, all.size - 12), Charsets.UTF_8)
    }

    private companion object { const val ALIAS = "kaivo-session" }
}
