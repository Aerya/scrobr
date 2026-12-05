package com.dw.scrobr

import android.content.Context
import java.util.Locale

/** Display strings only; server titles and stable cache keys stay unchanged. */
object AppLanguage {
    fun locale(context: Context): Locale {
        val preference = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.scrobr_language", "system")
        val language = if (preference == "system") Locale.getDefault().language else preference
        return if (language == "fr") Locale.FRENCH else Locale.ENGLISH
    }

    fun text(context: Context, english: String, french: String): String =
        if (locale(context).language == "fr") french else english
}
