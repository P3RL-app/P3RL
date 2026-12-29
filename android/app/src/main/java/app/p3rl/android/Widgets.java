package app.p3rl.android;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Shader;
import android.os.Bundle;
import android.util.Base64;
import android.widget.RemoteViews;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.HashMap;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The widgets show the pictures P3RL has drawn. The app sends them one by one, each with the time from which it counts. A tap opens the app. */
public abstract class Widgets extends AppWidgetProvider {
    private static final Map<String, Class<?>> KINDS = Map.of("stats", Stats.class, "date", Date.class, "streak", Streak.class, "plans", Plans.class);
    private static final Map<String, JSONArray> coming = new HashMap<>();

    public static class Stats extends Widgets { }
    public static class Date extends Widgets { }
    public static class Streak extends Widgets { }
    public static class Plans extends Widgets { }

    private static File folder(Context c) {
        File f = new File(c.getFilesDir(), "widgets");
        f.mkdirs();
        return f;
    }

    /** One picture. After the last one of a widget, that widget is drawn again. */
    static void save(Context c, JSONObject o) {
        try {
            String kind = o.getString("k"), size = o.getString("z"), data = o.getString("b");
            int n = o.getInt("a"), all = o.getInt("all");
            if (!KINDS.containsKey(kind) || !size.matches("[smlcr]") || n < 0 || n >= all || all > 200 || data.length() > 4_000_000) return;
            if (n == 0) coming.put(kind, new JSONArray());
            JSONArray list = coming.get(kind);
            if (list == null || list.length() != n) return;
            String file = data.isEmpty() ? "" : kind + "_" + n;
            if (!data.isEmpty()) write(new File(folder(c), file), Base64.decode(data, Base64.DEFAULT));
            list.put(new JSONObject().put("size", size).put("from", o.getLong("t")).put("file", file));
            if (n < all - 1) return;
            coming.remove(kind);
            write(new File(folder(c), kind + ".json"), list.toString().getBytes());
            AppWidgetManager m = AppWidgetManager.getInstance(c);
            for (int id : m.getAppWidgetIds(new ComponentName(c, KINDS.get(kind)))) draw(c, m, kind, id);
        } catch (JSONException | IOException | IllegalArgumentException e) {
            // a broken or half-written picture: the widget keeps the last one
        }
    }

    private static void write(File to, byte[] data) throws IOException {
        File part = new File(to.getPath() + ".part");
        Files.write(part.toPath(), data);
        Files.move(part.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    }

    private String kind() {
        String name = getClass().getName();
        return name.substring(name.indexOf('$') + 1).toLowerCase(java.util.Locale.ROOT);
    }

    @Override
    public void onReceive(Context c, Intent intent) {
        if ("next".equals(intent.getAction())) {
            AppWidgetManager m = AppWidgetManager.getInstance(c);
            onUpdate(c, m, m.getAppWidgetIds(new ComponentName(c, getClass())));
        } else {
            super.onReceive(c, intent);
        }
    }

    @Override
    public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
        for (int id : ids) draw(c, m, kind(), id);
    }

    @Override
    public void onAppWidgetOptionsChanged(Context c, AppWidgetManager m, int id, Bundle options) {
        draw(c, m, kind(), id);
    }

    private static void draw(Context c, AppWidgetManager m, String kind, int id) {
        Bundle o = m.getAppWidgetOptions(id);
        int w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 150), h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 150);
        String size = w < h * 1.45f && w < 230 ? "s" : w > h * 1.45f ? "m" : "l";
        long now = System.currentTimeMillis(), next = Long.MAX_VALUE;
        String file = "";
        try {
            JSONArray list = new JSONArray(new String(Files.readAllBytes(new File(folder(c), kind + ".json").toPath())));
            for (int i = 0; i < list.length(); i++) {   // in the order of time
                JSONObject p = list.getJSONObject(i);
                if (!p.getString("size").equals(size)) continue;
                long from = p.getLong("from");
                if (from <= now) file = p.getString("file");
                else next = Math.min(next, from);
            }
        } catch (JSONException | IOException e) {
            // nothing sent yet
        }
        Bitmap picture = file.isEmpty() ? null : BitmapFactory.decodeFile(new File(folder(c), file).getPath());
        RemoteViews v = new RemoteViews(c.getPackageName(), picture == null ? R.layout.widget_empty : R.layout.widget);
        if (picture != null) v.setImageViewBitmap(R.id.picture, round(picture));
        v.setOnClickPendingIntent(picture == null ? R.id.empty : R.id.picture, Reminders.open(c));
        m.updateAppWidget(id, v);
        if (next < Long.MAX_VALUE) {
            c.getSystemService(AlarmManager.class).setWindow(AlarmManager.RTC, next, 60_000, PendingIntent.getBroadcast(c, 100, new Intent(c, KINDS.get(kind)).setAction("next"), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
    }

    private static Bitmap round(Bitmap b) {
        Bitmap r = Bitmap.createBitmap(b.getWidth(), b.getHeight(), Bitmap.Config.ARGB_8888);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setShader(new BitmapShader(b, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP));
        new Canvas(r).drawRoundRect(0, 0, b.getWidth(), b.getHeight(), 66, 66, p);
        return r;
    }
}
