package com.example.metronome_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.PowerManager
import android.os.Process

/**
 * Keeps the app alive and the CPU awake while the metronome is playing, so the
 * click does not stop or stutter when the screen locks or another app is in front.
 * Android requires a visible notification for this: it is a media-style banner (like a
 * music player's) with Stop and, for the live metronome, tempo down / up buttons. The
 * buttons also appear in the lock screen / quick-settings media controls.
 *
 * Button presses are handed to [commandListener] (set by MainActivity), which tells the
 * Dart side: "stop", "tempoDown" or "tempoUp".
 */
class PlaybackService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var session: MediaSession? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val s = MediaSession(this, "Metronomex")
        s.setCallback(object : MediaSession.Callback() {
            override fun onPause() {
                dispatch("stop")
            }

            override fun onStop() {
                dispatch("stop")
            }

            override fun onCustomAction(action: String, extras: Bundle?) {
                COMMANDS[action]?.let { dispatch(it) }
            }
        })
        s.isActive = true
        session = s
    }

    private fun dispatch(command: String) {
        commandListener?.invoke(command)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action != null) {
            // a banner button: pass it on, leave the notification as it is
            COMMANDS[action]?.let { dispatch(it) }
            return START_NOT_STICKY
        }
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Metronomex is running"
        val bpm = intent?.getIntExtra(EXTRA_BPM, NO_BPM) ?: NO_BPM
        createChannel()
        updateSession(text, bpm)
        val notification = buildNotification(text, bpm)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        acquireWakeLock()
        // If the system ever kills the service the app UI stops it too; never restart on its own.
        return START_NOT_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(CHANNEL_ID, "Metronomex playback", NotificationManager.IMPORTANCE_LOW)
        channel.description = "Shown while Metronomex is playing, with Stop and tempo buttons"
        channel.setShowBadge(false)
        manager.createNotificationChannel(channel)
    }

    private fun title(bpm: Int) = if (bpm == NO_BPM) "Metronomex" else "$bpm BPM"

    private fun updateSession(text: String, bpm: Int) {
        val s = session ?: return
        s.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title(bpm))
                .putString(MediaMetadata.METADATA_KEY_ARTIST, text)
                .build()
        )
        val state = PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_STOP)
            .setState(PlaybackState.STATE_PLAYING, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
        if (bpm != NO_BPM) {
            state.addCustomAction(
                PlaybackState.CustomAction.Builder(ACTION_TEMPO_DOWN, "Slower", R.drawable.ic_tempo_down).build()
            )
            state.addCustomAction(
                PlaybackState.CustomAction.Builder(ACTION_TEMPO_UP, "Faster", R.drawable.ic_tempo_up).build()
            )
        }
        s.setPlaybackState(state.build())
    }

    private fun button(action: String, icon: Int, label: String, code: Int): Notification.Action {
        val intent = Intent(this, PlaybackService::class.java).setAction(action)
        val pending = PendingIntent.getService(
            this, code, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return Notification.Action.Builder(
            android.graphics.drawable.Icon.createWithResource(this, icon), label, pending
        ).build()
    }

    private fun buildNotification(text: String, bpm: Int): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)
        if (open != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            )
        }
        val compact: IntArray
        if (bpm != NO_BPM) {
            builder.addAction(button(ACTION_TEMPO_DOWN, R.drawable.ic_tempo_down, "Slower", 1))
            builder.addAction(button(ACTION_STOP, R.drawable.ic_stop, "Stop", 2))
            builder.addAction(button(ACTION_TEMPO_UP, R.drawable.ic_tempo_up, "Faster", 3))
            compact = intArrayOf(0, 1, 2)
        } else {
            builder.addAction(button(ACTION_STOP, R.drawable.ic_stop, "Stop", 2))
            compact = intArrayOf(0)
        }
        val style = Notification.MediaStyle().setShowActionsInCompactView(*compact)
        session?.let { style.setMediaSession(it.sessionToken) }
        return builder
            .setStyle(style)
            .setContentTitle(title(bpm))
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_metronome)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "metronome:playback").apply {
            setReferenceCounted(false)
            acquire(MAX_HOURS * 60L * 60L * 1000L) // safety cap so a bug can never drain the battery forever
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The user swiped the app away: stop the click for good rather than leave it playing unseen.
        stopSelf()
        Process.killProcess(Process.myPid())
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        session?.let {
            it.isActive = false
            it.release()
        }
        session = null
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(Service.STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }

    companion object {
        const val EXTRA_TEXT = "text"
        const val EXTRA_BPM = "bpm"
        const val NO_BPM = -1
        private const val ACTION_STOP = "com.example.metronome_app.STOP"
        private const val ACTION_TEMPO_DOWN = "com.example.metronome_app.TEMPO_DOWN"
        private const val ACTION_TEMPO_UP = "com.example.metronome_app.TEMPO_UP"
        private val COMMANDS = mapOf(
            ACTION_STOP to "stop",
            ACTION_TEMPO_DOWN to "tempoDown",
            ACTION_TEMPO_UP to "tempoUp",
        )
        private const val CHANNEL_ID = "metronome_playback"
        private const val NOTIFICATION_ID = 4711
        private const val MAX_HOURS = 6

        /** Receives the banner's button presses ("stop", "tempoDown", "tempoUp"); set by MainActivity. */
        @Volatile
        var commandListener: ((String) -> Unit)? = null
    }
}
