namespace Singularity {

    public class OrientationManager : Object {
        private const string LOCK_KEY = "orientation-lock";
        private const string POWER_NAME = "dev.sinty.Power1";
        private const string POWER_PATH = "/dev/sinty/Power1";

        private static OrientationManager? _instance = null;
        private GLib.Settings settings;
        private DBusConnection? system = null;
        private bool claimed = false;
        private bool claiming = false;
        private string orientation = "undefined";
        private HashTable<string, int> base_transforms = new HashTable<string, int>(str_hash, str_equal);

        public bool available { get; private set; default = false; }

        public bool locked {
            get {
                if (!settings.settings_schema.has_key(LOCK_KEY)) return false;
                return settings.get_boolean(LOCK_KEY);
            }
            set {
                if (!settings.settings_schema.has_key(LOCK_KEY)) return;
                settings.set_boolean(LOCK_KEY, value);
            }
        }

        public static OrientationManager get_default() {
            if (_instance == null) _instance = new OrientationManager();
            return _instance;
        }

        private OrientationManager() {
            settings = new GLib.Settings("dev.sinty.desktop");
            if (settings.settings_schema.has_key(LOCK_KEY)) {
                settings.changed[LOCK_KEY].connect(() => {
                    notify_property("locked");
                    sync();
                });
            }
            FormFactor.get_default().changed.connect(() => sync());
            Fold.get_default().changed.connect(() => sync());
            DisplayManager.get_default().monitors_changed.connect(() => {
                if (claimed) rotate();
            });
            watch.begin();
        }

        public static int transform_for(string orientation) {
            switch (orientation) {
                case "left-up": return 1;
                case "bottom-up": return 2;
                case "right-up": return 3;
                default: return 0;
            }
        }

        public static int composed(int base_transform, int turn) {
            int flipped = base_transform >= 4 ? 4 : 0;
            return flipped + (base_transform - flipped + turn) % 4;
        }

        private bool wanted() {
            if (!available || locked) return false;
            var kind = FormFactor.get_default().kind;
            return kind == FormFactorKind.TABLET || kind == FormFactorKind.PHONE;
        }

        private async void watch() {
            try {
                system = yield Bus.get(BusType.SYSTEM);
            } catch (Error e) {
                return;
            }
            system.signal_subscribe(POWER_NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                POWER_PATH, null, DBusSignalFlags.NONE, (conn, sender, path, iface, member, args) => {
                    var changed = args.get_child_value(1);
                    var has = changed.lookup_value("HasAccelerometer", VariantType.BOOLEAN);
                    if (has != null && has.get_boolean() != available) {
                        available = has.get_boolean();
                        sync();
                    }
                    var turned = changed.lookup_value("Orientation", VariantType.STRING);
                    if (turned != null) changed_to(turned.get_string());
                });
            var has = yield property("HasAccelerometer");
            available = has != null && has.is_of_type(VariantType.BOOLEAN) && has.get_boolean();
            sync();
        }

        private async Variant? property(string name) {
            try {
                var reply = yield system.call(POWER_NAME, POWER_PATH, "org.freedesktop.DBus.Properties", "Get",
                    new Variant("(ss)", POWER_NAME, name), new VariantType("(v)"), DBusCallFlags.NO_AUTO_START, 5000);
                return reply.get_child_value(0).get_variant();
            } catch (Error e) {
                return null;
            }
        }

        private void sync() {
            if (system == null || claiming) return;
            bool want = wanted();
            if (want && !claimed) {
                claim.begin();
                return;
            }
            if (!want && claimed) release.begin();
        }

        private async void claim() {
            claiming = true;
            try {
                yield system.call(POWER_NAME, POWER_PATH, POWER_NAME, "ClaimOrientation", null, null,
                    DBusCallFlags.NO_AUTO_START, 5000);
                claimed = true;
                remember_base();
                var now = yield property("Orientation");
                if (now != null && now.is_of_type(VariantType.STRING)) changed_to(now.get_string());
            } catch (Error e) {
                debug("OrientationManager: %s", e.message);
            }
            claiming = false;
            if (claimed != wanted()) sync();
        }

        private async void release() {
            claiming = true;
            claimed = false;
            orientation = "undefined";
            restore_base();
            try {
                yield system.call(POWER_NAME, POWER_PATH, POWER_NAME, "ReleaseOrientation", null, null,
                    DBusCallFlags.NO_AUTO_START, 5000);
            } catch (Error e) {
                debug("OrientationManager: %s", e.message);
            }
            claiming = false;
            if (claimed != wanted()) sync();
        }

        private void changed_to(string next) {
            if (!claimed || next == "undefined" || next == orientation) return;
            orientation = next;
            rotate();
        }

        private bool is_panel(DisplayManager.Monitor m) {
            if (FoldDescription.is_builtin(m.name ?? "")) return true;
            var fold = Fold.get_default();
            if (!fold.foldable) return false;
            int w = m.current_mode != null ? m.current_mode.width : 0;
            int h = m.current_mode != null ? m.current_mode.height : 0;
            return fold.description.is_inner(m.name ?? "", w, h) || fold.description.is_cover(m.name ?? "", w, h);
        }

        private void remember_base() {
            base_transforms.remove_all();
            foreach (var m in DisplayManager.get_default().get_monitors()) {
                if (is_panel(m)) base_transforms.insert(m.name, m.transform);
            }
        }

        private void rotate() {
            if (orientation == "undefined") return;
            var dm = DisplayManager.get_default();
            bool changed = false;
            foreach (var m in dm.get_monitors()) {
                if (!is_panel(m) || !m.enabled) continue;
                if (!base_transforms.contains(m.name)) base_transforms.insert(m.name, m.transform);
                int wanted_transform = composed(base_transforms.get(m.name), transform_for(orientation));
                if (m.transform == wanted_transform) continue;
                m.transform = wanted_transform;
                changed = true;
            }
            if (!changed) return;
            debug("OrientationManager: %s", orientation);
            dm.apply_configuration();
        }

        private void restore_base() {
            var dm = DisplayManager.get_default();
            bool changed = false;
            foreach (var m in dm.get_monitors()) {
                if (!base_transforms.contains(m.name)) continue;
                int original = base_transforms.get(m.name);
                if (m.transform == original) continue;
                m.transform = original;
                changed = true;
            }
            base_transforms.remove_all();
            if (changed) dm.apply_configuration();
        }
    }
}
