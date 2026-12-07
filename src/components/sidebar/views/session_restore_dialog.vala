using Gtk;
using Gee;

namespace Singularity {

    /**
     * Login-time prompt: "Reopen your previous windows?" with a checklist of
     * the windows from the last session (icon + app name + monitor). The user
     * picks which to restore - nothing is reopened without confirmation.
     */
    public class SessionRestoreDialog : Singularity.Shell.ShellConfirmDialog {
        public delegate void RestoreCallback(Gee.ArrayList<SessionEntry> entries);

        private RestoreCallback _on_restore;

        public SessionRestoreDialog(
            Gtk.Application app,
            Gee.ArrayList<SessionEntry> entries,
            owned RestoreCallback on_restore
        ) {
            base(app, _("Reopen your windows?"), "view-restore-symbolic",
                _("Pick which windows from your last session to restore."),
                _("Reopen"), Singularity.Widgets.ConfirmDialog.ActionStyle.SUGGESTED);
            add_css_class("session-restore-dialog");
            _on_restore = (owned) on_restore;
            has_cancel = false;
            set_secondary(_("Not now"));

            var scroller = new ScrolledWindow();
            scroller.hscrollbar_policy = PolicyType.NEVER;
            scroller.max_content_height = 320;
            scroller.propagate_natural_height = true;
            var group = new Box(Orientation.VERTICAL, 8);
            scroller.set_child(group);
            custom_area.append(scroller);

            foreach (var e in entries) {
                group.append(make_row(e));
            }

            response.connect((r) => {
                if (r == Singularity.Widgets.ConfirmDialog.Response.PRIMARY) _on_restore(entries);
            });
        }

        private Widget make_row(SessionEntry e) {
            var row = new Box(Orientation.HORIZONTAL, 10);
            row.add_css_class("shell-card-row");

            var img = new Image();
            img.pixel_size = 24;
            if (e.gicon != null) img.gicon = e.gicon;
            else img.icon_name = e.icon_name;
            row.append(img);

            var col = new Box(Orientation.VERTICAL, 0);
            col.hexpand = true;
            // Prefer the app's display name; when it is missing or just the raw app_id (e.g. a
            // toplevel the compositor labelled "Unknown-1"), fall back to the live window title
            // so the row is recognisable instead of showing a placeholder.
            string dn = e.name;
            if (dn == "" || dn == e.app_id) dn = (e.title != "" && !e.title.has_prefix("Unknown") ? e.title : e.app_id);
            var name = new Label(dn);
            name.halign = Align.START;
            name.add_css_class("tile-title");
            col.append(name);
            string loc = (e.monitor != "" && !e.monitor.has_prefix("Unknown")) ? e.monitor : "screen";
            if (e.maximized) loc += " (maximized)";
            else if (e.w > 0) loc += " (%dx%d)".printf(e.w, e.h);
            var meta = new Label(loc);
            meta.halign = Align.START;
            meta.add_css_class("tile-subtitle");
            col.append(meta);
            row.append(col);

            var check = new CheckButton();
            check.active = true;
            check.valign = Align.CENTER;
            check.toggled.connect(() => { e.selected = check.active; });
            row.append(check);

            return row;
        }
    }
}
