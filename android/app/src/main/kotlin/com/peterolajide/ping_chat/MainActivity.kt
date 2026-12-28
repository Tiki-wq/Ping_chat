package com.peterolajide.ping_chat

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    private val notifications
        get() = getSystemService(NOTIFICATION_SERVICE) as NotificationManager

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) createChannels()
    }

    // Everything they say is in the app, which is now open.
    override fun onResume() {
        super.onResume()
        notifications.cancelAll()
    }

    // Android never changes the sound of a channel that exists. To use another
    // ringtone, give the channel a new id here and in functions/push.js.
    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val messages = NotificationChannel(
            "messages", "Messages", NotificationManager.IMPORTANCE_HIGH)
        val calls = NotificationChannel(
            "calls", "Calls", NotificationManager.IMPORTANCE_HIGH)
        calls.setSound(
            Uri.parse("android.resource://$packageName/${R.raw.ringtone}"),
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .build())
        calls.enableVibration(true)
        notifications.createNotificationChannels(listOf(messages, calls))
    }
}
