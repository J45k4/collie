package org.flexscript.collie;

import java.time.ZonedDateTime;

public final class AlarmDraftTest {
    private static void check(boolean value, String test) {
        if (!value) throw new AssertionError(test);
    }
    public static void main(String[] args) {
        ZonedDateTime now = ZonedDateTime.parse("2026-12-15T09:41:06+02:00[Europe/Helsinki]");
        AlarmDraft d = AlarmDraft.parse("Wake me at 7:30 tomorrow.", 17, now);
        check(d.thread == 17 && "Tomorrow".equals(d.dayText(now)) && "07:30".equals(d.clockText()), "morning");
        check(d.issue(now).isEmpty() && !d.sent && d.handedOff().sent, "only next occurrence is eligible");
        check(!d.issue(now.plusDays(2)).isEmpty(), "stale after sleep");
        check(!d.issue(now.withZoneSameInstant(java.time.ZoneId.of("Europe/Paris"))).isEmpty(), "zone changed");
        check(!d.edit(15, 30, now).issue(now).isEmpty(), "editing preserves explicit day");
        check(!AlarmDraft.parse("set an alarm for tomorrow at 18:20", 0, now).issue(now).isEmpty(), "would ring today");
        check(!AlarmDraft.parse("set alarm for today at 7:30 AM", 0, now).issue(now).isEmpty(), "past");
        check("19:30".equals(AlarmDraft.parse("SET ALARM for 7:30 pm", 0, now).clockText()), "PM");
        check("00:00".equals(AlarmDraft.parse("wake me up at 12am", 0, now).clockText()), "midnight");
        check("12:00".equals(AlarmDraft.parse("/alarm 12 p.m.", 0, now).clockText()), "noon");
        check("Today".equals(AlarmDraft.parse("Please set an alarm at 19:25!", 0, now).dayText(now)), "next today");
        check("07:30".equals(AlarmDraft.parse("Wake me up at seven thirty a.m.", 0, now).clockText()), "spoken morning");
        check("19:05".equals(AlarmDraft.parse("Set an alarm for seven oh five PM", 0, now).clockText()), "spoken PM");
        check("19:05".equals(AlarmDraft.parse("Hey Collie, could you please wake me up at seven oh five pm?", 0, now).clockText()), "direct ask");
        check("07:30".equals(AlarmDraft.parse("Create an alarm for 7:30 AM", 0, now).clockText()), "create alarm");
        check(!AlarmDraft.parse("Wake me up at seven", 0, now).issue(now).isEmpty(), "bare ambiguous hour");
        check(AlarmDraft.parse("Wake me up at seven", 0, now).edit(7, 0, now).issue(now).isEmpty(), "edit confirms hour");
        check(ClockText.timerSeconds("Start a 25-minute timer.") == 1500, "timer");
        check(ClockText.timerSeconds("Set a timer for five minutes") == 300, "spoken duration");
        check(ClockText.timerSeconds("Collie, create a five-minute timer.") == 300, "addressed request");
        check(ClockText.timerSeconds("Can you start a timer for ten seconds, please?") == 10, "direct request");
        check(ClockText.timerSeconds("Set me a timer for one hour and twenty-five minutes and 30 seconds") == 5130, "compound");
        check(ClockText.timerSeconds("Start a timer for half an hour") == 1800, "half hour");
        check(ClockText.timerSeconds("Set a timer for an hour, please!") == 3600, "an hour");
        check(ClockText.timerSeconds("/timer 90s") == 90, "shortcut");
        check(ClockText.timerSeconds("/timer 24h") == 86400, "upper bound");
        check("01:30".equals(ClockText.duration(90)) && "1:30:01".equals(ClockText.duration(5401)), "display");
        for (String invalid : new String[]{"stop a timer", "Set a timer for -5 minutes", "/timer 0 seconds",
                "Set a timer for ten", "/timer 86401s", "Start a timer for 10 minutes and 15 minutes",
                "Do not start a timer for 2 minutes", "Set a timer for ten minutes and ring my phone",
                "Set a timer for 5 minutes\nmore", "start a 25 minute focus timer", "timer 1 minute or 2 minutes",
                "Can you show me how to set a timer for 30 minutes?", "set a timer for 60 minutes and",
                "Hey Collie, can you explain timers?", "Set a timer for ten seconds?", "Could you not set a timer for five seconds?"}) {
            check(ClockText.timerSeconds(invalid) == 0, "must not dispatch " + invalid);
        }
        for (String invalid : new String[]{"not an alarm", "How do I set an alarm for 7?",
                "set alarm for 24:00", "set alarm for 8:77", "set alarm for 23 pm", "set alarm for 0am",
                "wake me up", "wake me at 7 and 9", "set alarm at 8 every day", "wake me today at 8 tomorrow",
                "set alarm for 8\nmore text", "set alarm at 6:1"}) {
            check(AlarmDraft.parse(invalid, 0, now) == null, "must not intercept " + invalid);
        }
        for (String evening : new String[]{"2026-03-28T21:00:00+02:00", "2026-10-24T21:00:00+03:00"}) {
            ZonedDateTime beforeChange = ZonedDateTime.parse(evening + "[Europe/Helsinki]");
            check(!AlarmDraft.parse("/alarm 03:15", 0, beforeChange).issue(beforeChange).isEmpty(), "DST gap or overlap");
        }
        System.out.println("PASS typed and spoken alarms and timers, invalid requests, time zones, stale dates and DST");
    }
}
