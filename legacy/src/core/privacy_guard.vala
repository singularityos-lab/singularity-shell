using GLib;

namespace Singularity.Privacy {

    public class TimelineEntry : Object {
        public string app_id { get; set; default = ""; }
        public string category { get; set; default = ""; }
        public string kind { get; set; default = "use"; }
        public int64 started { get; set; default = 0; }
        public int64 ended { get; set; default = 0; }

        public bool live {
            get { return kind == "use" && ended == 0; }
        }
    }

    public class Guard : Object {
        public const int64 KEEP_USEC = 30 * TimeSpan.DAY;
        public const int64 UNUSED_USEC = 30 * TimeSpan.DAY;
        private const uint POLL_SECONDS = 4;
        private const string[] DEVICE_CATEGORIES = { "camera", "microphone", "location" };

        private static Guard? _default = null;

        public bool auto_revoke { get; private set; default = true; }

        public signal void changed();
        public signal void timeline_changed();
        public signal void revoked(string app_id, string category, string reason);

        private Gee.ArrayList<TimelineEntry> entries = new Gee.ArrayList<TimelineEntry>();
        private Gee.HashMap<string, TimelineEntry> open_entries = new Gee.HashMap<string, TimelineEntry>();
        private Gee.HashMap<string, string> names = new Gee.HashMap<string, string>();
        private Gee.HashMap<string, int64?> first_seen = new Gee.HashMap<string, int64?>();
        private Gee.HashMap<string, int64?> location_stamps = new Gee.HashMap<string, int64?>();
        private Gee.ArrayList<Lease> leases = new Gee.ArrayList<Lease>();
        private FileMonitor? lease_monitor = null;
        private bool started = false;
        private bool polling = false;
        private int64 leases_checked = 0;
        private uint poll_id = 0;
        private uint daily_id = 0;
        private uint save_id = 0;

        public static Guard get_default() {
            if (_default == null) _default = new Guard();
            return _default;
        }

        public static string timeline_path() {
            return Path.build_filename(Environment.get_user_state_dir(), "singularity", "privacy-timeline.json");
        }

        public void start() {
            if (started) return;
            started = true;
            load_timeline();
            leases = Leases.load();
            watch_leases();
            PermissionStore.get_default().changed.connect((table, id) => {
                if (table == PermissionStore.TABLE_LOCATION) check_location.begin();
            });
            check_location.begin();
            poll_id = Timeout.add_seconds(POLL_SECONDS, () => {
                poll.begin();
                return GLib.Source.CONTINUE;
            });
            poll.begin();
            daily_id = Timeout.add_seconds(3600, () => {
                sweep.begin();
                return GLib.Source.CONTINUE;
            });
            Timeout.add_seconds(30, () => {
                sweep.begin();
                return GLib.Source.REMOVE;
            });
        }

        public string[] live(string category) {
            string[] result = {};
            foreach (var e in open_entries.values) {
                if (e.category == category) result += label(e.app_id);
            }
            return result;
        }

        public bool any_live {
            get { return open_entries.size > 0; }
        }

        public string label(string app_id) {
            if (names.has_key(app_id)) return names[app_id];
            return Apps.display_name(app_id);
        }

        public Gee.List<TimelineEntry> timeline(int64 since = 0) {
            var list = new Gee.ArrayList<TimelineEntry>();
            foreach (var e in entries) {
                if (e.started >= since || e.live) list.add(e);
            }
            list.sort((a, b) => a.started == b.started ? 0 : (a.started > b.started ? -1 : 1));
            return list;
        }

        public Lease? lease_for(string app_id, string category) {
            foreach (var l in leases) {
                if (l.app_id == app_id && l.category == category) return l;
            }
            return null;
        }

        public void choose_auto_revoke(bool value) {
            if (auto_revoke == value) return;
            auto_revoke = value;
            schedule_save();
            changed();
        }

        public void clear_timeline() {
            var kept = new Gee.ArrayList<TimelineEntry>();
            foreach (var e in entries) {
                if (e.live) kept.add(e);
            }
            entries = kept;
            schedule_save();
            timeline_changed();
        }

        private void watch_leases() {
            try {
                var file = File.new_for_path(Leases.path());
                lease_monitor = file.monitor_file(FileMonitorFlags.NONE, null);
                lease_monitor.changed.connect((f, o, kind) => {
                    if (kind != FileMonitorEvent.CHANGES_DONE_HINT && kind != FileMonitorEvent.CREATED) return;
                    leases = Leases.load();
                    changed();
                });
            } catch (Error e) {
                lease_monitor = null;
            }
        }

        private async void poll() {
            if (polling) return;
            polling = true;
            var seen = new Gee.HashSet<string>();
            string? graph = PipeWireGraph.available() ? yield PipeWireGraph.dump(null) : null;
            if (graph != null) {
                foreach (var client in CameraClients.parse_dump(graph)) yield note(client, "camera", seen);
                foreach (var client in MicrophoneClients.parse_dump(graph)) yield note(client, "microphone", seen);
            }
            var closed = new Gee.ArrayList<string>();
            foreach (var entry in open_entries.entries) {
                if (entry.value.category == "location") continue;
                if (!seen.contains(entry.key)) closed.add(entry.key);
            }
            foreach (string key in closed) close(key);
            if (leases.size > 0 && get_monotonic_time() - leases_checked >= 30 * TimeSpan.SECOND) {
                leases_checked = get_monotonic_time();
                yield expire_leases();
            }
            polling = false;
        }

        private async void note(CameraClient client, string category, Gee.HashSet<string> seen) {
            string? app_id = client.app_id;
            if ((app_id == null || app_id == "") && client.pid > 0) {
                app_id = yield Sandbox.Backends.get_default().app_id_for_pid(client.pid);
            }
            if (app_id == null || app_id == "") app_id = client.binary ?? client.name;
            if (app_id == null || app_id == "") return;
            if (client.name != "" && !names.has_key(app_id)) names[app_id] = client.name;
            string key = category + "\n" + app_id;
            seen.add(key);
            open(key, app_id, category);
        }

        private void open(string key, string app_id, string category) {
            if (open_entries.has_key(key)) return;
            var e = new TimelineEntry();
            e.app_id = app_id;
            e.category = category;
            e.started = get_real_time();
            open_entries[key] = e;
            entries.add(e);
            Usage.get_default().record(app_id, category);
            var lease = lease_for(app_id, category);
            if (lease != null && !lease.used) {
                lease.used = true;
                Leases.save(leases);
            }
            schedule_save();
            changed();
            timeline_changed();
        }

        private void close(string key) {
            var e = open_entries[key];
            open_entries.unset(key);
            if (e == null) return;
            e.ended = get_real_time();
            Usage.get_default().record(e.app_id, e.category, e.ended);
            var lease = lease_for(e.app_id, e.category);
            if (lease != null && lease.kind == LeaseKind.ONCE) revoke_lease.begin(lease, "once");
            schedule_save();
            changed();
            timeline_changed();
        }

        private async void check_location() {
            var store = PermissionStore.get_default();
            int64 mono = get_monotonic_time();
            int64 real = get_real_time();
            foreach (var permission in yield store.lookup(PermissionStore.TABLE_LOCATION, "location")) {
                int64 used = 0;
                if (permission.values.length > 1) int64.try_parse(permission.values[1], out used);
                if (used <= 0 || used > mono) continue;
                int64 at = real - (mono - used);
                int64? before = location_stamps[permission.app_id];
                location_stamps[permission.app_id] = used;
                if (before == null || before == used) continue;
                var e = new TimelineEntry();
                e.app_id = permission.app_id;
                e.category = "location";
                e.started = at;
                e.ended = at;
                entries.add(e);
                var lease = lease_for(permission.app_id, "location");
                if (lease != null && lease.kind == LeaseKind.ONCE) yield revoke_lease(lease, "once");
                schedule_save();
                timeline_changed();
            }
        }

        private async bool app_running(string app_id) {
            var backends = Sandbox.Backends.get_default();
            yield backends.refresh_runtime();
            foreach (var backend in backends.enabled()) {
                foreach (string id in backend.running_app_ids()) {
                    var app = backends.cached_app(id);
                    if (id == app_id || (app != null && app.matches(app_id))) return true;
                }
            }
            if (!GLib.Application.id_is_valid(app_id)) return false;
            try {
                var bus = yield Bus.get(BusType.SESSION);
                var reply = yield bus.call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                    "NameHasOwner", new Variant("(s)", app_id), new VariantType("(b)"), DBusCallFlags.NONE, 2000, null);
                return reply.get_child_value(0).get_boolean();
            } catch (Error e) {
                return false;
            }
        }

        private async void expire_leases() {
            int64 now = get_real_time();
            foreach (var lease in leases.to_array()) {
                switch (lease.kind) {
                    case LeaseKind.HOUR:
                        if (now >= lease.until) yield revoke_lease(lease, "hour");
                        break;
                    case LeaseKind.WHILE_OPEN:
                    case LeaseKind.ONCE:
                        if (now - lease.granted > 20 * TimeSpan.SECOND && !(yield app_running(lease.app_id))) {
                            yield revoke_lease(lease, lease.kind == LeaseKind.ONCE ? "once" : "open");
                        }
                        break;
                    default:
                        break;
                }
            }
        }

        private async void revoke_lease(Lease lease, string reason) {
            if (!leases.contains(lease)) return;
            leases.remove(lease);
            Leases.save(leases);
            yield withdraw(lease.app_id, lease.category, "expired");
            revoked(lease.app_id, lease.category, reason);
            changed();
        }

        private async void withdraw(string app_id, string category, string kind) {
            string table, id;
            if (!Leases.table_for(category, out table, out id)) return;
            yield PermissionStore.get_default().delete_permission(table, id, app_id);
            var e = new TimelineEntry();
            e.app_id = app_id;
            e.category = category;
            e.kind = kind;
            e.started = get_real_time();
            e.ended = e.started;
            entries.add(e);
            schedule_save();
            timeline_changed();
        }

        private async void sweep() {
            int64 now = get_real_time();
            var kept = new Gee.ArrayList<TimelineEntry>();
            foreach (var e in entries) {
                if (e.live || now - e.started <= KEEP_USEC) kept.add(e);
            }
            entries = kept;
            if (!auto_revoke) {
                schedule_save();
                return;
            }
            var store = PermissionStore.get_default();
            var usage = Usage.get_default();
            foreach (string category in DEVICE_CATEGORIES) {
                string table, id;
                Leases.table_for(category, out table, out id);
                foreach (var permission in yield store.lookup(table, id)) {
                    if (!permission.allowed) continue;
                    string key = category + "\n" + permission.app_id;
                    if (!first_seen.has_key(key)) first_seen[key] = now;
                    int64 last = usage.last_used(permission.app_id, category);
                    int64 since = int64.max(last, first_seen[key]);
                    if (now - since < UNUSED_USEC) continue;
                    yield withdraw(permission.app_id, category, "unused");
                    first_seen.unset(key);
                    revoked(permission.app_id, category, "unused");
                }
            }
            schedule_save();
        }

        private void load_timeline() {
            entries.clear();
            try {
                string text;
                if (!FileUtils.get_contents(timeline_path(), out text)) return;
                var node = Json.from_string(text);
                if (node == null || node.get_node_type() != Json.NodeType.OBJECT) return;
                var root = node.get_object();
                auto_revoke = root.get_boolean_member_with_default("auto-revoke", true);
                if (root.has_member("first-seen")) {
                    var seen = root.get_object_member("first-seen");
                    foreach (string k in seen.get_members()) first_seen[k] = seen.get_int_member(k);
                }
                if (!root.has_member("entries")) return;
                foreach (var item in root.get_array_member("entries").get_elements()) {
                    var o = item.get_object();
                    if (o == null) continue;
                    var e = new TimelineEntry();
                    e.app_id = o.get_string_member_with_default("app", "");
                    e.category = o.get_string_member_with_default("category", "");
                    e.kind = o.get_string_member_with_default("kind", "use");
                    e.started = o.get_int_member_with_default("started", 0);
                    e.ended = o.get_int_member_with_default("ended", 0);
                    if (e.ended == 0) e.ended = e.started;
                    if (e.app_id != "" && e.category != "") entries.add(e);
                }
            } catch (Error e) {
                debug("privacy timeline: %s", e.message);
            }
        }

        private void schedule_save() {
            if (save_id != 0) return;
            save_id = Timeout.add_seconds(2, () => {
                save_id = 0;
                save_timeline();
                return GLib.Source.REMOVE;
            });
        }

        private void save_timeline() {
            var b = new Json.Builder();
            b.begin_object();
            b.set_member_name("auto-revoke").add_boolean_value(auto_revoke);
            b.set_member_name("first-seen");
            b.begin_object();
            foreach (var entry in first_seen.entries) b.set_member_name(entry.key).add_int_value(entry.value);
            b.end_object();
            b.set_member_name("entries");
            b.begin_array();
            foreach (var e in entries) {
                b.begin_object();
                b.set_member_name("app").add_string_value(e.app_id);
                b.set_member_name("category").add_string_value(e.category);
                b.set_member_name("kind").add_string_value(e.kind);
                b.set_member_name("started").add_int_value(e.started);
                b.set_member_name("ended").add_int_value(e.live ? get_real_time() : e.ended);
                b.end_object();
            }
            b.end_array();
            b.end_object();
            try {
                DirUtils.create_with_parents(Path.get_dirname(timeline_path()), 0700);
                FileUtils.set_contents(timeline_path(), Json.to_string(b.get_root(), true));
            } catch (Error e) {
                warning("privacy timeline: %s", e.message);
            }
        }
    }
}
