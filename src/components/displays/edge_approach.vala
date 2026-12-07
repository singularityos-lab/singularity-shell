using Sit;

namespace Singularity.Shell {

    private class EdgeGlow : Sit.Widget {
        private const double REACH = 150.0;

        public string side { get; set; default = "left"; }
        public double position { get; set; default = 0.5; }
        public double progress { get; set; default = 0.0; }
        public double burst { get; set; default = 0.0; }
        public string label { get; set; default = ""; }
        public bool leaving { get; set; default = false; }

        construct {
            add_css_class("edge-approach");
            can_target = false;
            notify.connect(() => queue_draw());
        }

        private bool vertical_edge() {
            return side == "left" || side == "right";
        }

        public override void snapshot(Sit.Snapshot snapshot) {
            double w = get_width(), h = get_height();
            double length = vertical_edge() ? h : w;
            double level = double.max(progress, burst);
            if (level <= 0 || length <= 0) return;

            var accent = get_color();
            double along = position.clamp(0, 1) * length;
            var cr = snapshot.append_cairo(Graphene.Rect().init(0, 0, (float) w, (float) h));
            double ex = 0, ey = 0, nx = 0, ny = 0;
            switch (side) {
                case "right": ex = w; ey = along; nx = -1; ny = 0; break;
                case "top": ex = along; ey = 0; nx = 0; ny = 1; break;
                case "bottom": ex = along; ey = h; nx = 0; ny = -1; break;
                default: ex = 0; ey = along; nx = 1; ny = 0; break;
            }

            cr.save();
            cr.translate(ex, ey);
            cr.rotate(Math.atan2(ny, nx));
            double radius, center;
            double size = burst > 0 ? 1.0 : progress;
            if (leaving) leaving_size(size, out radius, out center);
            else bubble_size(size, out radius, out center);
            if (burst > 0) {
                draw_burst(cr, accent, radius, center, length);
            } else {
                draw_bubble(cr, accent, radius, center);
            }
            cr.restore();

            if (label == "" || progress < 0.25 || burst > 0) return;
            var layout = create_pango_layout(label);
            int tw, th;
            layout.get_pixel_size(out tw, out th);
            double pad_x = 12, pad_y = 6;
            double pw = tw + pad_x * 2, ph = th + pad_y * 2;
            double offset = center + radius + 24 + (vertical_edge() ? pw / 2 : ph / 2);
            double cx = (ex + nx * offset).clamp(pw / 2 + 8, w - pw / 2 - 8);
            double cy = (ey + ny * offset).clamp(ph / 2 + 8, h - ph / 2 - 8);
            double alpha = ((progress - 0.25) / 0.25).clamp(0, 1);
            rounded(cr, cx - pw / 2, cy - ph / 2, pw, ph, ph / 2);
            cr.set_source_rgba(0, 0, 0, 0.72 * alpha);
            cr.fill();
            cr.set_source_rgba(1, 1, 1, alpha);
            cr.move_to(cx - tw / 2.0, cy - th / 2.0);
            Pango.cairo_show_layout(cr, layout);
        }

        private static void bubble_size(double level, out double radius, out double center) {
            double eased = 1 - Math.pow(1 - level.clamp(0, 1), 3);
            radius = 12 + 44 * eased;
            center = -radius * 0.45 + radius * 1.5 * eased;
        }

        private const double NEAR_SHARE = 0.4;

        private static void leaving_size(double level, out double radius, out double center) {
            double near = (level / NEAR_SHARE).clamp(0, 1);
            double push = ((level - NEAR_SHARE) / (1 - NEAR_SHARE)).clamp(0, 1);
            radius = 10 + 40 * near + 6 * push;
            center = -radius * 0.3 - radius * 0.55 * push;
        }

        private static void bubble_path(Cairo.Context cr, double radius, double center) {
            cr.new_path();
            if (center < radius * 0.35) {
                cr.arc(center, 0, radius, 0, 2 * Math.PI);
                cr.close_path();
                return;
            }
            double turn = 40 * Math.PI / 180;
            double lip = radius * 0.8;
            double px = center - radius * Math.cos(turn);
            double py = radius * Math.sin(turn);
            double pull = px * 0.35;
            cr.move_to(-2, -lip);
            cr.line_to(0, -lip);
            cr.curve_to(px * 0.45, -lip, px - 0.82 * pull, -py + 0.57 * pull, px, -py);
            cr.arc(center, 0, radius, Math.PI + turn, 3 * Math.PI - turn);
            cr.curve_to(px - 0.82 * pull, py - 0.57 * pull, px * 0.45, lip, 0, lip);
            cr.line_to(-2, lip);
            cr.close_path();
        }

        private void draw_bubble(Cairo.Context cr, Gdk.RGBA accent, double radius, double center) {
            var halo = new Cairo.Pattern.radial(center, 0, radius * 0.6, center, 0, radius * 1.7);
            halo.add_color_stop_rgba(0, accent.red, accent.green, accent.blue, 0.28);
            halo.add_color_stop_rgba(1, accent.red, accent.green, accent.blue, 0);
            cr.set_source(halo);
            cr.arc(center, 0, radius * 1.7, 0, 2 * Math.PI);
            cr.fill();

            bubble_path(cr, radius, center);
            cr.set_source_rgba(0.81, 0.89, 1, 0.07);
            cr.fill_preserve();
            var sheen = new Cairo.Pattern.radial(center, 0, radius * 0.62, center, 0, radius);
            sheen.add_color_stop_rgba(0, 0.74, 0.85, 1, 0);
            sheen.add_color_stop_rgba(1, 0.74, 0.85, 1, 0.35);
            cr.set_source(sheen);
            cr.fill_preserve();
            cr.set_source_rgba(1, 1, 1, 0.75);
            cr.set_line_width(1.5);
            cr.stroke();
        }

        private void draw_burst(Cairo.Context cr, Gdk.RGBA accent, double radius, double center, double length) {
            double fade = 1.0 - burst;
            double ring = radius * (1 + burst * 1.4);
            cr.set_source_rgba(0.61, 0.78, 1, 0.9 * fade);
            cr.set_line_width(5 * fade + 0.5);
            cr.arc(center, 0, ring, 0, 2 * Math.PI);
            cr.stroke();

            double span = REACH * 0.8 + burst * length * 0.35;
            double depth = REACH * (0.6 + burst * 0.4);
            cr.save();
            cr.scale(depth, span / 2);
            var glow = new Cairo.Pattern.radial(0, 0, 0, 0, 0, 1);
            glow.add_color_stop_rgba(0, 0.81, 0.89, 1, 0.8 * fade);
            glow.add_color_stop_rgba(0.35, accent.red, accent.green, accent.blue, 0.45 * fade);
            glow.add_color_stop_rgba(1, accent.red, accent.green, accent.blue, 0);
            cr.set_source(glow);
            cr.arc(0, 0, 1, -Math.PI / 2, Math.PI / 2);
            cr.close_path();
            cr.fill();
            cr.restore();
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

    private class EdgeApproachWindow : Sit.Window {
        private const int THICKNESS = 220;
        public EdgeGlow glow;
        public string side { get; private set; }
        public Gdk.Monitor monitor { get; private set; }

        public EdgeApproachWindow(Sit.Application app, Gdk.Monitor monitor, string side) {
            Object(application: app);
            this.side = side;
            this.monitor = monitor;
            Sit.LayerShell.init_for_window(this);
            Sit.LayerShell.set_namespace(this, "singularity-edge-approach");
            Sit.LayerShell.set_layer(this, Sit.LayerShell.Layer.OVERLAY);
            Sit.LayerShell.set_exclusive_zone(this, -1);
            Sit.LayerShell.set_keyboard_mode(this, Sit.LayerShell.KeyboardMode.NONE);
            Sit.LayerShell.set_monitor(this, monitor);
            bool vertical = side == "left" || side == "right";
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.LEFT, side != "right");
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.RIGHT, side != "left");
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.TOP, side != "bottom");
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.BOTTOM, side != "top");
            if (vertical) set_default_size(THICKNESS, -1);
            else set_default_size(-1, THICKNESS);
            add_css_class("singularity");
            add_css_class("edge-approach-window");
            glow = new EdgeGlow();
            glow.side = side;
            if (vertical) glow.width_request = THICKNESS;
            else glow.height_request = THICKNESS;
            set_child(glow);
            map.connect(() => {
                var surface = get_surface();
                if (surface != null) surface.set_input_region(new Cairo.Region());
            });
        }
    }

    public class EdgeApproach : Object {
        private const string CORE = "dev.sinty.Core1";
        private const string CORE_PATH = "/dev/sinty/Core1";

        private static EdgeApproach? instance = null;
        private Sit.Application app;
        private EdgeApproachWindow? window = null;
        private Singularity.Animation.TimedAnimation? animation = null;
        private uint idle_id = 0;

        public static EdgeApproach get_default(Sit.Application app) {
            if (instance == null) instance = new EdgeApproach(app);
            return instance;
        }

        private EdgeApproach(Sit.Application app) {
            this.app = app;
            Bus.get.begin(BusType.SYSTEM, null, (o, r) => {
                try {
                    var bus = Bus.get.end(r);
                    bus.signal_subscribe(CORE, CORE, "Approach", CORE_PATH, null, DBusSignalFlags.NONE,
                        (c, sender, path, iface, name, args) => {
                            if (!args.is_of_type(new VariantType("(ssdd)"))) return;
                            string screen, side;
                            double position, progress;
                            args.get("(ssdd)", out screen, out side, out position, out progress);
                            approach(screen, side, position, progress);
                        });
                } catch (Error e) {
                    debug("edge approach: %s", e.message);
                }
            });
            Singularity.NearbyClient.get_default().edge_pressing.connect((id, name, output, side, position, progress) => {
                show(monitor_named(output), side, name, position, progress, true);
            });
        }

        public void approach(string screen, string side, double position, double progress) {
            show(InputSides.monitor_at(side), side, screen, position, progress, false);
        }

        private void show(Gdk.Monitor? monitor, string side, string screen, double position, double progress, bool leaving) {
            if (!(side in InputSides.ALL)) return;
            if (progress <= 0) {
                fade_out(false);
                return;
            }
            if (monitor == null) return;
            var win = ensure(monitor, side);
            animation?.reset();
            animation = null;
            win.glow.label = screen;
            win.glow.leaving = leaving;
            win.glow.position = position;
            win.glow.burst = 0;
            if (progress >= 1) {
                win.glow.progress = 1;
                fade_out(true);
                return;
            }
            win.glow.progress = progress;
            watch_idle(leaving ? 5000 : 700);
        }

        private void watch_idle(uint ms) {
            if (idle_id != 0) Source.remove(idle_id);
            idle_id = Timeout.add(ms, () => {
                idle_id = 0;
                fade_out(false);
                return Source.REMOVE;
            });
        }

        private static Gdk.Monitor? monitor_named(string connector) {
            var display = Gdk.Display.get_default();
            if (display == null) return null;
            var list = display.get_monitors();
            for (uint i = 0; i < list.get_n_items(); i++) {
                var m = (Gdk.Monitor) list.get_item(i);
                if (m.get_connector() == connector) return m;
            }
            return null;
        }

        private EdgeApproachWindow ensure(Gdk.Monitor monitor, string side) {
            if (window != null && window.side == side && window.monitor == monitor) return window;
            close_window();
            window = new EdgeApproachWindow(app, monitor, side);
            window.present();
            return window;
        }

        private void fade_out(bool burst) {
            if (idle_id != 0) {
                Source.remove(idle_id);
                idle_id = 0;
            }
            var win = window;
            if (win == null) return;
            animation?.reset();
            uint ms = burst ? Singularity.Motion.Duration.SCENE.exit_ms() : Singularity.Motion.Duration.SMALL.exit_ms();
            double from = burst ? 0 : win.glow.progress;
            var anim = new Singularity.Animation.TimedAnimation.with_curve(win.glow, from, burst ? 1 : 0, ms,
                burst ? Singularity.Motion.Curve.ENTER : Singularity.Motion.Curve.STANDARD);
            animation = anim;
            anim.tick.connect(() => {
                if (burst) win.glow.burst = anim.value;
                else win.glow.progress = anim.value;
            });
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

    public class InputSides {
        public const string[] ALL = { "left", "right", "top", "bottom" };

        public static Gdk.Monitor? monitor_at(string side) {
            var display = Gdk.Display.get_default();
            if (display == null) return null;
            var list = display.get_monitors();
            Gdk.Monitor? best = null;
            int best_value = 0;
            for (uint i = 0; i < list.get_n_items(); i++) {
                var m = (Gdk.Monitor) list.get_item(i);
                var g = m.get_geometry();
                int value;
                switch (side) {
                    case "left": value = -g.x; break;
                    case "right": value = g.x + g.width; break;
                    case "top": value = -g.y; break;
                    default: value = g.y + g.height; break;
                }
                if (best == null || value > best_value) {
                    best = m;
                    best_value = value;
                }
            }
            return best;
        }
    }
}
