package cc.craftingtable.builderos

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.flow.first
import java.util.concurrent.TimeUnit

/** Looks for new things that need the owner, about every 15 minutes (the shortest Android allows), and announces each one once. */
class NeedsWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext
        val needs = try { Api(app.savedConfig()).needs() } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) {
            return Result.success()   // the next round tries again
        }
        val told = app.prefs.data.first()[TOLD].orEmpty()
        fresh(needs, told).forEach { show(app, it) }
        val manager = NotificationManagerCompat.from(app)
        (told - needs.map { it.key }.toSet()).forEach { manager.cancel(it.hashCode()) }   // settled elsewhere
        app.prefs.edit { it[TOLD] = needs.map { n -> n.key }.toSet() }
        return Result.success()
    }

    companion object {
        private val TOLD = stringSetPreferencesKey("needs_told")
        private const val CHANNEL = "needs"

        fun fresh(needs: List<Need>, told: Set<String>) = needs.filter { it.key !in told }

        fun schedule(context: Context) {
            context.getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(CHANNEL, "Needs you", NotificationManager.IMPORTANCE_DEFAULT))
            val work = PeriodicWorkRequestBuilder<NeedsWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints(requiredNetworkType = NetworkType.CONNECTED)).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("needs", ExistingPeriodicWorkPolicy.KEEP, work)
        }

        private fun show(context: Context, n: Need) {
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
            val open = PendingIntent.getActivity(context, 0,
                Intent(context, MainActivity::class.java).putExtra(MainActivity.TODAY, true).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val note = NotificationCompat.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_notify)
                .setContentTitle(n.title).setContentText(n.detail).setStyle(NotificationCompat.BigTextStyle().bigText(n.detail))
                .setContentIntent(open).setAutoCancel(true).build()
            NotificationManagerCompat.from(context).notify(n.key.hashCode(), note)
        }
    }
}
