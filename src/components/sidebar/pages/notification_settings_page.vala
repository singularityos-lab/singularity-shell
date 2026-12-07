using Sit;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class NotificationSettingsPage : SettingsPage {
        private SettingsView view;
        private PreferencesGroup focus_group;
        private PreferencesGroup apps_group;
        private PreferencesGroup? summary = null;
        private AppNotificationSettings store;
        private Gee.ArrayList<ulong> _focus_handlers = new Gee.ArrayList<ulong>();

        public NotificationSettingsPage(SettingsView view) {
            base(_("Notifications"));
            this.view = view;
            store = AppNotificationSettings.get_default();
            back_clicked.connect(() => view.go_home());

            if (!store.available) {
                var missing = new StatusPage();
                missing.icon_name = "preferences-system-notifications";
                missing.title = _("Notification Settings Unavailable");
                missing.description = _("The notification settings schema is not installed on this system.");
                add_widget(missing);
                return;
            }

            focus_group = new PreferencesGroup(_("Focus"),
                _("Silence notifications while you work, sleep or play. Silenced notifications wait quietly in the notification centre."));
            add_group(focus_group);

            var history = new PreferencesGroup(_("Notification Centre"));
            history.add_row(retention_row());
            var sounds = new SwitchRow(_("Sounds"), _("Play a sound for apps that allow it"));
            store.settings.bind("sounds-enabled", sounds.switch_btn, "active", SettingsBindFlags.DEFAULT);
            history.add_row(sounds);
            var lock_row = new SwitchRow(_("Show on Lock Screen"), _("Each app chooses whether its content is shown"));
            store.settings.bind("lock-screen-enabled", lock_row.switch_btn, "active", SettingsBindFlags.DEFAULT);
            history.add_row(lock_row);
            if (store.settings.settings_schema.has_key("sound-on-active-device")) {
                var where = new SwitchRow(_("Sound Only Where You Are"),
                    _("Stay silent here while you use another of your devices nearby"));
                store.settings.bind("sound-on-active-device", where.switch_btn, "active", SettingsBindFlags.DEFAULT);
                history.add_row(where);
            }
            add_group(history);

            if (store.settings.settings_schema.has_key("digest-times")) {
                summary = new PreferencesGroup(_("Scheduled Summary"),
                    _("Apps set to the summary wait quietly in the notification centre and are announced together at these times."));
                add_group(summary);
                rebuild_summary();
                ulong sh = store.settings.changed["digest-times"].connect(() => {
                    if (store.settings.get_strv("digest-times").length != summary_rows) rebuild_summary();
                });
                destroy.connect(() => store.settings.disconnect(sh));
            }

            var form = Singularity.FormFactor.get_default().kind;
            if (form == Singularity.FormFactorKind.PHONE || form == Singularity.FormFactorKind.TABLET) {
                var hub_group = new PreferencesGroup(_("Hub"));
                var hub_page = new HubPage(view);
                hub_page.back_btn.visible = true;
                hub_page.back_clicked.connect(() => view.navigate_to("notifications"));
                var subpages = new SettingsSubpages(view, this, "notifications");
                hub_group.add_row(subpages.link(_("Hub"), _("Messages, mail and calls in one list"), "mail-inbox-symbolic", hub_page, "hub"));
                add_group(hub_group);
            }

            apps_group = new PreferencesGroup(_("Apps"),
                _("Apps appear here once they send a notification."));
            add_group(apps_group);

            var focus = FocusManager.get_default();
            _focus_handlers.add(focus.changed.connect(rebuild_focus));
            _focus_handlers.add(focus.modes_changed.connect(rebuild_focus));
            ulong apps_handler = store.apps_changed.connect(rebuild_apps);
            destroy.connect(() => {
                foreach (ulong h in _focus_handlers) focus.disconnect(h);
                store.disconnect(apps_handler);
            });
            rebuild_focus();
            rebuild_apps();

            foreach (var mode in focus.modes.modes) {
                if (mode.id != FocusMode.DO_NOT_DISTURB) continue;
                string id = mode.id;
                add_search_action(FocusManager.display_name(mode), _("Focus mode"), () => open_mode(id));
            }
        }

        private int summary_rows = -1;

        private void rebuild_summary() {
            var group = summary;
            group.clear();
            string[] times = store.settings.get_strv("digest-times");
            for (int i = 0; i < times.length; i++) {
                int index = i;
                var row = new ActionRow(_("Summary %d").printf(i + 1));
                var picker = new TimePicker(times[i]);
                picker.valign = Align.CENTER;
                picker.changed.connect(() => {
                    string[] now = store.settings.get_strv("digest-times");
                    if (index >= now.length) return;
                    now[index] = picker.time;
                    store.settings.set_strv("digest-times", now);
                });
                row.add_suffix(picker);
                var remove = new Button.from_icon_name("user-trash-symbolic");
                remove.has_frame = false;
                remove.valign = Align.CENTER;
                remove.tooltip_text = _("Remove");
                remove.clicked.connect(() => {
                    string[] now = store.settings.get_strv("digest-times");
                    string[] kept = {};
                    for (int j = 0; j < now.length; j++) {
                        if (j != index) kept += now[j];
                    }
                    store.settings.set_strv("digest-times", kept);
                });
                row.add_suffix(remove);
                group.add_row(row);
            }
            if (times.length < 6) {
                var add = new ActionRow(_("Add a Summary"), null, "list-add-symbolic");
                add.activatable = true;
                add.activated.connect(() => {
                    string[] now = store.settings.get_strv("digest-times");
                    now += "08:00";
                    store.settings.set_strv("digest-times", now);
                });
                group.add_row(add);
            }
            summary_rows = times.length;
        }

        private SelectionRow retention_row() {
            int[] days = { 0, 1, 7, 30 };
            string[] labels = { _("Until Restart"), _("1 Day"), _("1 Week"), _("1 Month") };
            var options = new Gee.ArrayList<Singularity.Core.AppSettingOption>();
            for (int i = 0; i < days.length; i++) {
                var o = new Singularity.Core.AppSettingOption();
                o.id = days[i].to_string();
                o.label = labels[i];
                options.add(o);
            }
            var row = new SelectionRow.with_options(_("Keep History"), options,
                store.settings.get_int("history-retention-days").to_string());
            row.subtitle = _("Notifications stay in the centre after a restart for this long");
            row.selected.connect((id) => store.settings.set_int("history-retention-days", int.parse(id)));
            ulong h = store.settings.changed["history-retention-days"].connect(() => {
                row.current_value = store.settings.get_int("history-retention-days").to_string();
            });
            row.destroy.connect(() => store.settings.disconnect(h));
            return row;
        }

        public static string mode_summary(FocusMode mode) {
            var state = FocusManager.get_default().state;
            if (state.active && state.mode.id == mode.id) return FocusManager.reason_label(state.reason);
            string[] parts = {};
            int enabled = 0;
            foreach (var s in mode.schedules) {
                if (s.enabled) enabled++;
            }
            if (enabled > 0) parts += ngettext("%d schedule", "%d schedules", enabled).printf(enabled);
            if (mode.while_presenting) parts += _("when presenting");
            if (mode.while_fullscreen) parts += _("in full screen");
            if (parts.length == 0) return _("Off");
            return _("Off, turns on by itself: %s").printf(string.joinv(", ", parts));
        }

        private void rebuild_focus() {
            focus_group.clear();
            foreach (var mode in FocusManager.get_default().modes.modes) {
                if (mode.id != FocusMode.DO_NOT_DISTURB) continue;
                var row = new ActionRow(FocusManager.display_name(mode), mode_summary(mode), mode.icon_name);
                row.activatable = true;
                var state = FocusManager.get_default().state;
                if (state.active && state.mode.id == mode.id) {
                    var on = new Label(_("On"));
                    on.add_css_class("focus-on-label");
                    on.valign = Align.CENTER;
                    row.add_suffix(on);
                }
                row.add_suffix(chevron());
                string id = mode.id;
                row.activated.connect(() => open_mode(id));
                focus_group.add_row(row);
            }
            var profiles_row = new ActionRow(_("Profiles"),
                _("Work, Evening, Game, Presentation, Sleep and your own, each with who can disturb you"), "focus-custom-symbolic");
            profiles_row.activatable = true;
            profiles_row.add_suffix(chevron());
            profiles_row.activated.connect(() => view.navigate_to("profiles"));
            focus_group.add_row(profiles_row);
        }

        private void open_mode(string id) {
            var mode = FocusManager.get_default().modes.find(id);
            if (mode == null) return;
            view.open_subpage(new FocusModePage(view, mode), "focus-mode");
        }

        public static string app_summary(AppNotificationPolicy p) {
            if (!p.allowed) return _("Off");
            string[] parts = {};
            if (p.banners) parts += _("Banners");
            if (p.sounds) parts += _("Sounds");
            if (p.time_sensitive) parts += _("Time-sensitive");
            if (parts.length == 0) return _("Notification centre only");
            return string.joinv(", ", parts);
        }

        private void rebuild_apps() {
            apps_group.clear();
            string[] keys = store.known_apps();
            if (keys.length == 0) {
                var empty = new ActionRow(_("No Apps Yet"),
                    _("Apps that send notifications show up here, each with its own settings."),
                    "preferences-system-notifications-symbolic");
                apps_group.add_row(empty);
                return;
            }
            var sorted = new Gee.ArrayList<string>();
            foreach (string k in keys) sorted.add(k);
            sorted.sort((a, b) => store.display_name(a).collate(store.display_name(b)));
            foreach (string key in sorted) {
                var row = new ActionRow(store.display_name(key), app_summary(store.policy_for(key)));
                row.activatable = true;
                var img = new Image();
                img.pixel_size = 24;
                img.margin_end = 8;
                var gicon = store.icon_for(key);
                if (gicon != null) img.gicon = gicon;
                else img.icon_name = "application-x-executable";
                row.add_prefix(img);
                row.add_suffix(chevron());
                string k = key;
                row.activated.connect(() => view.open_subpage(new NotificationAppPage(view, k), "notification-app"));
                ulong h = store.app_changed.connect((changed) => {
                    if (changed == k) row.subtitle = app_summary(store.policy_for(k));
                });
                row.destroy.connect(() => store.disconnect(h));
                apps_group.add_row(row);
            }
        }

        public static Image chevron() {
            var c = new Image.from_icon_name("go-next-symbolic");
            c.pixel_size = 12;
            c.add_css_class("dim-label");
            c.valign = Align.CENTER;
            return c;
        }
    }

    public class NotificationAppPage : SettingsPage {
        public NotificationAppPage(SettingsView view, string key) {
            var store = AppNotificationSettings.get_default();
            base(store.display_name(key));
            back_btn.visible = true;
            back_clicked.connect(() => view.navigate_to("notifications"));
            var s = store.for_app(key);

            var delivery = new PreferencesGroup(_("Delivery"));
            var allow = new SwitchRow(_("Allow Notifications"), _("Turned off, the app cannot notify you at all"));
            s.bind("enabled", allow.switch_btn, "active", SettingsBindFlags.DEFAULT);
            delivery.add_row(allow);
            var banners = new SwitchRow(_("Banners"), _("Show a banner on screen when a notification arrives"));
            s.bind("show-banners", banners.switch_btn, "active", SettingsBindFlags.DEFAULT);
            delivery.add_row(banners);
            var sounds = new SwitchRow(_("Sounds"), _("Play a sound when a notification arrives"));
            s.bind("sounds", sounds.switch_btn, "active", SettingsBindFlags.DEFAULT);
            delivery.add_row(sounds);
            bool extended = s.settings_schema.has_key("delivery");
            if (extended) {
                delivery.add_row(choice(s, "delivery", _("When"),
                    { "immediate", "summary" },
                    { _("Right Away"), _("In the Scheduled Summary") },
                    { _("Every notification is announced when it arrives"),
                      _("Notifications wait quietly and are announced at the summary times, urgent ones still come through") }));
            }
            add_group(delivery);

            PreferencesGroup? alerts = null;
            if (extended) {
                alerts = new PreferencesGroup(_("Alerts"),
                    _("Notifications that do not alert still reach the notification centre, quietly."));
                alerts.add_row(choice(s, "alert-when", _("Alert For"),
                    { "always", "matching" },
                    { _("Every Notification"), _("Only Matching Words") },
                    { _("Each notification shows a banner and plays a sound"),
                      _("Only notifications that contain one of your words alert you") }));
                var name = new SwitchRow(_("My Name"), _("Notifications that mention %s alert you").printf(Environment.get_real_name()));
                s.bind("alert-my-name", name.switch_btn, "active", SettingsBindFlags.DEFAULT);
                alerts.add_row(name);
                var words = new EntryRow(_("Words"));
                words.placeholder_text = _("Words separated by commas");
                words.text = string.joinv(", ", s.get_strv("alert-words"));
                words.entry_changed.connect(() => {
                    string[] list = {};
                    foreach (string w in words.text.split(",")) {
                        if (w.strip() != "") list += w.strip();
                    }
                    s.set_strv("alert-words", list);
                });
                alerts.add_row(words);
                add_group(alerts);
                s.changed["alert-when"].connect(() => sync_rules(s, name, words));
                sync_rules(s, name, words);

                var muted = new PreferencesGroup(_("Muted Conversations"),
                    _("Mute a conversation from its notification in the notification centre."));
                add_group(muted);
                fill_muted(s, muted);
                s.changed["muted-threads"].connect(() => fill_muted(s, muted));
            }

            var more = new PreferencesGroup(_("Privacy and Priority"));
            more.add_row(choice(s, "lock-screen", _("Lock Screen"),
                { "show", "hide-content", "hide" },
                { _("Show Content"), _("Hide Content"), _("Do Not Show") },
                { _("Title and text are visible while locked"), _("Only the app name is visible"), _("Nothing from this app while locked") }));
            more.add_row(choice(s, "priority", _("Priority"),
                { "normal", "time-sensitive" },
                { _("Normal"), _("Time-Sensitive") },
                { _("Waits while a Focus mode is on"), _("Comes through Focus modes that allow it") }));
            more.add_row(choice(s, "grouping", _("Grouping"),
                { "app", "off" },
                { _("Stack by App"), _("Off") },
                { _("Notifications from this app share one stack"), _("Every notification is shown on its own") }));
            add_group(more);

            s.changed["enabled"].connect(() => sync_sensitivity(s, banners, sounds, more));
            sync_sensitivity(s, banners, sounds, more);
        }

        private static void sync_rules(GLib.Settings s, Widget name, Widget words) {
            bool on = s.get_string("alert-when") == "matching";
            name.sensitive = on;
            words.sensitive = on;
        }

        private static void fill_muted(GLib.Settings s, PreferencesGroup group) {
            group.clear();
            string[] threads = s.get_strv("muted-threads");
            if (threads.length == 0) {
                group.add_row(new ActionRow(_("No Muted Conversations"), null, "notifications-disabled-symbolic"));
                return;
            }
            foreach (string t in threads) {
                string thread = t;
                var row = new ActionRow(thread, null, "notifications-disabled-symbolic");
                var unmute = new Button.with_label(_("Unmute"));
                unmute.valign = Align.CENTER;
                unmute.clicked.connect(() => {
                    string[] kept = {};
                    foreach (string x in s.get_strv("muted-threads")) {
                        if (x != thread) kept += x;
                    }
                    s.set_strv("muted-threads", kept);
                });
                row.add_suffix(unmute);
                group.add_row(row);
            }
        }

        private static void sync_sensitivity(GLib.Settings s, Widget a, Widget b, Widget c) {
            bool on = s.get_boolean("enabled");
            a.sensitive = on;
            b.sensitive = on;
            c.sensitive = on;
        }

        private static SelectionRow choice(GLib.Settings s, string key, string title, string[] ids, string[] labels,
                                           string?[] subtitles) {
            var options = new Gee.ArrayList<Singularity.Core.AppSettingOption>();
            for (int i = 0; i < ids.length; i++) {
                var o = new Singularity.Core.AppSettingOption();
                o.id = ids[i];
                o.label = labels[i];
                o.subtitle = subtitles[i];
                options.add(o);
            }
            var row = new SelectionRow.with_options(title, options, s.get_string(key));
            row.selected.connect((id) => s.set_string(key, id));
            ulong h = s.changed[key].connect(() => row.current_value = s.get_string(key));
            row.destroy.connect(() => s.disconnect(h));
            return row;
        }
    }
}
