package com.fahadali.oneos.session

import android.content.Context
import android.os.Build
import com.fahadali.oneos.ui.OnemacosSystem

/**
 * Persists the one-time untested-device disclaimer for OneMacOS on phones other than the Galaxy S24 Ultra.
 */
object OnemacosPrefs {
    private const val PREFS = "oneios_onemacos"
    private const val KEY_UNTESTED_ACCEPTED = "untested_disclaimer_accepted"

    private fun prefs(ctx: Context) = ctx.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** True when OneMacOS should show the one-time disclaimer before setup or opening on this phone. */
    fun needsDisclaimer(ctx: Context): Boolean =
        OnemacosSystem.needsDisclaimer(Build.MODEL, prefs(ctx).getBoolean(KEY_UNTESTED_ACCEPTED, false))

    fun acceptDisclaimer(ctx: Context) = prefs(ctx).edit().putBoolean(KEY_UNTESTED_ACCEPTED, true).apply()
}
