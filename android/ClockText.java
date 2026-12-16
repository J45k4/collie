package org.flexscript.collie;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** English time and duration phrases accepted directly from chat or final speech. */
final class ClockText {
    private static final String[] SMALL = ("zero one two three four five six seven eight nine ten " +
        "eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen").split(" ");
    private static final String[] TENS = "twenty thirty forty fifty sixty seventy eighty ninety".split(" ");
    private static final Pattern TIMER = Pattern.compile(
        "^(?:please[, ]+)?(?:(?:/timer|(?:(?:start|set|create)(?: me)?(?: a)? )?timer)(?: for)? (.+)" +
        "|(?:set|start|create)(?: me)?(?: a)? (.+) timer)$");
    private static final Pattern DIRECT_ASK = Pattern.compile("^(?:can|could|would) you ");
    private static final Pattern PART = Pattern.compile(
        "(\\d{1,5}|an?|half an?) *(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\\b");

    private static int number(String word) {
        for (int i = 0; i < SMALL.length; i++) if (word.equals(SMALL[i])) return i;
        for (int i = 0; i < TENS.length; i++) if (word.equals(TENS[i])) return (i+2) * 10;
        return -1;
    }

    static String normalize(String text) {
        if (text == null || text.length() > 160 || text.indexOf('\n') >= 0 || text.indexOf('\r') >= 0) return "";
        String phrase = text.trim().toLowerCase(Locale.ROOT).replaceAll("[ \\t]+", " ")
            .replaceFirst("^(?:hey )?collie,? ", "");
        // Strip a question mark only on a direct request. The entire remainder
        // must still match, so "Can you explain how to set a timer?" is dictation.
        Matcher direct = DIRECT_ASK.matcher(phrase);
        if (direct.find()) phrase = phrase.substring(direct.end()).replaceFirst("\\?$", "");
        String[] parts = phrase.replaceFirst("[.!]$", "").replaceFirst(",? please$", "")
            .replaceAll("(?<=[a-z0-9])-(?=[a-z])", " ").split(" ");
        StringBuilder out = new StringBuilder();
        for (int i = 0; i < parts.length; i++) {
            if (i > 0) out.append(' ');
            int value = number(parts[i]);
            if (value < 0) { out.append(parts[i]); continue; }
            if (value >= 20 && i + 1 < parts.length) {
                int units = number(parts[i + 1]);
                if (units > 0 && units < 10) { value += units; i++; }
            }
            out.append(value);
        }
        return out.toString();
    }

    static int timerSeconds(String text) {
        Matcher request = TIMER.matcher(normalize(text));
        if (!request.matches()) return 0;
        String duration = request.group(1) == null ? request.group(2) : request.group(1);
        int start = 0, total = 0, prev = Integer.MAX_VALUE;
        Matcher part = PART.matcher(duration);
        while (start < duration.length()) {
            if (!part.region(start, duration.length()).lookingAt()) return 0;
            String value = part.group(1);
            int amount = value.startsWith("a") || value.startsWith("half") ? 1 : Integer.parseInt(value);
            char unit = part.group(2).charAt(0);
            int scale = unit == 'h' ? 3600 : unit == 'm' ? 60 : 1;
            if (amount <= 0 || scale >= prev) return 0;
            if (value.startsWith("half") && scale != 3600) return 0;
            total += value.startsWith("half") ? 1800 : amount * scale;
            if (total > 86400) return 0;
            prev = scale;
            start = part.end();
            if (start == duration.length()) break;
            if (duration.startsWith(" and ", start)) start += 5;
            else if (duration.startsWith(", ", start)) start += 2;
            else if (duration.startsWith(" ", start)) start++;
            else return 0;
            if (start == duration.length()) return 0;
        }
        return total;
    }

    static String duration(int seconds) {
        if (seconds >= 3600)
            return String.format(Locale.ROOT, "%d:%02d:%02d", seconds/3600, seconds/60%60, seconds%60);
        return String.format(Locale.ROOT, "%02d:%02d", seconds/60, seconds%60);
    }

    private ClockText() {}
}
