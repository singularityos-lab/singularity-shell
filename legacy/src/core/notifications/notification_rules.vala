using GLib;

namespace Singularity {

    public class AppNotificationPolicy : Object {
        public const string LOCK_SHOW = "show";
        public const string LOCK_HIDE_CONTENT = "hide-content";
        public const string LOCK_HIDE = "hide";
        public const string PRIORITY_NORMAL = "normal";
        public const string PRIORITY_TIME_SENSITIVE = "time-sensitive";
        public const string GROUP_BY_APP = "app";
        public const string GROUP_OFF = "off";
        public const string DELIVERY_IMMEDIATE = "immediate";
        public const string DELIVERY_SUMMARY = "summary";
        public const string ALERT_ALWAYS = "always";
        public const string ALERT_MATCHING = "matching";

        public bool allowed { get; set; default = true; }
        public bool banners { get; set; default = true; }
        public bool sounds { get; set; default = true; }
        public string lock_screen { get; set; default = LOCK_HIDE_CONTENT; }
        public string priority { get; set; default = PRIORITY_NORMAL; }
        public string grouping { get; set; default = GROUP_BY_APP; }
        public string delivery { get; set; default = DELIVERY_IMMEDIATE; }
        public string alert_when { get; set; default = ALERT_ALWAYS; }
        public string[] alert_words { get; set; default = {}; }
        public string[] muted_threads { get; set; default = {}; }

        public bool time_sensitive { get { return priority == PRIORITY_TIME_SENSITIVE; } }
    }

    public class NotificationFacts : Object {
        public string app_key { get; set; default = ""; }
        public string summary { get; set; default = ""; }
        public string body { get; set; default = ""; }
        public uint8 urgency { get; set; default = 1; }
        public bool suppress_sound { get; set; default = false; }
        public bool transient { get; set; default = false; }
        public bool repeated_call { get; set; default = false; }
        public bool muted { get; set; default = false; }
        public string thread { get; set; default = ""; }
    }

    public class NotificationDecision : Object {
        public bool store { get; set; default = true; }
        public bool banner { get; set; default = true; }
        public bool sound { get; set; default = true; }
        public bool silenced { get; set; default = false; }
        public bool held { get; set; default = false; }
        public string quiet_reason { get; set; default = ""; }
        public bool time_sensitive { get; set; default = false; }
        public string lock_screen { get; set; default = AppNotificationPolicy.LOCK_HIDE_CONTENT; }
    }

    public class NotificationRules : Object {
        public static bool breaks_through(FocusMode? focus, AppNotificationPolicy policy, NotificationFacts facts) {
            if (focus == null) return true;
            if (facts.urgency >= 2) return true;
            if (focus.allows_app(facts.app_key)) return true;
            if (focus.allows_sender(facts.summary, facts.body)) return true;
            if (facts.repeated_call && focus.allow_repeated_calls) return true;
            return policy.time_sensitive && focus.allow_time_sensitive;
        }

        public static NotificationDecision decide(AppNotificationPolicy policy, FocusMode? focus, NotificationFacts facts) {
            var d = new NotificationDecision();
            d.time_sensitive = policy.time_sensitive || facts.urgency >= 2;
            d.lock_screen = policy.lock_screen;
            if (!policy.allowed && facts.urgency < 2) {
                d.store = false;
                d.banner = false;
                d.sound = false;
                return d;
            }
            d.silenced = !breaks_through(focus, policy, facts);
            if (d.silenced) d.quiet_reason = "focus";
            if (!d.silenced && facts.urgency < 2) {
                if (facts.thread != "" && facts.thread in policy.muted_threads) {
                    d.silenced = true;
                    d.quiet_reason = "thread";
                } else if (policy.alert_when == AppNotificationPolicy.ALERT_MATCHING && !matches(policy.alert_words, facts)) {
                    d.silenced = true;
                    d.quiet_reason = "rules";
                } else if (policy.delivery == AppNotificationPolicy.DELIVERY_SUMMARY && !policy.time_sensitive) {
                    d.silenced = true;
                    d.held = true;
                    d.quiet_reason = "summary";
                }
            }
            d.banner = !d.silenced && (policy.banners || facts.urgency >= 2);
            d.sound = !d.silenced && policy.sounds && !facts.suppress_sound && !facts.muted;
            d.store = !facts.transient || d.silenced;
            return d;
        }

        public static bool matches(string[] words, NotificationFacts facts) {
            string text = facts.summary + "\n" + facts.body;
            foreach (string w in words) {
                string word = w.strip();
                if (word == "") continue;
                try {
                    var re = new Regex("(?<![\\p{L}\\p{N}])" + Regex.escape_string(word) + "(?![\\p{L}\\p{N}])",
                        RegexCompileFlags.CASELESS);
                    if (re.match(text)) return true;
                } catch (RegexError e) {
                    continue;
                }
            }
            return false;
        }

        public static string thread_of(string summary, string? hint) {
            if (hint != null && hint.strip() != "") return hint.strip();
            return summary.strip();
        }

        public static bool is_call(string? category) {
            if (category == null) return false;
            string c = category.down();
            return c == "call" || c.has_prefix("call.") || c.has_suffix(".call") || c.contains("call.incoming");
        }

        public static string app_key_for(string app_name, string? desktop_entry) {
            string source = desktop_entry != null && desktop_entry.strip() != "" ? desktop_entry.strip() : app_name.strip();
            if (source.has_suffix(".desktop")) source = source.substring(0, source.length - ".desktop".length);
            var sb = new StringBuilder();
            foreach (char c in source.down().to_utf8()) {
                if (c.isalnum()) {
                    sb.append_c(c);
                } else if (sb.len > 0 && sb.str[sb.len - 1] != '-') {
                    sb.append_c('-');
                }
            }
            string key = sb.str;
            while (key.has_suffix("-")) key = key.substring(0, key.length - 1);
            return key == "" ? "unknown" : key;
        }
    }
}
