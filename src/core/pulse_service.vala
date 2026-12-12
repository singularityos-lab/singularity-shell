namespace Singularity {

    public class PulseService : Object {
        public const string SCHEMA = "dev.sinty.desktop.pulse";
        public const string KIND_APP = "app";
        public const string KIND_SHORTCUT = "shortcut";
        public const string KIND_MODE = "mode";

        private static PulseService? instance = null;

        public Pulse.Recognizer recognizer { get; default = new Pulse.Recognizer(); }
        public Pulse.Store store { get; default = Pulse.Store.get_default(); }
        public Pulse.Stroke stroke { get; private set; }
        public bool supported { get; private set; default = false; }
        public bool enabled { get; private set; default = false; }
        public bool recording { get; private set; default = false; }

        public signal void stroke_began();
        public signal void stroke_ended(Pulse.Match? match, bool cancelled);
        public signal void recorded(Pulse.Point[] points);

        private GLib.Settings? settings = null;
        private Sit.Application? app = null;

        public static PulseService get_default() {
            if (instance == null) instance = new PulseService();
            return instance;
        }

        construct {
            stroke = new Pulse.Stroke(recognizer);
            stroke.gestures = store.gestures;
            store.changed.connect(() => {
                stroke.gestures = store.gestures;
            });
            var source = GLib.SettingsSchemaSource.get_default();
            var schema = source != null ? source.lookup(SCHEMA, true) : null;
            if (schema != null) {
                settings = new GLib.Settings(SCHEMA);
                settings.changed.connect(apply);
                settings.bind("tolerance", recognizer, "tolerance", SettingsBindFlags.GET);
            }
        }

        public static void setup(Sit.Application app) {
            var service = get_default();
            service.app = app;
            service.supported = Singularity.PulseStroke.init(on_begin, on_motion, on_end, service);
            if (!service.supported) {
                message("Pulse: compositor has no stroke support");
                return;
            }
            service.apply();
            PulseOverlay.setup(app);
            message("Pulse: ready");
        }

        public GLib.Settings? get_settings() {
            return settings;
        }

        public void start_recording() {
            recording = true;
            apply();
        }

        public void stop_recording() {
            recording = false;
            apply();
        }

        private void apply() {
            bool on = settings != null && settings.get_boolean("enabled");
            enabled = on;
            uint32 trigger = settings != null ? (uint32) settings.get_enum("trigger") : 0;
            uint32 sources = 1;
            if (settings == null || settings.get_boolean("mouse")) sources |= 2;
            if (supported) Singularity.PulseStroke.configure(on || recording, trigger, sources);
        }

        private static void on_begin(uint32 source, void* data) {
            var service = (PulseService) data;
            service.stroke.detect_scribble = !service.recording;
            service.stroke.gestures = service.recording ? null : service.store.gestures;
            service.stroke.begin();
            service.stroke_began();
        }

        private static void on_motion(double dx, double dy, void* data) {
            var service = (PulseService) data;
            service.stroke.move_by(dx, dy);
        }

        private static void on_end(uint32 reason, void* data) {
            var service = (PulseService) data;
            bool aborted = reason == 2;
            if (service.recording) {
                Pulse.Point[] points = service.stroke.get_points();
                service.stroke.finish();
                service.stroke_ended(null, aborted);
                if (!aborted) service.recorded(points);
                return;
            }
            bool cancelled = aborted || service.stroke.cancelled;
            Pulse.Match? match = cancelled ? null : service.stroke.finish();
            if (cancelled) service.stroke.finish();
            service.stroke_ended(match, cancelled);
            if (match != null) service.run(match.gesture);
        }

        public void run(Pulse.Gesture gesture) {
            switch (gesture.action_kind) {
                case KIND_APP:
                    var info = new GLib.DesktopAppInfo(gesture.action_target);
                    if (info != null) AppSystem.launch_app(info);
                    break;
                case KIND_SHORTCUT:
                    SystemMonitor.get_default().shortcuts.execute_action(gesture.action_target);
                    break;
                case KIND_MODE:
                    SystemMonitor.get_default().shortcuts.execute_action("profile:" + gesture.action_target);
                    break;
                default:
                    warning("Pulse: unknown action kind %s", gesture.action_kind);
                    break;
            }
        }

        public static string action_title(Pulse.Gesture gesture) {
            if (gesture.action_label != "") return gesture.action_label;
            return gesture.name;
        }
    }
}
