package se.bokforing.bokforing

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray

/** A tap opens the app with [uri]; the uri keeps each tap target apart. */
private fun tap(context: Context, uri: String) =
    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

class ScanWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.quee_w_scan)
            views.setOnClickPendingIntent(R.id.quee_w_scan_tile, tap(context, "quee://scan"))
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

class TodoWidget : HomeWidgetProvider() {
    private val rows = intArrayOf(R.id.row0, R.id.row1, R.id.row2, R.id.row3)
    private val texts = intArrayOf(R.id.text0, R.id.text1, R.id.text2, R.id.text3)

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        // Written by the app (lib/app/home_widgets.dart): [{"key": "...", "text": "..."}].
        val saved = widgetData.getString("todo", null)
        val items = JSONArray(saved ?: "[]")
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.quee_w_todo)
            views.setTextViewText(R.id.count, if (items.length() > 0) items.length().toString() else "")
            views.setTextViewText(R.id.empty, if (saved == null) "Öppna Quee för att visa listan." else "Allt klart.")
            views.setViewVisibility(R.id.empty, if (items.length() == 0) View.VISIBLE else View.GONE)
            for (i in rows.indices) {
                val item = items.optJSONObject(i)
                views.setViewVisibility(rows[i], if (item == null) View.GONE else View.VISIBLE)
                if (item == null) continue
                views.setTextViewText(texts[i], item.getString("text"))
                views.setOnClickPendingIntent(rows[i], tap(context, "quee://todo/" + Uri.encode(item.getString("key"))))
            }
            views.setOnClickPendingIntent(R.id.quee_w_scan_button, tap(context, "quee://scan"))
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
