package app.p3rl.android;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.IBinder;

/** Keeps P3RL connected while it is off screen, so a new message can notify. Android wants a quiet notification for that. */
public class StayOn extends Service {
    // Stopping it before it has shown its notification crashes the app, so it is only stopped once it is on.
    private static boolean wanted, on;

    static void start(Context c) {
        wanted = true;
        try {
            c.startForegroundService(new Intent(c, StayOn.class));
        } catch (RuntimeException e) {
            // Android doesn't allow it at this moment: messages then wait until the app is opened
        }
    }

    static void stop(Context c) {
        wanted = false;
        if (on) c.stopService(new Intent(c, StayOn.class));
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel("on", "P3RL is on", NotificationManager.IMPORTANCE_MIN));
        startForeground(2, new Notification.Builder(this, "on").setSmallIcon(R.drawable.note).setContentTitle("P3RL is on")
            .setContentText("So new messages can reach you").setContentIntent(Reminders.open(this)).build());
        on = true;
        if (!wanted) stopSelf();
        return START_NOT_STICKY;
    }

    @Override
    public void onDestroy() {
        on = false;
    }

    @Override
    public void onTaskRemoved(Intent root) {
        stopSelf();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
