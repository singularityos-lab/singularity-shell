using Sit;

namespace Singularity {

    public class AgentConfig : Object {
        public const string BINARY = "/usr/bin/sinty";

        public static string path() {
            return GLib.Path.build_filename(Environment.get_user_config_dir(), "sinty-agent", "config.json");
        }

        public static bool available() {
            return FileUtils.test(BINARY, FileTest.IS_EXECUTABLE);
        }

        public static bool configured() {
            return available() && FileUtils.test(path(), FileTest.EXISTS);
        }

        public static void load(out string provider, out string model, out string endpoint) {
            provider = "";
            model = "";
            endpoint = "";
            try {
                var parser = new Json.Parser();
                parser.load_from_file(path());
                var root = parser.get_root().get_object();
                provider = root.get_string_member_with_default("provider", "");
                model = root.get_string_member_with_default("model", "");
                endpoint = root.get_string_member_with_default("endpoint", "");
            } catch (Error e) {
                debug("No AI configuration: %s", e.message);
            }
        }

        private static Json.Object read_root() {
            try {
                var parser = new Json.Parser();
                parser.load_from_file(path());
                var root = parser.get_root();
                if (root != null && root.get_node_type() == Json.NodeType.OBJECT) return root.get_object();
            } catch (Error e) {
                debug("No AI configuration: %s", e.message);
            }
            return new Json.Object();
        }

        private static void write_root(Json.Object root) throws Error {
            var node = new Json.Node(Json.NodeType.OBJECT);
            node.set_object(root);
            var generator = new Json.Generator();
            generator.set_root(node);
            DirUtils.create_with_parents(GLib.Path.get_dirname(path()), 0700);
            FileUtils.set_contents(path(), generator.to_data(null));
        }

        public static void save(string provider, string model, string endpoint) throws Error {
            var root = read_root();
            root.set_string_member("provider", provider);
            root.set_string_member("model", model);
            root.set_string_member("endpoint", endpoint);
            write_root(root);
        }

        public static string mode() {
            return read_root().get_string_member_with_default("mode", "ask");
        }

        public static bool flag(string name, bool fallback) {
            var root = read_root();
            return root.has_member(name) ? root.get_boolean_member(name) : fallback;
        }

        public static void set_mode(string mode) throws Error {
            var root = read_root();
            root.set_string_member("mode", mode);
            write_root(root);
        }

        public static void set_flag(string name, bool value) throws Error {
            var root = read_root();
            root.set_boolean_member(name, value);
            write_root(root);
        }

        public static async int key_state(string provider) {
            try {
                var bus = yield Bus.@get(BusType.SESSION);
                var locked = yield bus.call("org.freedesktop.secrets", "/org/freedesktop/secrets/aliases/default",
                    "org.freedesktop.DBus.Properties", "Get",
                    new Variant("(ss)", "org.freedesktop.Secret.Collection", "Locked"),
                    new VariantType("(v)"), DBusCallFlags.NONE, 5000, null);
                if (locked.get_child_value(0).get_variant().get_boolean()) return -1;
                var attributes = new VariantBuilder(new VariantType("a{ss}"));
                attributes.add("{ss}", "provider", provider);
                attributes.add("{ss}", "xdg:schema", "dev.sinty.agent.Key");
                var reply = yield bus.call("org.freedesktop.secrets", "/org/freedesktop/secrets",
                    "org.freedesktop.Secret.Service", "SearchItems",
                    new Variant("(a{ss})", attributes), new VariantType("(aoao)"),
                    DBusCallFlags.NONE, 5000, null);
                return reply.get_child_value(0).n_children() > 0 ? 1 : 0;
            } catch (Error e) {
                debug("Cannot look for the API key: %s", e.message);
                return -1;
            }
        }

        public static async string? grant_session() {
            try {
                var bus = yield Bus.@get(BusType.SESSION);
                var reply = yield bus.call("dev.sinty.Agent", "/dev/sinty/Agent", "dev.sinty.Agent1",
                    "GrantSession", null, new VariantType("(s)"), DBusCallFlags.NONE, 5000, null);
                string token;
                reply.get("(s)", out token);
                return token;
            } catch (Error e) {
                warning("No AI session token: %s", e.message);
                return null;
            }
        }

        public static void remove() {
            FileUtils.unlink(path());
        }
    }

    public class AgentConfirmations : Object {
        private const string NAME = "dev.sinty.Agent";
        private const string PATH = "/dev/sinty/Agent";
        private const string IFACE = "dev.sinty.Agent1";

        private static Gee.HashMap<uint32, Singularity.Shell.ShellDialog> open_dialogs;

        public static void start(Sit.Application app) {
            if (!AgentConfig.available()) return;
            try {
                var bus = Bus.get_sync(BusType.SESSION);
                bus.signal_subscribe(NAME, IFACE, "ConfirmRequested", PATH, null, DBusSignalFlags.NONE,
                    (conn, sender, object_path, iface, name, parameters) => {
                        uint32 id;
                        string text;
                        parameters.get("(us)", out id, out text);
                        show(app, conn, id, text);
                    });
                bus.signal_subscribe(NAME, IFACE, "ConfirmClosed", PATH, null, DBusSignalFlags.NONE,
                    (conn, sender, object_path, iface, name, parameters) => {
                        uint32 id;
                        parameters.get("(u)", out id);
                        var dialog = open_dialogs[id];
                        if (dialog != null) dialog.close_dialog();
                    });
            } catch (Error e) {
                warning("Cannot watch AI confirmations: %s", e.message);
            }
        }

        private static void call(DBusConnection conn, string method, Variant args) {
            conn.call.begin(NAME, PATH, IFACE, method, args, null, DBusCallFlags.NO_AUTO_START, -1, null);
        }

        private static void show(Sit.Application app, DBusConnection conn, uint32 id, string text) {
            var detail = text.length > 600 ? text.substring(0, text.index_of_nth_char(600)) : text;
            var dialog = new Singularity.Shell.ShellConfirmDialog(app, _("Allow this AI action?"),
                "dialog-question-symbolic", detail, _("Deny"));
            dialog.has_cancel = false;
            if (open_dialogs == null) open_dialogs = new Gee.HashMap<uint32, Singularity.Shell.ShellDialog>();
            open_dialogs[id] = dialog;
            dialog.notify["visible"].connect(() => {
                if (!dialog.visible && open_dialogs[id] == dialog) open_dialogs.unset(id);
            });
            dialog.response.connect((r) => {
                if (r == Singularity.Widgets.ConfirmDialog.Response.PRIMARY) call(conn, "Answer", new Variant("(ub)", id, false));
            });
            dialog.add_option(_("Allow")).clicked.connect(() => {
                call(conn, "Answer", new Variant("(ub)", id, true));
                dialog.close_dialog();
            });
            dialog.add_option(_("Allow for This Session")).clicked.connect(() => {
                call(conn, "AllowSession", new Variant("(u)", id));
                dialog.close_dialog();
            });
            dialog.open_dialog();
            dialog.focus_primary();
        }
    }
}
