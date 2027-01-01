package com.aveloux.zephyron

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class Standby : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Alerts.channels(this)
        val notification = Alerts.standing(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                Alerts.STANDBY,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING,
            )
        } else {
            startForeground(Alerts.STANDBY, notification)
        }
        return START_NOT_STICKY
    }
}
