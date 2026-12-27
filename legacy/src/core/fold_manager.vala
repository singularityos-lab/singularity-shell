namespace Singularity {

    public class FoldManager : Object {
        private const string ACTION_KEY = "fold-close-action";
        private const uint SETTLE_MS = 400;

        private static FoldManager? _instance = null;
        private Fold fold;
        private GLib.Settings settings;
        private uint pending = 0;
        private bool acted_closed = false;
        private GenericArray<void*> tucked = new GenericArray<void*>();

        public bool foldable {
            get { return fold.foldable; }
        }

        public bool inputs_suspended { get; private set; default = false; }

        public static FoldManager get_default() {
            if (_instance == null) _instance = new FoldManager();
            return _instance;
        }

        private FoldManager() {
            fold = Fold.get_default();
            settings = new GLib.Settings("dev.sinty.desktop");
            if (!fold.foldable) return;
            fold.changed.connect((previous) => schedule());
            DisplayManager.get_default().monitors_changed.connect(() => {
                if (!fold.convertible && screens_disagree()) schedule();
            });
            schedule();
        }

        public string close_action() {
            if (!settings.settings_schema.has_key(ACTION_KEY)) return "continue";
            return settings.get_string(ACTION_KEY);
        }

        public bool set_close_action(string id) {
            if (!settings.settings_schema.has_key(ACTION_KEY)) return false;
            var key = settings.settings_schema.get_key(ACTION_KEY);
            if (!key.range_check(new Variant.string(id))) return false;
            return settings.set_string(ACTION_KEY, id);
        }

        public static string[] builtin_keyboards(string listing_path = "/proc/bus/input/devices") {
            string listing;
            try {
                if (!FileUtils.get_contents(listing_path, out listing)) return {};
            } catch (Error e) {
                return {};
            }
            return keyboards_in(listing);
        }

        public static string[] keyboards_in(string listing) {
            string[] found = {};
            foreach (string block in listing.split("\n\n")) {
                string bus = "";
                string name = "";
                foreach (string line in block.split("\n")) {
                    if (line.has_prefix("I: ")) {
                        int at = line.index_of("Bus=");
                        if (at >= 0) bus = line.substring(at + 4, 4);
                    }
                    if (line.has_prefix("N: Name=\"") && line.has_suffix("\"")) {
                        name = line.substring(9, line.length - 10);
                    }
                }
                bool internal_bus = bus == "0011" || bus == "0018" || bus == "001c" || bus == "001C";
                if (!internal_bus || !name.down().contains("keyboard")) continue;
                if (!(name in found)) found += name;
            }
            return found;
        }

        public bool has_close_action() {
            return settings.settings_schema.has_key(ACTION_KEY);
        }

        private void schedule() {
            if (pending != 0) Source.remove(pending);
            pending = Timeout.add(SETTLE_MS, () => {
                pending = 0;
                act();
                return Source.REMOVE;
            });
        }

        private bool folded() {
            return fold.posture == FoldPosture.CLOSED;
        }

        private bool is_inner(DisplayManager.Monitor m) {
            int w = m.current_mode != null ? m.current_mode.width : 0;
            int h = m.current_mode != null ? m.current_mode.height : 0;
            return fold.description.is_inner(m.name ?? "", w, h);
        }

        private bool is_cover(DisplayManager.Monitor m) {
            int w = m.current_mode != null ? m.current_mode.width : 0;
            int h = m.current_mode != null ? m.current_mode.height : 0;
            return fold.description.is_cover(m.name ?? "", w, h);
        }

        private bool has_cover() {
            foreach (var m in DisplayManager.get_default().get_monitors()) {
                if (is_cover(m)) return true;
            }
            return false;
        }

        private bool screens_disagree() {
            bool closed = folded();
            foreach (var m in DisplayManager.get_default().get_monitors()) {
                if (is_inner(m) && m.enabled == closed) return true;
                if (is_cover(m) && m.enabled != closed) return true;
            }
            return false;
        }

        private void act() {
            bool suspend = fold.convertible && fold.posture.is_tablet();
            if (suspend != inputs_suspended) {
                inputs_suspended = suspend;
                debug("FoldManager: built-in keyboard and touchpad %s", suspend ? "off" : "on");
                SystemMonitor.get_default().shortcuts.write_labwc_rc_xml();
            }
            if (fold.convertible) return;
            bool closed = folded();
            string action = close_action();
            if (closed && !has_cover()) action = "suspend";
            bool newly_closed = closed && !acted_closed;
            bool newly_open = !closed && acted_closed;
            acted_closed = closed;
            if (fold.clamshell && newly_closed) tuck_windows();
            if (screens_disagree()) switch_screens(closed);
            if (fold.clamshell && newly_open) {
                Timeout.add(SETTLE_MS, () => {
                    if (!folded()) untuck_windows();
                    return Source.REMOVE;
                });
            }
            if (!newly_closed) return;
            debug("FoldManager: folded, action %s", action);
            switch (action) {
                case "lock":
                    SessionManager.get_default().lock_screen();
                    break;
                case "suspend":
                    SessionManager.get_default().suspend();
                    break;
                default:
                    break;
            }
        }

        private void tuck_windows() {
            tucked = new GenericArray<void*>();
            foreach (var win in AppSystem.get_default().get_windows()) {
                if (win.is_minimized) continue;
                tucked.add(win.handle);
                minimize_window(win.handle);
            }
            debug("FoldManager: %u windows wait for the inner screen", tucked.length);
        }

        private void untuck_windows() {
            var open = new GenericSet<void*>(direct_hash, direct_equal);
            foreach (var win in AppSystem.get_default().get_windows()) open.add(win.handle);
            for (uint i = 0; i < tucked.length; i++) {
                if (open.contains(tucked[i])) unminimize_window(tucked[i]);
            }
            tucked = new GenericArray<void*>();
        }

        private void switch_screens(bool closed) {
            var dm = DisplayManager.get_default();
            bool changed = false;
            foreach (var m in dm.get_monitors()) {
                bool wanted = m.enabled;
                if (is_inner(m)) wanted = !closed;
                if (is_cover(m)) wanted = closed;
                if (wanted == m.enabled) continue;
                m.enabled = wanted;
                changed = true;
            }
            if (!changed) return;
            debug("FoldManager: %s", closed ? "outer screen" : "inner screen");
            dm.apply_configuration();
        }
    }
}
