using Sit;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class CarPage : SettingsPage {
        public const string PAGE = "car";

        private Singularity.Car.Link link;
        private Banner banner;
        private PreferencesGroup pairing_group;
        private PreferencesGroup radios_group;
        private PreferencesGroup trust_group;
        private PreferencesGroup identity_group;
        private PreferencesGroup access_group;
        private SwitchRow official_row;
        private ulong changed_id = 0;
        private bool loading = false;
        private string picked_certificate = "";

        public CarPage(SettingsView view) {
            base(_("Car"));
            link = Singularity.Car.Link.get_default();

            banner = new Banner("", BannerStyle.ERROR);
            banner.icon_name = "dialog-warning-symbolic";
            banner.margin_top = 12;
            banner.visible = false;
            add_widget(banner);

            pairing_group = new PreferencesGroup(_("Pairing Request"), _("Check that the radio shows the same code, then confirm on both."));
            add_group(pairing_group);

            radios_group = new PreferencesGroup(_("Paired Radios"), _("Radios that project this phone without asking again."));
            add_group(radios_group);

            trust_group = new PreferencesGroup(_("Trust"));
            add_group(trust_group);
            official_row = new SwitchRow(_("Sinty Certified Radios Only"), _("Refuse radios whose certificate was not issued by Sinty"));
            official_row.notify["active"].connect(() => {
                if (!loading) set_mode.begin(official_row.active ? "official" : "open");
            });
            trust_group.add_row(official_row);

            identity_group = new PreferencesGroup(_("Certificate"), _("What this phone presents to a radio. Importing your own certificate is at your own responsibility: Sinty does not provide one and cannot check where it comes from."));
            add_group(identity_group);

            access_group = new PreferencesGroup(_("Bluetooth Cars"), _("Cars that asked for your contacts, call history or messages."));
            add_group(access_group);

            changed_id = link.changed.connect(() => refresh.begin());
            refresh.begin();
        }

        public override void dispose() {
            if (changed_id != 0) {
                link.disconnect(changed_id);
                changed_id = 0;
            }
            base.dispose();
        }

        private void fail(Error e) {
            if (e is DBusError) DBusError.strip_remote_error(e);
            banner.title = e.message;
            banner.visible = true;
        }

        private Button suffix_button(string label, bool destructive = false) {
            var b = new Button.with_label(label);
            b.valign = Align.CENTER;
            if (destructive) b.add_css_class("destructive-action");
            return b;
        }

        private string identity_label() {
            switch (link.identity) {
                case "user": return _("Imported by you");
                case "device": return _("Issued to this device by its maker");
                case "generated": return _("Created on this phone");
                default: return _("Not available");
            }
        }

        private async void refresh() {
            loading = true;
            if (!link.available) {
                banner.title = _("The car service is not running.");
                banner.visible = true;
            } else if (banner.title == _("The car service is not running.")) {
                banner.visible = false;
            }
            if (link.available && link.last_refusal != "") {
                banner.title = _("The last connection was refused: %s").printf(link.last_refusal);
                banner.visible = true;
            }

            pairing_group.clear();
            pairing_group.visible = link.pairing_code != "";
            if (link.pairing_code != "") {
                string code = link.pairing_code;
                var row = new ActionRow(code.length == 6 ? code.substring(0, 3) + " " + code.substring(3) : code, link.pairing_name, "sinty-car-symbolic");
                row.activatable = false;
                var refuse = suffix_button(_("Refuse"));
                refuse.clicked.connect(() => link.reject_pairing.begin());
                var pair = suffix_button(_("Pair"));
                pair.add_css_class("suggested-action");
                pair.clicked.connect(() => confirm.begin(code));
                row.add_suffix(refuse);
                row.add_suffix(pair);
                pairing_group.add_row(row);
            }

            radios_group.clear();
            GenericArray<Singularity.Car.Radio> radios;
            try {
                radios = yield link.radios();
            } catch (Error e) {
                radios = new GenericArray<Singularity.Car.Radio>();
            }
            foreach (var r in radios) {
                var row = new ActionRow(r.name, link.connected && link.head_unit.contains(r.name) ? _("Connected") : r.fingerprint.substring(0, 16), "sinty-car-symbolic");
                row.activatable = false;
                var forget = suffix_button(_("Forget"), true);
                string fingerprint = r.fingerprint;
                forget.clicked.connect(() => forget_radio.begin(fingerprint));
                row.add_suffix(forget);
                radios_group.add_row(row);
            }
            if (radios.length == 0) {
                var none = new ActionRow(_("No Radio Is Paired"), _("Connect the phone to a radio with Sinty Car to pair it"));
                none.activatable = false;
                radios_group.add_row(none);
            }

            official_row.active = link.trust_mode == "official";
            trust_group.sensitive = link.available;

            identity_group.clear();
            var current = new ActionRow(link.identity_name != "" ? link.identity_name : _("No Certificate"),
                link.identity_ends != "" ? _("%s, valid until %s").printf(identity_label(), link.identity_ends) : identity_label(), "application-certificate-symbolic");
            current.activatable = false;
            if (link.identity == "user") {
                var remove = suffix_button(_("Remove"), true);
                remove.clicked.connect(() => remove_certificate.begin());
                current.add_suffix(remove);
            }
            identity_group.add_row(current);
            var import = new ActionRow(_("Import A Certificate"), _("Choose the certificate, then its private key"), "document-open-symbolic");
            import.activatable = true;
            import.activated.connect(() => choose_certificate());
            identity_group.add_row(import);
            identity_group.sensitive = link.available;

            access_group.clear();
            GenericArray<Singularity.Car.Access> cars;
            try {
                cars = yield link.cars();
            } catch (Error e) {
                cars = new GenericArray<Singularity.Car.Access>();
            }
            access_group.visible = cars.length > 0;
            foreach (var c in cars) {
                string address = c.address;
                string name = c.name != "" ? c.name : c.address;
                var contacts = new SwitchRow(_("%s: Contacts And Calls").printf(name), c.contacts == "ask" ? _("Asked, not answered yet") : null, c.contacts == "allow");
                contacts.notify["active"].connect(() => {
                    if (!loading) set_access.begin(address, "contacts", contacts.active);
                });
                access_group.add_row(contacts);
                var messages = new SwitchRow(_("%s: Messages").printf(name), c.messages == "ask" ? _("Asked, not answered yet") : null, c.messages == "allow");
                messages.notify["active"].connect(() => {
                    if (!loading) set_access.begin(address, "messages", messages.active);
                });
                access_group.add_row(messages);
            }
            loading = false;
        }

        private async void confirm(string code) {
            try {
                yield link.confirm_pairing(code);
            } catch (Error e) {
                fail(e);
            }
        }

        private async void forget_radio(string fingerprint) {
            try {
                yield link.forget_radio(fingerprint);
            } catch (Error e) {
                fail(e);
            }
            yield refresh();
        }

        private async void set_mode(string mode) {
            banner.visible = false;
            try {
                yield link.use_trust_mode(mode);
            } catch (Error e) {
                fail(e);
            }
        }

        private async void set_access(string address, string kind, bool allow) {
            try {
                yield link.set_access(address, kind, allow ? "allow" : "deny");
            } catch (Error e) {
                fail(e);
            }
        }

        private async void remove_certificate() {
            try {
                yield link.remove_certificate();
            } catch (Error e) {
                fail(e);
            }
            yield refresh();
        }

        private void choose_certificate() {
            var dialog = new FileDialog();
            dialog.title = picked_certificate == "" ? _("Certificate") : _("Private Key");
            dialog.open.begin(get_root() as Sit.Window, null, (o, r) => {
                try {
                    var file = dialog.open.end(r);
                    if (file == null || file.get_path() == null) return;
                    if (picked_certificate == "") {
                        picked_certificate = file.get_path();
                        choose_certificate();
                        return;
                    }
                    string certificate = picked_certificate;
                    picked_certificate = "";
                    import_certificate.begin(certificate, file.get_path());
                } catch (Error e) {
                    picked_certificate = "";
                }
            });
        }

        private async void import_certificate(string certificate_path, string key_path) {
            banner.visible = false;
            try {
                string certificate, key;
                FileUtils.get_contents(certificate_path, out certificate);
                FileUtils.get_contents(key_path, out key);
                yield link.import_certificate(certificate, key);
            } catch (Error e) {
                fail(e);
            }
            yield refresh();
        }
    }
}
