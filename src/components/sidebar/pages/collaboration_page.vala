using Sit;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class CollaborationPage : SettingsPage {
        private SettingsView view;
        private Singularity.Collab.Client client;
        private StatusPage unavailable;
        private SwitchRow enabled_row;
        private PreferencesGroup providers_group;
        private PreferencesGroup people_group;
        private PreferencesGroup sessions_group;
        private PreferencesGroup history_group;
        private PreferencesGroup internet_group;
        private PreferencesGroup links_group;
        private SwitchRow internet_row;
        private EntryRow relay_row;
        private EntryRow join_row;
        private Button join_btn;
        private string relay_default = "";
        private bool syncing = false;
        private int generation = 0;

        public CollaborationPage(SettingsView view) {
            base(_("Collaboration"));
            this.view = view;
            client = Singularity.Collab.Client.get_default();
            back_btn.visible = true;
            back_clicked.connect(() => view.navigate_to("sharing"));

            unavailable = new StatusPage();
            unavailable.compact = true;
            unavailable.icon_name = "system-users";
            unavailable.title = _("Collaboration Is Not Installed");
            unavailable.description = _("Install Nearby to send things and work together with people around you.");
            unavailable.visible = false;
            add_widget(unavailable);

            var general = new PreferencesGroup(_("Work Together"),
                _("Send notes, tasks and events, and edit documents together with people you trust. Every request has to be accepted."));
            enabled_row = new SwitchRow(_("Collaboration"), _("Paired devices can send you things and invite you"), true);
            enabled_row.switch_btn.notify["active"].connect(() => {
                if (syncing) return;
                client.set_enabled.begin(enabled_row.active, (o, r) => {
                    client.set_enabled.end(r);
                    refresh.begin();
                });
            });
            general.add_row(enabled_row);
            add_group(general);

            internet_group = new PreferencesGroup(_("Over the Internet"),
                _("Invite anyone with a link, even far away. The connection goes through a relay and is encrypted from one device to the other, so the relay never sees what you share."));
            internet_row = new SwitchRow(_("Invitations by Link"), _("You are asked before anyone joins"), true);
            internet_row.switch_btn.notify["active"].connect(() => {
                if (syncing) return;
                string value = internet_row.active ? (relay_row.text.strip() != relay_default ? relay_row.text.strip() : "") : Singularity.Collab.Client.RELAY_OFF;
                apply_relay(value);
            });
            internet_group.add_row(internet_row);
            relay_row = new EntryRow(_("Relay"), "network-server-symbolic");
            relay_row.input_purpose = InputPurpose.URL;
            relay_row.entry_activated.connect(() => {
                string v = relay_row.text.strip();
                apply_relay(v == relay_default ? "" : v);
            });
            internet_group.add_row(relay_row);
            join_row = new EntryRow(_("Join with a Link"), "insert-link-symbolic");
            join_row.input_purpose = InputPurpose.URL;
            join_btn = new Button.with_label(_("Join"));
            join_btn.add_css_class("pill");
            join_btn.valign = Align.CENTER;
            join_btn.sensitive = false;
            join_row.add_suffix(join_btn);
            join_row.entry_changed.connect(() => join_btn.sensitive = Singularity.Collab.Client.looks_like_link(join_row.text));
            join_row.entry_activated.connect(join_link);
            join_btn.clicked.connect(join_link);
            internet_group.add_row(join_row);
            add_group(internet_group);
            links_group = new PreferencesGroup(_("Invitation Links"), null);
            add_group(links_group);

            sessions_group = new PreferencesGroup(_("Active Sessions"), null);
            add_group(sessions_group);
            people_group = new PreferencesGroup(_("People"), _("People reachable now, on every provider."));
            add_group(people_group);
            providers_group = new PreferencesGroup(_("Providers"), _("Ways to reach people. Apps can install more."));
            add_group(providers_group);
            history_group = new PreferencesGroup(_("Recent"), null);
            add_group(history_group);

            client.people_changed.connect(() => refresh.begin());
            client.sessions_changed.connect(() => refresh.begin());
            client.links_changed.connect(() => refresh.begin());
            map.connect(() => {
                refresh.begin();
                client.refresh_people.begin();
            });
            add_search_action(_("Collaboration"), _("Work together with people nearby"), () => view.navigate_to("sharing-collab"));
        }

        private void apply_relay(string value) {
            client.set_relay.begin(value, (o, r) => {
                try {
                    client.set_relay.end(r);
                    relay_row.remove_css_class("error");
                } catch (Error e) {
                    relay_row.add_css_class("error");
                }
                refresh.begin();
            });
        }

        private void join_link() {
            string link = join_row.text.strip();
            if (!Singularity.Collab.Client.looks_like_link(link)) return;
            join_btn.sensitive = false;
            client.join_link.begin(link, (o, r) => {
                try {
                    client.join_link.end(r);
                    join_row.text = "";
                    join_row.remove_css_class("error");
                } catch (Error e) {
                    join_row.add_css_class("error");
                    join_btn.sensitive = true;
                }
                refresh.begin();
            });
        }

        private ActionRow info_row(string title, string? subtitle, string icon) {
            var row = new ActionRow(title, subtitle, icon);
            row.activatable = false;
            return row;
        }

        private async void refresh() {
            int mine = ++generation;
            bool installed = Singularity.Collab.Client.installed();
            bool on = installed && yield client.get_enabled();
            var sessions = installed ? yield client.sessions() : new Gee.ArrayList<Singularity.Collab.SessionInfo>();
            var providers = installed ? yield client.records("ListProviders") : new HashTable<string, Variant>[0];
            var history = installed ? yield client.records("History") : new HashTable<string, Variant>[0];
            var links = installed ? yield client.records("ListLinks") : new HashTable<string, Variant>[0];
            string fallback = "";
            string relay = installed ? yield client.relay(out fallback) : "";
            if (mine != generation) return;
            unavailable.visible = !installed;
            syncing = true;
            enabled_row.active = on;
            syncing = false;
            enabled_row.visible = installed;
            sessions_group.visible = installed && on;
            people_group.visible = installed && on;
            providers_group.visible = installed && on;
            history_group.visible = installed;
            if (!installed) {
                internet_group.visible = false;
                links_group.visible = false;
                return;
            }

            relay_default = fallback;
            bool online = relay != Singularity.Collab.Client.RELAY_OFF && (relay != "" || fallback != "");
            syncing = true;
            internet_row.active = online;
            syncing = false;
            internet_group.visible = on;
            relay_row.placeholder_text = fallback != "" ? fallback : _("wss://relay.example.org");
            if (!relay_row.has_focus) relay_row.text = relay != Singularity.Collab.Client.RELAY_OFF ? relay : "";
            relay_row.sensitive = online;
            join_row.sensitive = online;

            links_group.clear();
            foreach (var l in links) {
                bool hosting = l["hosting"].get_boolean();
                bool used = l["used"].get_boolean();
                bool connected = l["connected"].get_boolean();
                string title = l["title"].get_string();
                string name = l["name"].get_string();
                string subtitle;
                if (hosting && !used) subtitle = _("Waiting for someone to open it");
                else if (hosting) subtitle = connected ? _("%s is connected").printf(name) : _("Used by %s").printf(name);
                else if (used) subtitle = connected ? _("Connected to %s").printf(name) : _("Joined %s, not connected now").printf(name);
                else subtitle = _("Waiting for the host to let you in");
                var row = info_row(title != "" ? title : _("Invitation"), subtitle, "insert-link-symbolic");
                if (l.contains("link")) {
                    string link = l["link"].get_string();
                    var copy = new Button.from_icon_name("edit-copy-symbolic");
                    copy.add_css_class("flat");
                    copy.valign = Align.CENTER;
                    copy.tooltip_text = _("Copy Link");
                    copy.clicked.connect(() => copy.get_clipboard().set_text(link));
                    row.add_suffix(copy);
                }
                var remove = new Button.with_label(hosting && !used ? _("Cancel") : _("Remove"));
                remove.add_css_class("pill");
                remove.valign = Align.CENTER;
                string id = l["id"].get_string();
                remove.clicked.connect(() => {
                    client.remove_link.begin(id, (o, r) => {
                        try {
                            client.remove_link.end(r);
                        } catch (Error e) {
                            warning("collab: %s", e.message);
                        }
                        refresh.begin();
                    });
                });
                row.add_suffix(remove);
                links_group.add_row(row);
            }
            links_group.visible = on && links.length > 0;

            sessions_group.clear();
            foreach (var s in sessions) {
                string subtitle;
                if (!s.hosting) subtitle = _("Shared by %s").printf(s.host_name);
                else if (s.people.length > 0) subtitle = _("Shared by you with %s").printf(string.joinv(", ", s.people));
                else subtitle = _("Shared by you, waiting for people to join");
                var row = info_row(s.title, "%s · %s".printf(Singularity.Collab.Client.kind_label(s.kind), subtitle), "system-users-symbolic");
                var stop = new Button.with_label(s.hosting ? _("Stop") : _("Leave"));
                stop.add_css_class("pill");
                stop.valign = Align.CENTER;
                string sid = s.id;
                stop.clicked.connect(() => {
                    client.leave.begin(sid, (o, r) => {
                        try {
                            client.leave.end(r);
                        } catch (Error e) {
                            warning("collab: %s", e.message);
                        }
                        refresh.begin();
                    });
                });
                row.add_suffix(stop);
                sessions_group.add_row(row);
            }
            sessions_group.visible = on && sessions.size > 0;

            people_group.clear();
            foreach (var p in client.people) {
                string subtitle = p.can_join ? p.provider_name : _("%s, can receive only").printf(p.provider_name);
                people_group.add_row(info_row(p.name, subtitle, p.icon_name));
            }
            if (client.people.size == 0) {
                var row = new ActionRow(_("Nobody Is Reachable"), _("Pair a computer or phone in Connected Devices"), "network-offline-symbolic");
                row.activatable = true;
                var chevron = new Image.from_icon_name("go-next-symbolic");
                chevron.pixel_size = 12;
                chevron.add_css_class("dim-label");
                chevron.valign = Align.CENTER;
                row.add_suffix(chevron);
                row.activated.connect(() => view.navigate_to("connected-devices"));
                people_group.add_row(row);
            }

            providers_group.clear();
            foreach (var p in providers) {
                string name = p.contains("name") ? p["name"].get_string() : "";
                bool builtin = p.contains("builtin") && p["builtin"].get_boolean();
                int n = p.contains("people") ? p["people"].get_int32() : 0;
                string state = ngettext("%d person reachable", "%d people reachable", (ulong) n).printf(n);
                providers_group.add_row(info_row(name, builtin ? _("Built in, %s").printf(state) : state,
                    builtin ? "network-wired-symbolic" : "network-workgroup-symbolic"));
            }

            history_group.clear();
            int shown = 0;
            foreach (var h in history) {
                if (shown++ >= 8) break;
                string title = h["title"].get_string();
                string name = h["name"].get_string();
                bool incoming = h["incoming"].get_boolean();
                bool accepted = h["accepted"].get_boolean();
                var when = new DateTime.from_unix_local(h["time"].get_int64());
                string what = Singularity.Collab.Client.kind_label(h["kind"].get_string());
                string line = incoming
                    ? (accepted ? _("%s from %s").printf(what, name) : _("%s from %s, declined").printf(what, name))
                    : _("%s to %s").printf(what, name);
                history_group.add_row(info_row(title != "" ? title : what, "%s · %s".printf(line, when.format("%x %H:%M")),
                    incoming ? "mail-receive-symbolic" : "mail-send-symbolic"));
            }
            history_group.visible = shown > 0;
        }
    }
}
