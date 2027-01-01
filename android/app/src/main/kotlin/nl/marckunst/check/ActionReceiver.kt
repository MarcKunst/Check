package nl.marckunst.check

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Uitslag van een installatie. */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == INSTALL) Updater.status(context, intent)
    }

    companion object {
        const val INSTALL = "nl.marckunst.check.INSTALL"
    }
}
