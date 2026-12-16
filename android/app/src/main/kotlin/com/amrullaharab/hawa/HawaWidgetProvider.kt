package com.amrullaharab.hawa

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Home-screen widget: city, temperature, condition, high/low, rain chance. */
class HawaWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.hawa_widget).apply {
                setTextViewText(R.id.w_city, widgetData.getString("city", "Hawa"))
                setTextViewText(R.id.w_temp, widgetData.getString("temp", "--°"))
                setTextViewText(R.id.w_cond, widgetData.getString("cond", ""))
                setTextViewText(R.id.w_hilo, widgetData.getString("hilo", ""))
                setTextViewText(R.id.w_rain, widgetData.getString("rain", ""))
                setTextViewText(R.id.w_updated, widgetData.getString("updated", ""))
                val pending = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.w_root, pending)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
