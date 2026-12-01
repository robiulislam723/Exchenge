package __PKG__

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/** Restarts the poll service after a reboot when auto-verify was left on. */
class VerifyBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED) return
        if (!VerifyStore.isEnabled(context)) return

        val service = Intent(context, VerifyPollService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(service)
            } else {
                context.startService(service)
            }
            VerifyStore.log(context, "service restarted after boot")
        } catch (t: Throwable) {
            VerifyStore.log(context, "boot start failed: ${t.message}")
        }
    }
}
