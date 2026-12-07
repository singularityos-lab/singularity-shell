using Sit;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class HomePage : SettingsPage {
        public const string PAGE = "smart-home";

        private Home.Hub hub;
        private Banner banner;
        private PreferencesGroup assistant_group;
        private PreferencesGroup matter_group;
        private PreferencesGroup rooms_group;
        private EntryRow address_row;
        private PasswordRow token_row;
        private ActionRow assistant_add;
        private EntryRow server_row;
        private ActionRow server_add;
        private EntryRow code_row;
        private ActionRow code_add;
        private Spinner code_spinner;
        private ulong changed_id = 0;
        private bool busy = false;

        public HomePage(SettingsView view) {
            base(_("Home"));
            hub = Home.Hub.get_default();

            banner = new Banner("", BannerStyle.ERROR);
            banner.icon_name = "dialog-warning-symbolic";
            banner.margin_top = 12;
            banner.visible = false;
            add_widget(banner);

            assistant_group = new PreferencesGroup(_("Home Assistant"), _("Lights, locks, cameras, scenes and rooms of a Home Assistant server. Create a long-lived access token in its profile page."));
            add_group(assistant_group);
            address_row = new EntryRow(_("Address"));
            address_row.text = "http://homeassistant.local:8123";
            token_row = new PasswordRow(_("Access Token"));
            assistant_add = action_row(_("Connect"), () => add_assistant.begin());

            matter_group = new PreferencesGroup(_("Matter"), _("Devices joined to the Matter controller of this home."));
            add_group(matter_group);
            server_row = new EntryRow(_("Controller Address"));
            server_row.text = "ws://127.0.0.1:5580/ws";
            server_add = action_row(_("Use This Controller"), () => add_matter.begin());
            code_row = new EntryRow(_("Pairing Code"));
            code_row.entry_activated.connect(() => commission.begin());
            code_add = action_row(_("Add Device"), () => commission.begin());
            code_spinner = new Spinner();
            code_spinner.visible = false;
            code_add.prepend_suffix(code_spinner);

            rooms_group = new PreferencesGroup(_("Rooms"));
            add_group(rooms_group);

            changed_id = hub.changed.connect(() => refresh.begin());
            refresh.begin();
        }

        public override void dispose() {
            if (changed_id != 0) {
                hub.disconnect(changed_id);
                changed_id = 0;
            }
            base.dispose();
        }

        private delegate void Pressed();

        private ActionRow action_row(string label, owned Pressed pressed) {
            var row = new ActionRow(label, null, "list-add-symbolic");
            row.activatable = true;
            row.activated.connect(() => pressed());
            return row;
        }

        private void fail(Error e) {
            if (e is DBusError) DBusError.strip_remote_error(e);
            string text = e.message;
            if (e is DBusError.ACCESS_DENIED) text = _("Only administrators can change the home hubs.");
            if (e is IOError.NOT_CONNECTED || e is DBusError.SERVICE_UNKNOWN || e is DBusError.NAME_HAS_NO_OWNER)
                text = _("The home service is not running.");
            banner.title = text;
            banner.visible = true;
        }

        private async void refresh() {
            GenericArray<Home.Bridge> bridges;
            try {
                bridges = yield hub.list_bridges();
            } catch (Error e) {
                bridges = new GenericArray<Home.Bridge>();
                if (!hub.available) {
                    banner.title = _("The home service is not running.");
                    banner.visible = true;
                }
            }
            if (hub.available && banner.title == _("The home service is not running.")) banner.visible = false;
            assistant_group.clear();
            matter_group.clear();
            string matter = "";
            foreach (var b in bridges) {
                var row = bridge_row(b);
                if (b.kind == "matter") {
                    matter_group.add_row(row);
                    if (matter == "") matter = b.id;
                } else {
                    assistant_group.add_row(row);
                }
            }
            assistant_group.add_row(address_row);
            assistant_group.add_row(token_row);
            assistant_group.add_row(assistant_add);
            if (matter == "") {
                matter_group.add_row(server_row);
                matter_group.add_row(server_add);
            } else {
                code_row.set_data<string>("bridge", matter);
                matter_group.add_row(code_row);
                matter_group.add_row(code_add);
            }
            assistant_group.sensitive = !busy;
            matter_group.sensitive = !busy;
            rebuild_rooms();
        }

        private ActionRow bridge_row(Home.Bridge b) {
            var row = new ActionRow(b.address, b.status_label, b.kind == "matter" ? "network-wireless-symbolic" : "go-home-symbolic");
            row.activatable = false;
            var remove = new Button.from_icon_name("user-trash-symbolic");
            remove.add_css_class("flat");
            remove.valign = Align.CENTER;
            remove.tooltip_text = _("Remove");
            string id = b.id;
            remove.clicked.connect(() => remove_bridge.begin(id));
            row.add_suffix(remove);
            return row;
        }

        private void rebuild_rooms() {
            rooms_group.clear();
            int unplaced = 0;
            foreach (var d in hub.devices) if (d.room == "") unplaced++;
            foreach (var room in hub.rooms) {
                int count = hub.in_room(room.id).length;
                var row = new ActionRow(room.name, ngettext("%d device", "%d devices", count).printf(count), "go-home-symbolic");
                row.activatable = false;
                rooms_group.add_row(row);
            }
            foreach (var d in hub.devices) {
                if (d.room != "" || !d.id.has_prefix(matter_prefix())) continue;
                rooms_group.add_row(placement_row(d));
            }
            rooms_group.visible = hub.rooms.length > 0 || unplaced > 0;
            if (unplaced > 0 && hub.rooms.length > 0) rooms_group.description = ngettext("%d device is not in a room yet", "%d devices are not in a room yet", unplaced).printf(unplaced);
            else rooms_group.description = "";
        }

        private string matter_prefix() {
            string? id = code_row.get_data<string>("bridge");
            return id != null ? id + ":" : "\x01";
        }

        private Widget placement_row(Home.Device device) {
            string[] names = {};
            foreach (var r in hub.rooms) names += r.name;
            var row = new SelectionRow(device.name, names, "");
            row.selected.connect((name) => {
                hub.move_device.begin(device, name, (o, res) => {
                    try {
                        hub.move_device.end(res);
                    } catch (Error e) {
                        fail(e);
                    }
                });
            });
            return row;
        }

        private void set_busy(bool value) {
            busy = value;
            assistant_group.sensitive = !value;
            matter_group.sensitive = !value;
            code_spinner.visible = value;
            code_spinner.spinning = value;
        }

        private async void add_assistant() {
            string address = address_row.text.strip();
            string token = token_row.text.strip();
            if (address == "" || token == "") {
                banner.title = _("Enter the address of Home Assistant and an access token.");
                banner.visible = true;
                return;
            }
            banner.visible = false;
            set_busy(true);
            try {
                yield hub.add_bridge("homeassistant", address, token);
                token_row.text = "";
            } catch (Error e) {
                fail(e);
            }
            set_busy(false);
            yield refresh();
        }

        private async void add_matter() {
            banner.visible = false;
            set_busy(true);
            try {
                yield hub.add_bridge("matter", server_row.text.strip(), "");
            } catch (Error e) {
                fail(e);
            }
            set_busy(false);
            yield refresh();
        }

        private async void commission() {
            string code = code_row.text.strip().replace("-", "").replace(" ", "");
            string? bridge = code_row.get_data<string>("bridge");
            if (code == "" || bridge == null) return;
            banner.visible = false;
            set_busy(true);
            code_add.subtitle = _("Joining the device, keep it close and powered");
            try {
                yield hub.commission(bridge, code);
                code_row.text = "";
                code_add.subtitle = "";
            } catch (Error e) {
                code_add.subtitle = "";
                fail(e);
            }
            set_busy(false);
            yield refresh();
        }

        private async void remove_bridge(string id) {
            banner.visible = false;
            try {
                yield hub.remove_bridge(id);
            } catch (Error e) {
                fail(e);
            }
            yield refresh();
        }
    }
}
