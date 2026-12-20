package com.amrullaharab.hawa

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Shared drawing for both Hawa widgets. Data comes from the Flutter side (home_widget). */
object HawaWidgets {
    fun bg(key: String?): Int = when (key) {
        "clear_night" -> R.drawable.wbg_clear_night
        "cloudy_day" -> R.drawable.wbg_cloudy_day
        "cloudy_night" -> R.drawable.wbg_cloudy_night
        "fog" -> R.drawable.wbg_fog
        "rain" -> R.drawable.wbg_rain
        "snow" -> R.drawable.wbg_snow
        "storm" -> R.drawable.wbg_storm
        else -> R.drawable.wbg_clear_day
    }

    fun icon(key: String?): Int = when (key) {
        "moon" -> R.drawable.wi_moon
        "partly_day" -> R.drawable.wi_partly_day
        "partly_night" -> R.drawable.wi_partly_night
        "cloud" -> R.drawable.wi_cloud
        "fog" -> R.drawable.wi_fog
        "rain" -> R.drawable.wi_rain
        "snow" -> R.drawable.wi_snow
        "storm" -> R.drawable.wi_storm
        else -> R.drawable.wi_sun
    }

    fun bind(context: Context, layout: Int, data: SharedPreferences, withHours: Boolean): RemoteViews =
        RemoteViews(context.packageName, layout).apply {
            val rtl = data.getString("rtl", "0") == "1"
            setInt(R.id.w_root, "setLayoutDirection", if (rtl) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR)
            setInt(R.id.w_root, "setBackgroundResource", bg(data.getString("bg", null)))
            setImageViewResource(R.id.w_icon, icon(data.getString("icon", null)))
            setTextViewText(R.id.w_city, data.getString("city", "Hawa"))
            setTextViewText(R.id.w_temp, data.getString("temp", "--°"))
            setTextViewText(R.id.w_cond, data.getString("cond", ""))
            setTextViewText(R.id.w_hilo, data.getString("hilo", ""))
            setTextViewText(R.id.w_hint, data.getString("hint", data.getString("rain", "")))
            if (withHours) {
                setTextViewText(R.id.w_updated, data.getString("updated", ""))
                val times = intArrayOf(R.id.h0_time, R.id.h1_time, R.id.h2_time, R.id.h3_time, R.id.h4_time)
                val icons = intArrayOf(R.id.h0_icon, R.id.h1_icon, R.id.h2_icon, R.id.h3_icon, R.id.h4_icon)
                val temps = intArrayOf(R.id.h0_temp, R.id.h1_temp, R.id.h2_temp, R.id.h3_temp, R.id.h4_temp)
                for (i in 0 until 5) {
                    val t = data.getString("h${i}_time", null)
                    setTextViewText(times[i], t ?: "")
                    setTextViewText(temps[i], data.getString("h${i}_temp", "") ?: "")
                    if (t == null) {
                        setViewVisibility(icons[i], View.INVISIBLE)
                    } else {
                        setViewVisibility(icons[i], View.VISIBLE)
                        setImageViewResource(icons[i], icon(data.getString("h${i}_icon", null)))
                    }
                }
            }
            setOnClickPendingIntent(R.id.w_root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java))
        }
}

/** Small widget (2×2): home city ★, big temperature + icon, condition, high/low and a plain hint (e.g. rain soon). */
class HawaWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { id ->
            appWidgetManager.updateAppWidget(id, HawaWidgets.bind(context, R.layout.hawa_widget, widgetData, false))
        }
    }
}

/** Medium widget (4×2): the same plus the next hours and the time of the last update. */
class HawaWidgetMediumProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { id ->
            appWidgetManager.updateAppWidget(id, HawaWidgets.bind(context, R.layout.hawa_widget_medium, widgetData, true))
        }
    }
}
