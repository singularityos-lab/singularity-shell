using Sit;
using Sit.LayerShell;

namespace Singularity {

    public class PulseOverlay : Sit.Window {
        private const int CARD_SIZE = 320;
        private const int SHADOW_SPACE = 32;
        private const int SETTLE_MS = 420;
        private const int CANCEL_HOLD_MS = 650;

        private static PulseOverlay? instance = null;

        private Box card;
        private Pulse.TrailView trail;
        private Label label;
        private uint hide_id = 0;
        private uint card_tick = 0;

        public static void setup(Sit.Application app) {
            if (instance != null) return;
            instance = new PulseOverlay(app);
            var service = PulseService.get_default();
            service.stroke_began.connect(() => instance.begin());
            service.stroke.updated.connect(() => instance.refresh());
            service.stroke_ended.connect((match, cancelled) => instance.end(match, cancelled));
        }

        public PulseOverlay(Sit.Application app) {
            Object(application: app);
            init_for_window(this);
            set_namespace(this, "singularity-pulse");
            set_layer(this, Sit.LayerShell.Layer.OVERLAY);
            set_exclusive_zone(this, -1);
            set_keyboard_mode(this, Sit.LayerShell.KeyboardMode.NONE);
            add_css_class("singularity");
            add_css_class("singularity-shell");
            add_css_class("pulse-overlay-window");

            card = new Box(Orientation.VERTICAL, 10);
            card.add_css_class("pulse-overlay");
            card.width_request = CARD_SIZE;
            Singularity.Style.BackgroundEffect.track(this, () => { return new Sit.Widget[] { card }; });

            trail = new Pulse.TrailView();
            trail.stroke = PulseService.get_default().stroke;
            trail.width_request = CARD_SIZE - 36;
            trail.height_request = CARD_SIZE - 80;
            trail.hexpand = true;
            card.append(trail);

            label = new Label("");
            label.add_css_class("pulse-overlay-label");
            label.ellipsize = Pango.EllipsizeMode.END;
            label.max_width_chars = 28;
            label.halign = Align.CENTER;
            card.append(label);

            var holder = new Box(Orientation.VERTICAL, 0);
            holder.margin_top = SHADOW_SPACE;
            holder.margin_bottom = SHADOW_SPACE;
            holder.margin_start = SHADOW_SPACE;
            holder.margin_end = SHADOW_SPACE;
            holder.append(card);
            set_child(holder);

            map.connect(() => {
                var surface = get_surface();
                if (surface != null) surface.set_input_region(new Cairo.Region());
            });
        }

        private void begin() {
            if (PulseService.get_default().recording) return;
            cancel_hide();
            trail.stop_fade();
            label.remove_css_class("cancelled");
            refresh();
            if (!get_visible()) {
                card.opacity = 0.0;
                present();
            }
            animate_card(1.0, 140, null);
        }

        private void refresh() {
            var service = PulseService.get_default();
            var stroke = service.stroke;
            if (service.recording) return;
            if (stroke.cancelled) {
                label.label = _("Gesture Cancelled");
                label.add_css_class("cancelled");
                return;
            }
            label.remove_css_class("cancelled");
            label.label = stroke.match != null ? PulseService.action_title(stroke.match.gesture) : "";
        }

        private void end(Pulse.Match? match, bool cancelled) {
            if (PulseService.get_default().recording) return;
            cancel_hide();
            if (cancelled) {
                label.label = _("Gesture Cancelled");
                label.add_css_class("cancelled");
                hide_id = Timeout.add(CANCEL_HOLD_MS, () => {
                    hide_id = 0;
                    settle(SETTLE_MS);
                    return Source.REMOVE;
                });
                return;
            }
            settle(match != null ? SETTLE_MS : SETTLE_MS / 2);
        }

        private void settle(int duration) {
            trail.fade_out(duration);
            animate_card(0.0, duration, () => {
                set_visible(false);
                PulseService.get_default().stroke.reset();
            });
        }

        private void cancel_hide() {
            if (hide_id != 0) {
                Source.remove(hide_id);
                hide_id = 0;
            }
        }

        private delegate void Done();

        private void animate_card(double target, int duration, owned Done? done) {
            if (card_tick != 0) {
                card.remove_tick_callback(card_tick);
                card_tick = 0;
            }
            double from = card.opacity;
            int64 start = GLib.get_monotonic_time();
            int64 span = int64.max(1, duration) * 1000;
            card_tick = card.add_tick_callback((w, clock) => {
                double t = ((double) (clock.get_frame_time() - start) / span).clamp(0.0, 1.0);
                double eased = 1.0 - Math.pow(1.0 - t, 3.0);
                card.opacity = from + (target - from) * eased;
                if (t >= 1.0) {
                    card_tick = 0;
                    if (done != null) done();
                    return Source.REMOVE;
                }
                return Source.CONTINUE;
            });
        }
    }
}
