using Sit;
using Sit.LayerShell;

namespace Singularity {

    public class MonitorOsd : Object {
        private Sit.Window[] _osds = {};

        public void show(Sit.Application app, GLib.List<DisplayManager.Monitor> monitors) {
            hide();
            int idx = 0;
            foreach (var mon in monitors) {
                if (!mon.enabled) { idx++; continue; }
                var win = new Sit.Window();
                win.set_application(app);
                Sit.LayerShell.init_for_window(win);
                Sit.LayerShell.set_layer(win, Sit.LayerShell.Layer.OVERLAY);
                Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.TOP, false);
                Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.BOTTOM, false);
                Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.LEFT, false);
                Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.RIGHT, false);
                var gdk_mon = find_gdk_monitor_by_name(mon.name);
                if (gdk_mon != null) Sit.LayerShell.set_monitor(win, gdk_mon);
                win.add_css_class("singularity");
                win.add_css_class("monitor-osd");
                var lbl = new Sit.Label((idx + 1).to_string());
                lbl.add_css_class("monitor-osd-number");
                win.set_child(lbl);
                win.present();
                _osds += win;
                idx++;
            }
        }

        public void hide() {
            foreach (var w in _osds) w.close();
            _osds = {};
        }

        private Sit.Monitor? find_gdk_monitor_by_name(string name) {
            var display = Sit.Display.get_default();
            if (display == null) return null;
            var mons = display.get_monitors();
            uint n = mons.get_n_items();
            for (uint i = 0; i < n; i++) {
                var mon = (Sit.Monitor) mons.get_item(i);
                if (mon.get_connector() == name) return mon;
            }
            return null;
        }
    }
}
