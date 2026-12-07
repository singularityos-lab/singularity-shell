using Sit;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class PrivacyLogPage : SettingsPage {
        public const string PAGE = "privacy-log";
        private const int DAYS = 30;

        private SettingsView view;
        private Gee.ArrayList<PreferencesGroup> day_groups = new Gee.ArrayList<PreferencesGroup>();
        private PreferencesGroup? empty_group = null;

        public PrivacyLogPage(SettingsView view) {
            base(_("Access Log"));
            this.view = view;
            back_btn.visible = true;
            back_clicked.connect(() => view.navigate_to("privacy"));
            var guard = Privacy.Guard.get_default();
            guard.start();

            var options = new PreferencesGroup(null,
                _("When apps used the camera, the microphone or your location, kept for %d days on this device only.").printf(DAYS));
            var revoke = new SwitchRow(_("Remove Unused Permissions"),
                _("Take back camera, microphone and location from apps not used for 30 days"), guard.auto_revoke);
            revoke.switch_btn.notify["active"].connect(() => guard.choose_auto_revoke(revoke.switch_btn.active));
            options.add_row(revoke);
            var clear = new ActionRow(_("Clear the Log"), null, "edit-clear-all-symbolic");
            clear.activatable = true;
            clear.activated.connect(() => guard.clear_timeline());
            options.add_row(clear);
            add_group(options);

            ulong h = guard.timeline_changed.connect(rebuild);
            destroy.connect(() => guard.disconnect(h));
            rebuild();
        }

        private void rebuild() {
            foreach (var g in day_groups) remove_group(g);
            day_groups.clear();
            if (empty_group != null) remove_group(empty_group);
            empty_group = null;
            var guard = Privacy.Guard.get_default();
            var entries = guard.timeline(get_real_time() - DAYS * TimeSpan.DAY);
            if (entries.size == 0) {
                empty_group = new PreferencesGroup(null);
                empty_group.add_row(new ActionRow(_("Nothing Yet"),
                    _("Apps that use the camera, the microphone or your location show up here."),
                    "preferences-system-privacy-symbolic"));
                add_group(empty_group);
                return;
            }
            PreferencesGroup? group = null;
            string current = "";
            foreach (var e in entries) {
                var when = new DateTime.from_unix_local(e.started / TimeSpan.SECOND);
                string day = day_title(when);
                if (group == null || day != current) {
                    current = day;
                    group = new PreferencesGroup(day);
                    day_groups.add(group);
                    add_group(group);
                }
                group.add_row(entry_row(e, when));
            }
        }

        private static string day_title(DateTime when) {
            var today = new DateTime.now_local();
            if (when.get_year() == today.get_year() && when.get_day_of_year() == today.get_day_of_year()) return _("Today");
            var yesterday = today.add_days(-1);
            if (when.get_year() == yesterday.get_year() && when.get_day_of_year() == yesterday.get_day_of_year()) return _("Yesterday");
            return when.format("%A %e %B").replace("  ", " ");
        }

        private ActionRow entry_row(Privacy.TimelineEntry e, DateTime when) {
            string what = PermissionRows.category_title(e.category);
            string time = when.format("%H:%M");
            string subtitle;
            switch (e.kind) {
                case "unused":
                    subtitle = _("%s taken back at %s, not used for 30 days").printf(what, time);
                    break;
                case "expired":
                    subtitle = _("%s permission ended at %s").printf(what, time);
                    break;
                default:
                    if (e.live) {
                        subtitle = _("%s since %s, in use now").printf(what, time);
                    } else if (e.ended - e.started < TimeSpan.MINUTE) {
                        subtitle = _("%s at %s").printf(what, time);
                    } else {
                        var end = new DateTime.from_unix_local(e.ended / TimeSpan.SECOND);
                        subtitle = _("%s from %s to %s").printf(what, time, end.format("%H:%M"));
                    }
                    break;
            }
            var row = new ActionRow(Privacy.Guard.get_default().label(e.app_id), subtitle);
            row.add_prefix(PermissionRows.app_icon(e.app_id));
            var icon = new Image.from_icon_name(PermissionRows.category_icon(e.category));
            icon.add_css_class(e.live ? "accent" : "dim-label");
            row.add_suffix(icon);
            if (PermissionRows.app_info_for(e.app_id) != null) {
                row.activatable = true;
                string target = e.app_id;
                row.activated.connect(() => PermissionRows.open_app(view, target, PAGE));
            }
            return row;
        }
    }
}
