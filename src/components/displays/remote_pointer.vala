using Gtk;

namespace Singularity.Shell {

    private class RemotePointerMark : Gtk.Widget {
        private const double RING = 15.0;

        public double px { get; set; default = -1; }
        public double py { get; set; default = -1; }
        public double fade { get; set; default = 1.0; }
        public string label { get; set; default = ""; }
        public Gdk.RGBA tint { get; set; }

        construct {
            can_target = false;
            notify.connect(() => queue_draw());
        }

        public override void snapshot(Gtk.Snapshot snapshot) {
            double w = get_width(), h = get_height();
            if (px < 0 || py < 0 || fade <= 0 || w <= 0 || h <= 0) return;
            var cr = snapshot.append_cairo(Graphene.Rect().init(0, 0, (float) w, (float) h));

            var halo = new Cairo.Pattern.radial(px, py, RING * 0.6, px, py, RING * 2.2);
            halo.add_color_stop_rgba(0, tint.red, tint.green, tint.blue, 0.35 * fade);
            halo.add_color_stop_rgba(1, tint.red, tint.green, tint.blue, 0);
            cr.set_source(halo);
            cr.arc(px, py, RING * 2.2, 0, 2 * Math.PI);
            cr.fill();

            cr.set_source_rgba(tint.red, tint.green, tint.blue, 0.95 * fade);
            cr.set_line_width(3);
            cr.arc(px, py, RING, 0, 2 * Math.PI);
            cr.stroke();

            if (label == "") return;
            var layout = create_pango_layout(label);
            int tw, th;
            layout.get_pixel_size(out tw, out th);
            double pad_x = 10, pad_y = 5;
            double pw = tw + pad_x * 2, ph = th + pad_y * 2;
            double x = px + RING + 6;
            double y = py + RING + 4;
            if (x + pw > w - 4) x = px - RING - 6 - pw;
            if (y + ph > h - 4) y = py - RING - 4 - ph;
            rounded(cr, x, y, pw, ph, ph / 2);
            cr.set_source_rgba(tint.red, tint.green, tint.blue, 0.92 * fade);
            cr.fill();
            cr.set_source_rgba(0, 0, 0, fade);
            cr.move_to(x + pad_x, y + pad_y);
            Pango.cairo_show_layout(cr, layout);
        }

        private static void rounded(Cairo.Context cr, double x, double y, double w, double h, double r) {
            cr.new_sub_path();
            cr.arc(x + w - r, y + r, r, -Math.PI / 2, 0);
            cr.arc(x + w - r, y + h - r, r, 0, Math.PI / 2);
            cr.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI);
            cr.arc(x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
            cr.close_path();
        }
    }

    private class RemotePointerWindow : Gtk.Window {
        public RemotePointerMark mark;
        public Gdk.Monitor monitor { get; construct; }

        public RemotePointerWindow(Gtk.Application app, Gdk.Monitor monitor) {
            Object(application: app, monitor: monitor);
            GtkLayerShell.init_for_window(this);
            GtkLayerShell.set_namespace(this, "singularity-remote-pointer");
            GtkLayerShell.set_layer(this, GtkLayerShell.Layer.OVERLAY);
            GtkLayerShell.set_exclusive_zone(this, -1);
            GtkLayerShell.set_keyboard_mode(this, GtkLayerShell.KeyboardMode.NONE);
            GtkLayerShell.set_monitor(this, monitor);
            GtkLayerShell.set_anchor(this, GtkLayerShell.Edge.LEFT, true);
            GtkLayerShell.set_anchor(this, GtkLayerShell.Edge.RIGHT, true);
            GtkLayerShell.set_anchor(this, GtkLayerShell.Edge.TOP, true);
            GtkLayerShell.set_anchor(this, GtkLayerShell.Edge.BOTTOM, true);
            add_css_class("singularity");
            add_css_class("remote-pointer-window");
            mark = new RemotePointerMark();
            set_child(mark);
            map.connect(() => {
                var surface = get_surface();
                if (surface != null) surface.set_input_region(new Cairo.Region());
            });
        }
    }

    public class RemotePointer : Object {
        private const string CORE = "dev.sinty.Core1";
        private const string CORE_PATH = "/dev/sinty/Core1";
        private const uint IDLE_MS = 2500;

        private static RemotePointer? instance = null;
        private Gtk.Application app;
        private RemotePointerWindow? window = null;
        private string screen = "";
        private uint idle_id = 0;
        private Singularity.Animation.TimedAnimation? animation = null;

        public static RemotePointer get_default(Gtk.Application app) {
            if (instance == null) instance = new RemotePointer(app);
            return instance;
        }

        private RemotePointer(Gtk.Application app) {
            this.app = app;
            Bus.get.begin(BusType.SYSTEM, null, (o, r) => {
                try {
                    var bus = Bus.get.end(r);
                    bus.signal_subscribe(CORE, CORE, "RemotePointer", CORE_PATH, null, DBusSignalFlags.NONE,
                        (c, sender, path, iface, name, args) => {
                            if (!args.is_of_type(new VariantType("(ssdd)"))) return;
                            string id, label;
                            double x, y;
                            args.get("(ssdd)", out id, out label, out x, out y);
                            moved(id, label, x, y);
                        });
                    bus.signal_subscribe(CORE, CORE, "RemotePointerGone", CORE_PATH, null, DBusSignalFlags.NONE,
                        (c, sender, path, iface, name, args) => {
                            if (!args.is_of_type(new VariantType("(s)"))) return;
                            if (args.get_child_value(0).get_string() == screen) fade_out();
                        });
                } catch (Error e) {
                    debug("remote pointer: %s", e.message);
                }
            });
        }

        public void moved(string id, string label, double x, double y) {
            Gdk.Rectangle area;
            if (!layout_area(out area)) return;
            double gx = area.x + x.clamp(0, 1) * area.width;
            double gy = area.y + y.clamp(0, 1) * area.height;
            var monitor = monitor_at(gx, gy);
            if (monitor == null) return;
            var win = ensure(monitor);
            animation?.reset();
            animation = null;
            screen = id;
            var g = monitor.get_geometry();
            win.mark.tint = tint_for(id);
            win.mark.label = label;
            win.mark.fade = 1;
            win.mark.px = gx - g.x;
            win.mark.py = gy - g.y;
            watch_idle();
        }

        public static Gdk.RGBA tint_for(string id) {
            double hue = (id.hash() % 360) / 360.0;
            double r, g, b;
            Gtk.hsv_to_rgb((float) hue, 0.62f, 0.98f, out r, out g, out b);
            return { (float) r, (float) g, (float) b, 1 };
        }

        private static bool layout_area(out Gdk.Rectangle area) {
            area = { 0, 0, 0, 0 };
            var display = Gdk.Display.get_default();
            if (display == null) return false;
            var list = display.get_monitors();
            if (list.get_n_items() == 0) return false;
            int x1 = int.MAX, y1 = int.MAX, x2 = int.MIN, y2 = int.MIN;
            for (uint i = 0; i < list.get_n_items(); i++) {
                var g = ((Gdk.Monitor) list.get_item(i)).get_geometry();
                x1 = int.min(x1, g.x);
                y1 = int.min(y1, g.y);
                x2 = int.max(x2, g.x + g.width);
                y2 = int.max(y2, g.y + g.height);
            }
            area = { x1, y1, x2 - x1, y2 - y1 };
            return area.width > 0 && area.height > 0;
        }

        private static Gdk.Monitor? monitor_at(double x, double y) {
            var list = Gdk.Display.get_default().get_monitors();
            for (uint i = 0; i < list.get_n_items(); i++) {
                var m = (Gdk.Monitor) list.get_item(i);
                var g = m.get_geometry();
                if (x >= g.x && x < g.x + g.width && y >= g.y && y < g.y + g.height) return m;
            }
            return null;
        }

        private RemotePointerWindow ensure(Gdk.Monitor monitor) {
            if (window != null && window.monitor == monitor) return window;
            close_window();
            window = new RemotePointerWindow(app, monitor);
            window.present();
            return window;
        }

        private void watch_idle() {
            if (idle_id != 0) Source.remove(idle_id);
            idle_id = Timeout.add(IDLE_MS, () => {
                idle_id = 0;
                fade_out();
                return Source.REMOVE;
            });
        }

        private void fade_out() {
            if (idle_id != 0) {
                Source.remove(idle_id);
                idle_id = 0;
            }
            var win = window;
            if (win == null) return;
            animation?.reset();
            var anim = new Singularity.Animation.TimedAnimation.with_curve(win.mark, win.mark.fade, 0,
                Singularity.Motion.Duration.SMALL.exit_ms(), Singularity.Motion.Curve.STANDARD);
            animation = anim;
            anim.tick.connect(() => win.mark.fade = anim.value);
            anim.done.connect(() => {
                if (animation == anim) animation = null;
                if (window == win) close_window();
            });
            anim.play();
        }

        private void close_window() {
            if (window == null) return;
            var win = window;
            window = null;
            close_layer_window(win);
            win.destroy();
        }
    }
}
