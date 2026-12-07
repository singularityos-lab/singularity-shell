namespace Singularity {

    public class ResizeFrame : Gtk.Widget {
        private const float RADIUS = 22f;
        private const float RING = 2f;
        private const float GRIP = 5f;
        private const float BAR = 30f;
        private const int64 SNAP_USEC = 160000;
        private const int64 FADE_USEC = 180000;

        private Gtk.Widget? _anchor = null;
        private bool _dragging = false;
        private Graphene.Rect _live;
        private Graphene.Rect _snap_from;
        private Graphene.Rect _snap_to;
        private Graphene.Rect _snap_now;
        private int64 _snap_start = 0;
        private Graphene.Rect _settle_from;
        private Graphene.Rect _settle_to;
        private int64 _settle_start = 0;
        private bool _settling = false;
        private double _alpha = 0;
        private double _alpha_from = 0;
        private double _alpha_to = 0;
        private int64 _alpha_start = 0;
        private uint _tick = 0;

        static construct {
            set_css_name("resizeframe");
        }

        construct {
            add_css_class("overview-resize-frame");
            can_target = false;
            can_focus = false;
            hexpand = true;
            vexpand = true;
        }

        public bool active {
            get { return _anchor != null || _settling || _alpha > 0; }
        }

        public void show_for(Gtk.Widget anchor) {
            _anchor = anchor;
            _dragging = false;
            _settling = false;
            fade_to(1);
        }

        public void begin_drag() {
            Graphene.Rect r;
            if (!anchor_rect(out r)) return;
            _dragging = true;
            _live = r;
            _snap_now = r;
            _snap_from = r;
            _snap_to = r;
            _snap_start = 0;
            queue_draw();
        }

        public void track(Graphene.Rect live, Graphene.Rect snapped) {
            _live = live;
            if (!_snap_to.equal(snapped)) {
                _snap_from = _snap_now;
                _snap_to = snapped;
                _snap_start = get_frame_clock() != null ? get_frame_clock().get_frame_time() : GLib.get_monotonic_time();
                ensure_tick();
            }
            queue_draw();
        }

        public void settle(Gtk.Widget? anchor) {
            _dragging = false;
            _anchor = null;
            _settle_from = _live;
            Graphene.Rect to = _snap_to;
            if (anchor != null) {
                Graphene.Rect r;
                if (anchor.compute_bounds(this, out r)) to = r;
            }
            _settle_to = to;
            _settling = true;
            _settle_start = GLib.get_monotonic_time();
            fade_to(0);
        }

        public void dismiss() {
            _anchor = null;
            _dragging = false;
            if (!_settling) fade_to(0);
        }

        public void refresh() {
            if (active) queue_draw();
        }

        private bool anchor_rect(out Graphene.Rect r) {
            r = Graphene.Rect();
            if (_anchor == null || !_anchor.get_mapped()) return false;
            return _anchor.compute_bounds(this, out r);
        }

        private void fade_to(double target) {
            _alpha_from = _alpha;
            _alpha_to = target;
            _alpha_start = GLib.get_monotonic_time();
            ensure_tick();
            queue_draw();
        }

        private void ensure_tick() {
            if (_tick != 0) return;
            _tick = add_tick_callback((w, clock) => {
                int64 now = GLib.get_monotonic_time();
                bool busy = false;
                double ta = ((double) (now - _alpha_start) / FADE_USEC).clamp(0, 1);
                _alpha = _alpha_from + (_alpha_to - _alpha_from) * ease(ta);
                if (ta < 1) busy = true;
                if (_snap_start != 0) {
                    double ts = ((double) (now - _snap_start) / SNAP_USEC).clamp(0, 1);
                    _snap_now = lerp(_snap_from, _snap_to, ease(ts));
                    if (ts < 1) busy = true;
                    else _snap_start = 0;
                }
                if (_settling) {
                    double tt = ((double) (now - _settle_start) / SNAP_USEC).clamp(0, 1);
                    _live = lerp(_settle_from, _settle_to, ease(tt));
                    _snap_now = _live;
                    if (tt < 1) busy = true;
                    else if (_alpha <= 0) _settling = false;
                }
                queue_draw();
                if (busy || _settling) return GLib.Source.CONTINUE;
                _tick = 0;
                return GLib.Source.REMOVE;
            });
        }

        private static double ease(double t) {
            double u = 1 - t;
            return 1 - u * u * u;
        }

        private static Graphene.Rect lerp(Graphene.Rect a, Graphene.Rect b, double t) {
            var r = Graphene.Rect();
            r.init((float) (a.origin.x + (b.origin.x - a.origin.x) * t),
                   (float) (a.origin.y + (b.origin.y - a.origin.y) * t),
                   (float) (a.size.width + (b.size.width - a.size.width) * t),
                   (float) (a.size.height + (b.size.height - a.size.height) * t));
            return r;
        }

        public override void snapshot(Gtk.Snapshot snapshot) {
            if (_alpha <= 0.001) return;
            Graphene.Rect frame;
            if (_dragging || _settling) {
                frame = _live;
            } else if (!anchor_rect(out frame)) {
                return;
            }
            var accent = get_color();
            snapshot.push_opacity(_alpha);
            if (_dragging || _settling) {
                var fill = accent;
                fill.alpha = 0.16f;
                var snap = Gsk.RoundedRect();
                snap.init_from_rect(_snap_now, RADIUS);
                snapshot.push_rounded_clip(snap);
                snapshot.append_color(fill, _snap_now);
                snapshot.pop();
            }
            var ring = Gsk.RoundedRect();
            var outer = Graphene.Rect();
            outer.init(frame.origin.x - RING, frame.origin.y - RING, frame.size.width + 2 * RING, frame.size.height + 2 * RING);
            ring.init_from_rect(outer, RADIUS + RING);
            float[] widths = { RING, RING, RING, RING };
            Gdk.RGBA[] colors = { accent, accent, accent, accent };
            snapshot.append_border(ring, widths, colors);
            draw_grips(snapshot, frame, accent);
            snapshot.pop();
        }

        private void draw_grips(Gtk.Snapshot snapshot, Graphene.Rect frame, Gdk.RGBA accent) {
            float x = frame.origin.x, y = frame.origin.y;
            float w = frame.size.width, h = frame.size.height;
            float r = float.min(RADIUS, float.min(w, h) / 2);
            float inset = RING + GRIP / 2 + 3;
            var b = new Gsk.PathBuilder();
            float cx = x + w - r, cy = y + h - r;
            float rr = r + inset;
            b.move_to(cx + rr, cy - r * 0.55f);
            b.line_to(cx + rr, cy);
            b.svg_arc_to(rr, rr, 0, false, true, cx, cy + rr);
            b.line_to(cx - r * 0.55f, cy + rr);
            float my = y + h / 2;
            b.move_to(x + w + inset, my - BAR / 2);
            b.line_to(x + w + inset, my + BAR / 2);
            float mx = x + w / 2;
            b.move_to(mx - BAR / 2, y + h + inset);
            b.line_to(mx + BAR / 2, y + h + inset);
            var path = b.to_path();
            var halo = new Gsk.Stroke(GRIP + 3);
            halo.set_line_cap(Gsk.LineCap.ROUND);
            halo.set_line_join(Gsk.LineJoin.ROUND);
            var shade = Gdk.RGBA() { red = 1, green = 1, blue = 1, alpha = 0.55f };
            snapshot.append_stroke(path, halo, shade);
            var stroke = new Gsk.Stroke(GRIP);
            stroke.set_line_cap(Gsk.LineCap.ROUND);
            stroke.set_line_join(Gsk.LineJoin.ROUND);
            snapshot.append_stroke(path, stroke, accent);
        }

        public override void dispose() {
            if (_tick != 0) {
                remove_tick_callback(_tick);
                _tick = 0;
            }
            _anchor = null;
            base.dispose();
        }
    }
}
