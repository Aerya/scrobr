package com.dw.scrobr

import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** Date/time helpers that keep every release instant in the phone's zone. */
object CalendarTime {
    private val isoPattern = Regex(
        """^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,9}))?\s*(Z|[+-]\d{2}:?\d{2})?$""",
    )

    /**
     * Parses an ISO-8601 instant. Scrob serializes UTC without a trailing Z,
     * so a value without an offset is treated as UTC. Returns null for
     * date-only strings, which are calendar dates rather than instants.
     */
    fun parseIsoMillis(value: String?): Long? {
        if (value.isNullOrBlank()) return null
        val match = isoPattern.matchEntire(value.trim()) ?: return null
        val groups = match.groupValues
        val year = groups[1].toIntOrNull() ?: return null
        val month = groups[2].toIntOrNull() ?: return null
        val day = groups[3].toIntOrNull() ?: return null
        val hour = groups[4].toIntOrNull() ?: return null
        val minute = groups[5].toIntOrNull() ?: return null
        val second = groups[6].toIntOrNull() ?: return null
        val millis = groups[7].padEnd(3, '0').take(3).toIntOrNull() ?: 0

        val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(year, month - 1, day, hour, minute, second)
            set(Calendar.MILLISECOND, millis)
        }
        var epoch = utc.timeInMillis

        val zone = groups[8]
        if (zone.isNotEmpty() && zone != "Z") {
            val sign = if (zone[0] == '-') -1 else 1
            val digits = zone.substring(1).replace(":", "")
            val offsetMinutes = digits.take(2).toIntOrNull()?.times(60)
                ?.plus(digits.drop(2).take(2).toIntOrNull() ?: 0)
                ?: 0
            epoch -= sign * offsetMinutes * 60_000L
        }
        return epoch
    }

    /** 09:00 (or another minute after midnight) on a date in the phone zone. */
    fun millisAtLocal(date: String, minutesAfterMidnight: Int): Long? {
        val parts = date.split("-")
        if (parts.size < 3) return null
        val year = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val day = parts[2].toIntOrNull() ?: return null
        val minutes = minutesAfterMidnight.coerceIn(0, 24 * 60 - 1)
        return Calendar.getInstance().apply {
            clear()
            set(year, month - 1, day, minutes / 60, minutes % 60, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }

    fun dateString(value: Date = Date()): String {
        val calendar = Calendar.getInstance().apply { time = value }
        return String.format(
            Locale.US,
            "%04d-%02d-%02d",
            calendar.get(Calendar.YEAR),
            calendar.get(Calendar.MONTH) + 1,
            calendar.get(Calendar.DAY_OF_MONTH),
        )
    }

    fun dateString(epochMillis: Long): String = dateString(Date(epochMillis))

    fun today(): String = dateString()

    fun addDays(date: String, days: Int): String? {
        val parts = date.split("-")
        if (parts.size < 3) return null
        val year = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val day = parts[2].toIntOrNull() ?: return null
        val calendar = Calendar.getInstance().apply {
            clear()
            set(year, month - 1, day, 12, 0, 0)
            add(Calendar.DAY_OF_YEAR, days)
        }
        return String.format(
            Locale.US,
            "%04d-%02d-%02d",
            calendar.get(Calendar.YEAR),
            calendar.get(Calendar.MONTH) + 1,
            calendar.get(Calendar.DAY_OF_MONTH),
        )
    }

    fun format(millis: Long): String =
        java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US)
            .format(Date(millis))
}
