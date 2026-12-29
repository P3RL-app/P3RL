package app.p3rl.android;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Calendar and shift reminders: P3RL sends the next two weeks, Android shows them even while the app is closed. */
public class Reminders extends BroadcastReceiver {
    private static final int MOST = 60;

    static void set(Context c, JSONArray list) {
        c.getSharedPreferences("reminders", 0).edit().putString("list", list.toString()).apply();
        plan(c, list);
    }

    private static void plan(Context c, JSONArray list) {
        AlarmManager alarms = c.getSystemService(AlarmManager.class);
        for (int i = 0; i < MOST; i++) {
            Intent intent = new Intent(c, Reminders.class).setAction("remind");
            JSONObject o = list.optJSONObject(i);
            if (o == null || o.optLong("at") <= System.currentTimeMillis()) {
                PendingIntent old = PendingIntent.getBroadcast(c, i, intent, PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
                if (old != null) alarms.cancel(old);
                continue;
            }
            intent.putExtra("id", o.optString("id")).putExtra("title", o.optString("title")).putExtra("body", o.optString("body"));
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, o.optLong("at"), PendingIntent.getBroadcast(c, i, intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
    }

    @Override
    public void onReceive(Context c, Intent intent) {
        if ("remind".equals(intent.getAction())) {
            show(c, "reminders", intent.getStringExtra("id"), intent.getStringExtra("title"), intent.getStringExtra("body"));
            return;
        }
        // the phone was restarted or the app updated: Android has forgotten the alarms
        SharedPreferences saved = c.getSharedPreferences("reminders", 0);
        try {
            plan(c, new JSONArray(saved.getString("list", "[]")));
        } catch (JSONException e) {
            saved.edit().clear().apply();
        }
    }

    static void show(Context c, String channel, String tag, String title, String body) {
        NotificationManager m = c.getSystemService(NotificationManager.class);
        m.createNotificationChannel(new NotificationChannel(channel, channel.equals("messages") ? "Messages" : "Reminders", NotificationManager.IMPORTANCE_HIGH));
        m.notify(tag, 1, new Notification.Builder(c, channel).setSmallIcon(R.drawable.note).setContentTitle(title).setContentText(body)
            .setStyle(new Notification.BigTextStyle().bigText(body)).setAutoCancel(true).setContentIntent(open(c)).build());
    }

    static PendingIntent open(Context c) {
        return PendingIntent.getActivity(c, 0, new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
    }
}
