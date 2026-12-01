package com.example.barista_log

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Home-screen widget: number of coffees logged today (home + cafés). */
class CoffeeTodayWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        // Data is saved with its day; after midnight show 0 until the app updates it.
        val isToday = widgetData.getString("today_date", null) == today
        val total = if (isToday) widgetData.getString("today_total", "0") else "0"
        val home = if (isToday) widgetData.getString("today_home", "0") else "0"
        val out = if (isToday) widgetData.getString("today_out", "0") else "0"
        val week = widgetData.getString("week_total", "0")

        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.coffee_today_widget).apply {
                setTextViewText(R.id.widget_count, total)
                setTextViewText(
                    R.id.widget_label,
                    if (total == "1") "coffee today" else "coffees today",
                )
                setTextViewText(R.id.widget_detail, "$home home · $out out · $week this week")
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
