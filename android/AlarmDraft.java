package org.flexscript.collie;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.FormatStyle;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Only an explicit, single local time can produce a draft. No Android effects here. */
final class AlarmDraft {
    private static final String DAY = "(today|tomorrow)";
    private static final Pattern REQUEST = Pattern.compile(
        "^(?:please[, ]+)?(?:/alarm|(?:set|create) (?:me )?(?:an? )?alarm|wake me(?: up)?)" +
        "(?: " + DAY + ")?(?: (?:at|for))?(?: " + DAY + ")?(?: (?:at|for))? " +
        "(\\d{1,2})(?:[: ](\\d{2}))? *([ap]\\.? *m\\.?)?" +
        "(?: " + DAY + ")?(?: please)?[.!]?$", Pattern.CASE_INSENSITIVE);
    private static final DateTimeFormatter DISPLAY = DateTimeFormatter.ofPattern("HH:mm", Locale.ROOT);
    final String text;
    final int thread;
    final LocalTime time;
    final LocalDate date;
    final String zone;
    final boolean fixedDay;
    final boolean sent;
    final boolean ambiguous;

    AlarmDraft(String text, int thread, LocalTime time, LocalDate date, String zone,
               boolean fixedDay, boolean sent, boolean ambiguous) {
        this.text = text;
        this.thread = thread;
        this.time = time;
        this.date = date;
        this.zone = zone;
        this.fixedDay = fixedDay;
        this.sent = sent;
        this.ambiguous = ambiguous;
    }

    private static LocalDate next(LocalTime time, ZonedDateTime now) {
        return now.toLocalDate().plusDays(time.isAfter(now.toLocalTime()) ? 0 : 1);
    }

    static AlarmDraft parse(String text, int thread, ZonedDateTime now) {
        String normalized = ClockText.normalize(text).replaceAll(" (\\d{1,2}) oh (\\d)\\b", " $1:0$2");
        Matcher match = REQUEST.matcher(normalized);
        if (!match.matches()) return null;
        String day = null;
        for (int index : new int[]{1, 2, 6}) {
            if (match.group(index) == null) continue;
            if (day != null) return null;
            day = match.group(index);
        }
        int hour = Integer.parseInt(match.group(3));
        int minute = match.group(4) == null ? 0 : Integer.parseInt(match.group(4));
        String meridiem = match.group(5);
        if (minute > 59 || hour > 23) return null;
        if (meridiem != null) {
            if (hour < 1 || hour > 12) return null;
            hour = hour % 12 + (meridiem.toLowerCase(Locale.ROOT).startsWith("p") ? 12 : 0);
        }
        LocalTime time = LocalTime.of(hour, minute);
        LocalDate date = day == null ? next(time, now)
            : now.toLocalDate().plusDays(day.equalsIgnoreCase("tomorrow") ? 1 : 0);
        boolean ambiguous = meridiem == null && match.group(4) == null && hour >= 1 && hour <= 12
                && !normalized.startsWith("/alarm ");
        return new AlarmDraft(text, thread, time, date, now.getZone().getId(), day != null, false, ambiguous);
    }

    AlarmDraft edit(int hour, int minute, ZonedDateTime now) {
        LocalTime changed = LocalTime.of(hour, minute);
        boolean keep = fixedDay && !date.isBefore(now.toLocalDate()) &&
            (date.isAfter(now.toLocalDate()) || changed.isAfter(now.toLocalTime()));
        return new AlarmDraft(text, thread, changed, keep ? date : next(changed, now),
                              now.getZone().getId(), keep, false, false);
    }

    AlarmDraft handedOff() {
        return new AlarmDraft(text, thread, time, date, zone, fixedDay, true, false);
    }

    String clockText() { return DISPLAY.format(time); }

    String dayText(ZonedDateTime now) {
        if (date.equals(now.toLocalDate())) return "Today";
        if (date.equals(now.toLocalDate().plusDays(1))) return "Tomorrow";
        return date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM));
    }

    // ACTION_SET_ALARM takes a time of day, not a calendar date. Never silently
    // request an earlier alarm, a stale draft, or an ambiguous DST transition.
    String issue(ZonedDateTime now) {
        if (sent) return "";
        if (ambiguous) return "AM or PM? Edit the time to confirm.";
        if (!now.getZone().getId().equals(zone)) return "Time zone changed. Review the time again.";
        if (!date.equals(next(time, now))) {
            if (date.atTime(time).isBefore(now.toLocalDateTime()) || date.atTime(time).equals(now.toLocalDateTime()))
                return "This time has passed. Choose a new time.";
            return "Clock would use today. Choose the date in Clock instead.";
        }
        if (now.getZone().getRules().getValidOffsets(date.atTime(time)).size() != 1)
            return "The clocks change at this time. Choose another time.";
        return "";
    }
}
