using Sit;
using Sit.LayerShell;
// GLib.Markup.escape_text -- used by the attribution overlay to safely
// embed third-party OCS/Bing caption text in a Pango-markup Label.
using GLib;

namespace Singularity {

    public class Background : Sit.Window {
        private Picture picture_a;
        private Picture picture_b;
        private Sit.Overlay wp_stack;
        private Singularity.Animation.TimedAnimation? wp_fade = null;
        private uint wp_fade_serial = 0;
        private Singularity.Animation.MotionBin wp_motion;
        private const double INTRO_SCALE = 1.06;
        // Live-toggle for the attribution overlay. Background.vala reads
        // show-wallpaper-attribution and routes through the existing
        // empty-title-and-empty-author early-return path when false, so
        // toggling it live (via the desktop settings page) hides or
        // re-shows the overlay without waiting for the next wallpaper
        // change. The schema id matches the rest of the shell
        // (desktop_page.vala initialises the same way).
        private GLib.Settings settings;

        // Attribution overlay. wp_stack is the wallpaper cross-fade;
        // the attribution Label sits on top of it in a Sit.Overlay so
        // the wallpaper texture is the lower layer and the text is
        // painted over the corner of the screen. The label is hidden
        // when both WallpaperManager.attribution_title and
        // attribution_author are empty (the schema-default state and
        // the explicit-clear state at every background-picture-uri
        // write site).
        private Sit.Overlay? wp_overlay;
        private Label attribution_label;
        // Loads the attribution-label CSS once per process. Static +
        // null-guarded the same way panel.vala's compact_rows_provider is,
        // since Background windows are created per-monitor and the rules
        // are process-global, not per-instance.
        private static Sit.CssProvider? attribution_css_provider = null;
        // Corner-sample parameters. Sampled as a fractional rect inside
        // the cached medium pixbuf so the sample tracks whatever size
        // the manager uses for its display texture (currently 320x180,
        // but the manager owns that decision). Bottom-left, 40% width x
        // 30% height, with a small margin from the very edge so the
        // sample doesn't include the empty space around the label.
        private const double CORNER_SAMPLE_W_FRAC = 0.40;
        private const double CORNER_SAMPLE_H_FRAC = 0.30;
        private const double CORNER_SAMPLE_X_LEFT = 0.0;
        private const double CORNER_SAMPLE_X_RIGHT = 1.0 - CORNER_SAMPLE_W_FRAC;
        private const double CORNER_SAMPLE_Y_TOP = 1.0 - 0.65 - CORNER_SAMPLE_H_FRAC;
        private const double CORNER_SAMPLE_Y_BOTTOM = 0.65;
        // Pixel margin from the screen edge to the attribution label.
        // Bottom-left is clear of the dock (which is bottom-anchored
        // and horizontally centered) at any reasonable screen width,
        // but a 24px gutter keeps the scrim from clipping into the
        // screen edge on rounded displays / ultrawide aspects.
        private const int ATTRIBUTION_MARGIN = 24;
        // topbar_lum_threshold -- copied from panel.vala (kept in sync
        // with that constant by convention rather than a shared header,
        // matching how the rest of the codebase pairs these CSS-class
        // and contrast decisions). Above this luminance the wallpaper
        // under the corner is "light", and the overlay switches to
        // dark text; below it stays light text. 0.72 matches the
        // value panel.vala uses for the top band.
        private const double ATTRIBUTION_LUM_THRESHOLD = 0.72;

        public signal void first_painted();
        private bool _first_painted_done = false;

        private ulong panel_handler = 0;

        public override void dispose() {
            if (panel_handler != 0) {
                AppSystem.get_default().disconnect(panel_handler);
                panel_handler = 0;
            }
            base.dispose();
        }

        public Background(Sit.Application app, Gdk.Monitor? monitor = null) {
            Object(application: app);
            init_for_window(this);
            if (monitor != null) {
                Sit.LayerShell.set_monitor(this, monitor);
            }
            set_layer(this, Sit.LayerShell.Layer.BACKGROUND);
            set_anchor(this, Sit.LayerShell.Edge.TOP, true);
            set_anchor(this, Sit.LayerShell.Edge.BOTTOM, true);
            set_anchor(this, Sit.LayerShell.Edge.LEFT, true);
            set_anchor(this, Sit.LayerShell.Edge.RIGHT, true);
            set_exclusive_zone(this, -1);
            add_css_class("singularity");
            add_css_class("singularity-shell");
            add_css_class("background-window");
            ensure_attribution_css();

            picture_a = new Picture();
            picture_a.content_fit = ContentFit.COVER;
            picture_b = new Picture();
            picture_b.content_fit = ContentFit.COVER;

            wp_stack = new Sit.Overlay();
            wp_stack.set_child(picture_a);
            picture_b.opacity = 0.0;
            picture_b.can_target = false;
            wp_stack.add_overlay(picture_b);

            // events. can_target=false is GTK4's correct way to make a
            // widget hit-test-transparent; setting can_focus=false
            // prevents the label from grabbing Tab focus out of the
            // desktop. The scrim + padding + font live in the
            // `attribution-label` CSS class, loaded by
            // ensure_attribution_css() above (wallpaper-specific styling
            // lives here, not in libsingularity, per review on
            // libsingularity#13). The `light-bg` class on the Background
            // window (toggled below) is the same one panel.vala uses, so
            // the contrast rule is consistent across panel + overlay.
            attribution_label = new Label("");
            attribution_label.add_css_class("attribution-label");
            attribution_label.margin_start = ATTRIBUTION_MARGIN;
            attribution_label.margin_end = ATTRIBUTION_MARGIN;
            attribution_label.margin_bottom = ATTRIBUTION_MARGIN;
            attribution_label.margin_top = ATTRIBUTION_MARGIN;
            attribution_label.visible = false;
            attribution_label.can_focus = false;
            attribution_label.can_target = false;
            attribution_label.wrap = true;
            attribution_label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            attribution_label.lines = 2;
            attribution_label.ellipsize = Pango.EllipsizeMode.END;
            attribution_label.max_width_chars = 40;
            wp_overlay = new Sit.Overlay();
            wp_motion = new Singularity.Animation.MotionBin(wp_stack);
            wp_overlay.set_child(wp_motion);
            wp_overlay.add_overlay(attribution_label);
            set_child(wp_overlay);

            var manager = WallpaperManager.get_default();
            // GSettings backing for the attribution toggle. Same schema id
            // string as desktop_page.vala (dev.sinty.desktop). The
            // changed[] handler re-runs update_attribution() so flipping
            // the toggle in Settings immediately hides or re-shows the
            // overlay for the wallpaper that's currently displayed.
            settings = new GLib.Settings("dev.sinty.desktop");
            settings.changed.connect((key) => {
                if (key == "show-wallpaper-attribution") {
                    update_attribution(WallpaperManager.get_default());
                } else if (key == "wallpaper-attribution-position") {
                    update_attribution_position();
                }
            });
            update_attribution_position();
            panel_handler = AppSystem.get_default().notify["shell-panel-height"].connect(() => update_attribution_position());
            // First load: set both pictures to avoid flash, no animation needed
            if (manager.display_texture != null) {
                picture_a.set_paintable(manager.display_texture);
            }
            manager.wallpaper_changed.connect(() => {
                update_wallpaper(manager);
                update_attribution(manager);
            });
            // Initial bind for the case where WallpaperManager already
            // has a display_texture and attribution on startup (warm
            // restart): wallpaper_changed would not re-fire, so we
            // call update_attribution() once explicitly.
            update_attribution(manager);
            map.connect_after(() => {
                if (_first_painted_done) return;
                if (manager.display_texture != null) {
                    emit_after_next_paint();
                    return;
                }
                ulong loaded = 0;
                loaded = manager.wallpaper_changed.connect(() => {
                    if (manager.display_texture == null) return;
                    manager.disconnect(loaded);
                    emit_after_next_paint();
                });
            });

            present();
            var click_controller = new GestureClick();
            click_controller.button = 3;
            click_controller.pressed.connect((n_press, x, y) => {
                show_context_menu(x, y);
            });
            ((Sit.Widget)this).add_controller(click_controller);

            // Left-click on desktop, switch global menu to OS menu
            var left_click = new GestureClick();
            left_click.button = 1;
            left_click.pressed.connect((n_press, x, y) => {
                AppSystem.get_default().notify_desktop_focused();
            });
            ((Sit.Widget)this).add_controller(left_click);
        }

        private void emit_after_next_paint() {
            var clock = get_frame_clock();
            if (clock == null) {
                GLib.Timeout.add(50, () => { emit_first_painted(); return GLib.Source.REMOVE; });
                return;
            }
            ulong handler = 0;
            handler = clock.after_paint.connect(() => {
                clock.disconnect(handler);
                emit_first_painted();
            });
            queue_draw();
        }

        private void emit_first_painted() {
            if (_first_painted_done) return;
            _first_painted_done = true;
            first_painted();
        }

        public void play_intro() {
            if (Singularity.Motion.reduced()) return;
            wp_motion.scale = INTRO_SCALE;
            Singularity.Motion.tween(wp_motion, "scale", 1.0,
                Singularity.Motion.Duration.SCENE, Singularity.Motion.Curve.EMPHASIZED);
        }

        private const string ATTRIBUTION_CSS = """
.background-window .attribution-label {
    font-size: 13px;
    font-weight: 400;
}
.background-window.light-bg .attribution-label {
    color: black;
    text-shadow: 0 1px 3px alpha(white, 0.55), 0 1px 1px alpha(white, 0.75);
}
.background-window:not(.light-bg) .attribution-label {
    color: white;
    text-shadow: 0 1px 3px alpha(black, 0.55), 0 1px 1px alpha(black, 0.75);
}
""";

        // Registers ATTRIBUTION_CSS once per process, the same way
        // panel.vala's compact_rows_provider is registered: a static
        // nullable CssProvider, guarded by a null-check, loaded on first
        // Background construction.
        private static void ensure_attribution_css() {
            if (attribution_css_provider != null) return;
            var display = Gdk.Display.get_default();
            if (display == null) return;
            attribution_css_provider = new Sit.CssProvider();
            attribution_css_provider.load_from_string(ATTRIBUTION_CSS);
            Sit.StyleContext.add_provider_for_display(
                display,
                attribution_css_provider,
                Sit.STYLE_PROVIDER_PRIORITY_APPLICATION
            );
        }

        // Bind the attribution overlay to the WallpaperManager. Called
        // on every wallpaper_changed signal -- which now fires on URI
        // changes AND on attribution-only changes (see WallpaperManager
        // reload()), so a single signal covers both cases.
        //
        // Text format: title (bold) and author (dim-label) concatenated
        // with a middle-dot separator. Markup-escape both because the
        // data comes from third-party OCS / Bing caption strings that
        // the parsers accept leniently -- an unescaped & < > in the
        // text would otherwise be a Pango parse error and crash the
        // label render.
        //
        // Contrast: sample the bottom-left corner rectangle from
        // WallpaperManager.corner_luminance_frac() and compare against
        // ATTRIBUTION_LUM_THRESHOLD. Above threshold = light
        // background under the text = use dark text via .light-bg
        // class on the Background window; below = dark background =
        // use light text. Same `light-bg` CSS class the panel uses,
        // extended in the stylesheet for .background-window.light-bg.
        private void update_attribution(WallpaperManager manager) {
            string title = manager.attribution_title ?? "";
            string author = manager.attribution_author ?? "";
            // The user-toggleable show-wallpaper-attribution gsettings key
            // shares the same early-return path as the no-title-and-no-author
            // case below: when the overlay is hidden for any reason we
            // clear the contrast class too, so re-enabling the toggle (or
            // loading a wallpaper that carries attribution) re-samples
            // cleanly on the next wallpaper_changed.
            if (!settings.get_boolean("show-wallpaper-attribution")) {
                title = "";
                author = "";
            }
            if (title == "" && author == "") {
                attribution_label.visible = false;
                attribution_label.label = "";
                // Remove the contrast class too: a hidden overlay
                // shouldn't keep the .light-bg class set on the
                // window, because if a future wallpaper is loaded
                // without attribution we still want the window to
                // re-sample cleanly on the next wallpaper_changed.
                remove_css_class("light-bg");
                return;
            }
            string safe_title = Markup.escape_text(title, -1);
            string safe_author = Markup.escape_text(author, -1);
            string markup;
            if (title != "" && author != "") {
                markup = "<b>%s</b>  ·  %s".printf(safe_title, safe_author);
            } else if (title != "") {
                markup = "<b>%s</b>".printf(safe_title);
            } else {
                markup = safe_author;
            }
            // CSS class is not a supported Pango span attribute.
            attribution_label.set_markup(markup);
            attribution_label.visible = true;

            string sample_position = settings.get_string("wallpaper-attribution-position");
            double sample_x = (sample_position == "top-right" || sample_position == "bottom-right")
                ? CORNER_SAMPLE_X_RIGHT : CORNER_SAMPLE_X_LEFT;
            double sample_y = (sample_position == "top-left" || sample_position == "top-right")
                ? CORNER_SAMPLE_Y_TOP : CORNER_SAMPLE_Y_BOTTOM;
            double lum = manager.corner_luminance_frac(
                sample_x,
                sample_y,
                CORNER_SAMPLE_W_FRAC,
                CORNER_SAMPLE_H_FRAC);
            if (lum >= 0.0) {
                bool light_bg = lum > ATTRIBUTION_LUM_THRESHOLD;
                if (light_bg) add_css_class("light-bg");
                else remove_css_class("light-bg");
            }
        }

        private void update_attribution_position() {
            string position = settings.get_string("wallpaper-attribution-position");
            bool at_top = position == "top-left" || position == "top-right";
            attribution_label.margin_top = ATTRIBUTION_MARGIN
                + (at_top ? AppSystem.get_default().shell_panel_height : 0);
            switch (position) {
                case "top-left":
                    attribution_label.halign = Align.START;
                    attribution_label.valign = Align.START;
                    attribution_label.xalign = 0.0f;
                    attribution_label.yalign = 0.0f;
                    attribution_label.justify = Justification.LEFT;
                    break;
                case "top-right":
                    attribution_label.halign = Align.END;
                    attribution_label.valign = Align.START;
                    attribution_label.xalign = 1.0f;
                    attribution_label.yalign = 0.0f;
                    attribution_label.justify = Justification.RIGHT;
                    break;
                case "bottom-right":
                    attribution_label.halign = Align.END;
                    attribution_label.valign = Align.END;
                    attribution_label.xalign = 1.0f;
                    attribution_label.yalign = 1.0f;
                    attribution_label.justify = Justification.RIGHT;
                    break;
                default:
                    attribution_label.halign = Align.START;
                    attribution_label.valign = Align.END;
                    attribution_label.xalign = 0.0f;
                    attribution_label.yalign = 1.0f;
                    attribution_label.justify = Justification.LEFT;
                    break;
            }
            attribution_label.queue_allocate();
            if (wp_overlay != null) wp_overlay.queue_allocate();
        }

        private void update_wallpaper(WallpaperManager manager) {
            var texture = manager.display_texture;
            if (texture == null) return;
            if (wp_fade != null) {
                var previous = wp_fade;
                wp_fade = null;
                wp_fade_serial++;
                previous.pause();
                if (picture_b.paintable != null && picture_b.opacity >= 0.5) picture_a.set_paintable(picture_b.paintable);
            }
            if (picture_a.paintable == null || picture_a.paintable == texture) {
                picture_a.set_paintable(texture);
                picture_b.set_paintable(null);
                picture_b.opacity = 0.0;
                return;
            }
            picture_b.set_paintable(texture);
            picture_b.opacity = 0.0;
            var fade = new Singularity.Animation.TimedAnimation.with_curve(picture_b, 0.0, 1.0,
                Singularity.Motion.Duration.SCENE, Singularity.Motion.Curve.LINEAR);
            fade.reduced_mode = Singularity.Animation.ReducedMode.SHORTEN;
            fade.set_sink((value) => picture_b.opacity = value);
            uint serial = ++wp_fade_serial;
            fade.done.connect(() => {
                if (serial != wp_fade_serial) return;
                wp_fade = null;
                picture_a.set_paintable(texture);
                picture_b.opacity = 0.0;
                picture_b.set_paintable(null);
            });
            wp_fade = fade;
            fade.play();
        }

        private void show_context_menu(double x, double y) {
            var menu = new Singularity.Widgets.ContextMenu(this);
            Gdk.Rectangle rect = { (int)x, (int)y, 1, 1 };
            menu.set_pointing_to(rect);
            menu.add_item("Set Background", "preferences-desktop-wallpaper-symbolic", () => {
                var app = (SingularityApp)application;
                app.open_settings_page("background");
            });
            menu.add_item("Settings", "emblem-system-symbolic", () => {
                var app = (SingularityApp)application;
                app.open_settings_page("home");
            });
            menu.popup();
        }
    }
}
