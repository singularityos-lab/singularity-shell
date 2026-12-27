using GLib;

namespace Singularity {

    public class NotificationDigest : Object {
        public static bool parse_time(string text, out int hour, out int minute) {
            hour = 0;
            minute = 0;
            string[] parts = text.strip().split(":");
            if (parts.length != 2) return false;
            int h = digits(parts[0]);
            int m = digits(parts[1]);
            if (h < 0 || h > 23 || m < 0 || m > 59) return false;
            hour = h;
            minute = m;
            return true;
        }

        private static int digits(string text) {
            string t = text.strip();
            if (t.length == 0 || t.length > 2) return -1;
            int value = 0;
            for (int i = 0; i < t.length; i++) {
                if (!t[i].isdigit()) return -1;
                value = value * 10 + (t[i] - '0');
            }
            return value;
        }

        public static int64 seconds_until(DateTime now, string text) {
            int hour, minute;
            if (!parse_time(text, out hour, out minute)) return -1;
            var at = new DateTime.local(now.get_year(), now.get_month(), now.get_day_of_month(), hour, minute, 0);
            if (at.compare(now) <= 0) at = at.add_days(1);
            return at.difference(now) / TimeSpan.SECOND;
        }

        public static string title(int count) {
            return ngettext("%d notification in your summary", "%d notifications in your summary", (ulong) count).printf(count);
        }

        public static string body(Gee.List<string> apps) {
            if (apps.size == 0) return "";
            if (apps.size == 1) return apps[0];
            if (apps.size == 2) return _("%s and %s").printf(apps[0], apps[1]);
            return _("%s, %s and %d more").printf(apps[0], apps[1], apps.size - 2);
        }
    }
}
