using Sit;
using Singularity.Widgets;

namespace Singularity {

    public class WifiPasswordDialog : Singularity.Shell.ShellConfirmDialog {
        private Entry password_entry;
        private Label error_label;
        public string? password { get; private set; default = null; }

        public WifiPasswordDialog(string ssid) {
            base((Sit.Application) GLib.Application.get_default(),
                _("Connect to %s").printf(ssid), "network-wireless-symbolic",
                _("Enter the network password."), _("Connect"),
                Singularity.Widgets.ConfirmDialog.ActionStyle.SUGGESTED);
            add_css_class("wifi-password-dialog");

            var entry_box = new Box(Orientation.HORIZONTAL, 6);
            password_entry = new Entry();
            password_entry.placeholder_text = _("Password");
            password_entry.visibility = false;
            password_entry.hexpand = true;
            password_entry.activate.connect(() => activate_primary());
            entry_box.append(password_entry);
            var visibility_btn = new Button.from_icon_name("view-reveal-symbolic");
            visibility_btn.has_frame = false;
            visibility_btn.tooltip_text = _("Show password");
            visibility_btn.clicked.connect(() => {
                password_entry.visibility = !password_entry.visibility;
                visibility_btn.icon_name = password_entry.visibility
                    ? "view-conceal-symbolic"
                    : "view-reveal-symbolic";
            });
            entry_box.append(visibility_btn);
            custom_area.append(entry_box);

            error_label = new Label("");
            error_label.add_css_class("error-label");
            error_label.wrap = true;
            error_label.xalign = 0;
            error_label.visible = false;
            custom_area.append(error_label);

            response.connect((r) => {
                password = r == Singularity.Widgets.ConfirmDialog.Response.PRIMARY ? password_entry.text : null;
            });
        }

        public void show_error(string msg) {
            error_label.label = msg;
            error_label.visible = true;
            present();
        }
    }
}
