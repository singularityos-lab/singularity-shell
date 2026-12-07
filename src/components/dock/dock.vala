using Sit;
using Sit.LayerShell;
using Gee;

namespace Singularity {

    public class Dock : Sit.Window, Singularity.DebugInspectable {
        private Box dock_box;
        private DockMotionHints? motion_hints = null;
        private DockMagnifier magnifier;
        private Overlay main_container;
        private Singularity.Animation.MotionBin intro_motion;
        private Singularity.Animation.MotionBin hide_motion;
        private Box layout_surface;
        private Box start_area;
        private ScrolledWindow start_viewport;
        private Box end_area;
        private ScrolledWindow center_viewport;
        private ScrolledWindow end_viewport;
        private DockResourcesArea resources_area;
        private Box center_wrapper;
        private HashMap<string, Sit.Widget> layout_items = new HashMap<string, Sit.Widget>();
        private BarLayout? bar_layout;
        private BarLayoutEditController? layout_editor;
        private bool saving_bar_layout = false;
        private AppSystem app_system;
        private string visibility_mode;
        private string dock_style;
        private string dock_alignment;
        private bool panel_fusion;
        private Label clock_label;
        private uint _refresh_timeout_id = 0;
        private bool _app_items_dirty = false;
        private HashMap<string, Sit.Widget> _item_cache = new HashMap<string, Sit.Widget>();
        private int _cached_icon_size = -1;
        private Gee.HashSet<string>? _open_apps = null;
        private bool _cached_extended = false;
        private bool _intro_played = false;
        private bool _refreshed_once = false;
        private bool _intro_pending = false;
        private bool _hidden_for_fullscreen = false;
        // Set by teardown(), which destroy() runs. A destroyed dock stays alive
        // while any closure still references it, and a GTK4 window can be shown
        // again after destroy(), so every path that maps the dock checks this.
        private bool _disposed = false;
        private Singularity.SignalBag _signals = new Singularity.SignalBag();
        private ulong _sig_clock = 0;
        private bool is_primary = true;
        private Gdk.Monitor? gdk_monitor = null;
        private Gee.List<Gdk.Monitor> secondary_monitors = new ArrayList<Gdk.Monitor>();
        private bool autohide = false;
        private bool intellihide = false;
        private bool _enabled = true;
        private bool _hovered = false;
        private bool _hidden = false;
        private bool _overview_active = false;
        private int64 _hover_start_us = 0;
        private const int64 HOVER_GRACE_US = 600000;
        private const double INTRO_DISTANCE = 62.0;
        private uint _slide_timer_id = 0;
        private uint _fade_timer_id = 0;
        private uint _leave_timeout_id = 0;
        private Sit.Window? _reveal_barrier = null;
        private Sit.LayerShell.Edge _reveal_barrier_edge = Sit.LayerShell.Edge.BOTTOM;
        private int _last_dimension = 0;
        private int _current_margin = 0;
        private int _rest_margin = 0;
        private bool _menu_open = false;
        private Gee.ArrayList<Singularity.DockContextMenuProvider> _menu_providers =
            new Gee.ArrayList<Singularity.DockContextMenuProvider>();
        private Gee.ArrayList<Singularity.DockItemExtension> _item_extensions =
            new Gee.ArrayList<Singularity.DockItemExtension>();
        private HashMap<Singularity.DockItemExtension, ulong> _item_extension_handlers =
            new HashMap<Singularity.DockItemExtension, ulong>();
        private HashSet<string> _kept_expanded = new HashSet<string>();
        private int _expanded_count = 0;
        private Sit.Popover? _preview_popover = null;
        private uint _preview_dismiss_id = 0;
        private uint _preview_show_id = 0;
        private bool _preview_open = false;
        private string? _preview_app_id = null;
        private bool _dock_pinned = false;
        private Singularity.DockDBusService? _dbus_service = null;
        private GLib.Settings _settings;
        private ulong _sig_config_changed = 0;
        private ulong _sig_apps_changed = 0;
        private ulong _sig_running_apps_changed = 0;
        private ulong _sig_app_focused = 0;
        private ulong _sig_window_focused = 0;
        private ulong _sig_pulse_app = 0;
        private ulong _sig_any_maximized = 0;
        private ulong _sig_window_output = 0;
        private ulong _sig_app_title_changed = 0;
        private ulong _sig_workspaces_changed = 0;
        private ulong _sig_any_fullscreen = 0;
        private ulong _sig_app_closed = 0;
        private ulong _sig_background_effect = 0;
        private ulong _sig_blur_strength = 0;
        private Widget _corner_bl;
        private Widget _corner_br;


        public void set_secondary_monitors(Gee.List<Gdk.Monitor> monitors) {
            secondary_monitors = monitors;
            schedule_refresh();
        }

        public Gdk.Monitor? get_target_monitor() {
            return gdk_monitor;
        }

        public Dock(Sit.Application app, bool is_primary = true, Gdk.Monitor? target_monitor = null) {
            Object(application: app);
            this.is_primary = is_primary;
            this.gdk_monitor = target_monitor;
            app_system = AppSystem.get_default();
            _settings = new GLib.Settings("dev.sinty.desktop");

            init_for_window(this);
            var _shell_mon = target_monitor ?? find_shell_monitor();
            if (_shell_mon != null) Sit.LayerShell.set_monitor(this, _shell_mon);
            set_layer(this, Sit.LayerShell.Layer.OVERLAY);
            // Manual exclusive zone: exclude the bottom shadow margin so windows
            // snap to the visual dock edge, not the shadow area.
            set_exclusive_zone(this, 0);
            set_anchor(this, Sit.LayerShell.Edge.BOTTOM, true);
            set_anchor(this, Sit.LayerShell.Edge.LEFT, true);
            set_anchor(this, Sit.LayerShell.Edge.RIGHT, true);

            add_css_class("singularity");
            add_css_class("singularity-shell");

            var dock_overlay = new Overlay();
            dock_overlay.overflow = Overflow.VISIBLE;
            set_child(dock_overlay);
            main_container = new Overlay();
            main_container.add_css_class("dock-container");
            main_container.overflow = Overflow.VISIBLE;
            intro_motion = new Singularity.Animation.MotionBin(main_container);
            hide_motion = new Singularity.Animation.MotionBin(intro_motion);
            _signals.add(HomeCover.get_default(), HomeCover.get_default().shift_changed.connect((m, shift) => {
                var mon = get_target_monitor() ?? _shell_mon;
                if (m != mon || is_dock_vertical()) return;
                hide_motion.translate_x = shift;
                update_input_region();
            }));
            dock_overlay.set_child(hide_motion);

            layout_surface = new Box(Orientation.HORIZONTAL, 0);
            layout_surface.hexpand = true;
            layout_surface.vexpand = true;
            layout_surface.can_target = false;
            main_container.set_child(layout_surface);

            _corner_bl = create_corner_hint("corner-hint-bl");
            _corner_bl.can_target = false;
            _corner_bl.halign = Align.START;
            _corner_bl.valign = Align.END;
            dock_overlay.add_overlay(_corner_bl);

            _corner_br = create_corner_hint("corner-hint-br");
            _corner_br.can_target = false;
            _corner_br.halign = Align.END;
            _corner_br.valign = Align.END;
            dock_overlay.add_overlay(_corner_br);

            // Hide the dock until the first refresh has populated it -
            // otherwise the user sees an empty rounded pill flash on screen
            // before icons appear (schedule_refresh runs after 150ms).
            // The intro animation is kicked off from refresh() the first
            // time it runs, so the slide-up + fade-in is in sync with the
            // moment the items actually exist.
            if (is_primary) main_container.opacity = 0;

            start_area = new Box(Orientation.HORIZONTAL, 5);
            start_viewport = create_layout_viewport(start_area, "dock-start-area");
            start_viewport.add_css_class("dock-layout-start");
            start_viewport.halign = Align.START;
            start_viewport.valign = Align.CENTER;
            main_container.add_overlay(start_viewport);

            center_wrapper = new Box(Orientation.HORIZONTAL, 5);
            center_viewport = create_layout_viewport(center_wrapper, "dock-layout-center");
            center_viewport.halign = Align.CENTER;
            center_viewport.valign = Align.CENTER;
            main_container.add_overlay(center_viewport);

            dock_box = new Box(Orientation.HORIZONTAL, 5);
            dock_box.halign = Align.CENTER;
            magnifier = new DockMagnifier(dock_box, _settings);
            if (magnifier.enabled) add_css_class("magnify-active");
            _signals.add(magnifier, magnifier.changed.connect(() => {
                if (magnifier.enabled) add_css_class("magnify-active");
                else remove_css_class("magnify-active");
                update_gap();
                update_layout_viewports();
                update_dock_reservation();
            }));
            center_wrapper.append(dock_box);
            motion_hints = new DockMotionHints(this, dock_box, (id) => {
                return app_system.window_aliases(id);
            });
            dock_visibility_changed.connect((hidden) => {
                if (motion_hints != null) motion_hints.set_hidden(hidden);
            });
            layout_items["applications"] = dock_box;

            // Resources (files / folders / links dropped on the
            // dock) are rendered as ordinary dock items inside dock_box via
            // refresh(); this helper holds their persistence + visuals.
            resources_area = new DockResourcesArea();
            resources_area.changed.connect(schedule_refresh);

            end_area = new Box(Orientation.HORIZONTAL, 5);
            end_viewport = create_layout_viewport(end_area, "dock-end-area");
            end_viewport.add_css_class("dock-layout-end");
            end_viewport.halign = Align.END;
            end_viewport.valign = Align.CENTER;
            main_container.add_overlay(end_viewport);

            start_viewport.hadjustment.changed.connect(align_layout_viewports);
            start_viewport.vadjustment.changed.connect(align_layout_viewports);
            start_viewport.hadjustment.value_changed.connect(align_layout_viewports);
            start_viewport.vadjustment.value_changed.connect(align_layout_viewports);
            center_viewport.hadjustment.changed.connect(align_layout_viewports);
            center_viewport.vadjustment.changed.connect(align_layout_viewports);
            center_viewport.hadjustment.value_changed.connect(align_layout_viewports);
            center_viewport.vadjustment.value_changed.connect(align_layout_viewports);
            end_viewport.hadjustment.changed.connect(align_layout_viewports);
            end_viewport.vadjustment.changed.connect(align_layout_viewports);
            end_viewport.hadjustment.value_changed.connect(align_layout_viewports);
            end_viewport.vadjustment.value_changed.connect(align_layout_viewports);

            layout_editor = new BarLayoutEditController(
                _settings,
                "dock",
                start_area,
                center_wrapper,
                end_area,
                layout_items,
                { "overview", "applications", "system", "clock" },
                { _("Overview"), _("Applications"), _("System Status"), _("Clock") }
            );
            _signals.add(layout_editor, layout_editor.move_requested.connect((item_id, section, index) => {
                if (bar_layout != null && bar_layout.move(item_id, section, index)) save_bar_layout();
            }));
            _signals.add(layout_editor, layout_editor.edit_mode_changed.connect(() => {
                update_layout_viewports();
                update_visibility_mode();
                update_autohide_state();
                if (!_settings.get_boolean("bar-layout-edit-mode") && _hidden_for_fullscreen) {
                    set_layer(this, Sit.LayerShell.Layer.BACKGROUND);
                }
                update_input_region();
            }));
            update_layout_viewports();

            add_css_class("dock-window");

            _badges_shown = FocusManager.get_default().show_badges;
            _signals.add(FocusManager.get_default(), FocusManager.get_default().changed.connect(() => {
                bool shown = FocusManager.get_default().show_badges;
                if (shown == _badges_shown) return;
                _badges_shown = shown;
                force_rebuild();
            }));

            _sig_background_effect = _settings.changed["background-effect"].connect(
                update_background_effect);
            _sig_blur_strength = _settings.changed["blur-strength"].connect(
                update_background_effect);
            map.connect_after(update_background_effect);

            _sig_config_changed = app_system.config_changed.connect((key) => {
                if (key == "pinned-apps" || key == "dock-extended-mode" || key == "dock-icon-size") {
                    schedule_refresh();
                    if (panel_fusion) update_fusion();
                    if (key == "dock-icon-size") update_layout_surface_size();
                }
                if (key == "dock-visibility-mode") update_visibility_mode();
                if (key == "dock-position") {
                    update_position();
                    // Item geometry depends on orientation (pill horizontal vs
                    // vertical, slide-direction, indicator strip side). Rebuild
                    // existing items so they switch with the dock layout.
                    force_rebuild();
                }
                if (key == "dock-style") { update_style(); update_fusion(); schedule_refresh(); }
                if (key == "dock-alignment") update_alignment();
                if (key == "dock-layout-left" || key == "dock-layout-center" || key == "dock-layout-right") {
                    if (!saving_bar_layout) reload_bar_layout();
                }
                if (key == "panel-fusion") {
                    update_fusion();
                    close_layer_window (this);
                    update_visibility_mode();
                    pulse_frame_clock();
                }
                if (key == "dock-gap") update_gap();
                if (key == "dock-autohide") {
                    autohide = _settings.get_boolean("dock-autohide");
                    update_autohide_state();
                }
                if (key == "dock-intellihide") {
                    intellihide = _settings.get_boolean("dock-intellihide");
                    update_autohide_state();
                }
                if (key == "tiling-enabled" || key == "tiling-layout") {
                    update_visibility_mode();
                    update_dock_reservation();
                    schedule_refresh();
                }
                if (key == "dock-enabled") {
                    _enabled = _settings.get_boolean("dock-enabled");
                    if (!_enabled) {
                        close_layer_window (this);
                        set_exclusive_zone(this, 0);
                        app_system.shell_dock_height = 0;
                        _set_reveal_barrier_active(false);
                    } else {
                        present();
                        update_settings();
                    }
                }
            });

            _sig_apps_changed = app_system.apps_changed.connect(() => {
                _app_items_dirty = true;
                schedule_refresh();
            });
            _sig_running_apps_changed = app_system.running_apps_changed.connect(schedule_refresh);
            _sig_app_focused = app_system.app_focused.connect(update_active_app);
            _sig_window_focused = app_system.window_focused.connect((handle) => {
                update_active_window(handle);
                update_fullscreen_mode();
            });
            _sig_pulse_app = app_system.pulse_app_requested.connect(pulse_app_icon);

            _sig_any_maximized = app_system.any_maximized_changed.connect(() => {
                update_autohide_state();
            });
            _sig_window_output = app_system.window_output_changed.connect((handle) => {
                update_autohide_state();
            });

            var motion = new Sit.EventControllerMotion();
            motion.enter.connect(() => {
                if (_leave_timeout_id != 0) {
                    GLib.Source.remove(_leave_timeout_id);
                    _leave_timeout_id = 0;
                }
                _hovered = true;
                _hover_start_us = GLib.get_monotonic_time();
                update_autohide_state();
            });
            motion.leave.connect(() => {
                if (_leave_timeout_id != 0) GLib.Source.remove(_leave_timeout_id);
                _leave_timeout_id = GLib.Timeout.add(300, () => {
                    _leave_timeout_id = 0;
                    if (GLib.get_monotonic_time() - _hover_start_us < HOVER_GRACE_US) {
                        _leave_timeout_id = GLib.Timeout.add((uint)((HOVER_GRACE_US - (GLib.get_monotonic_time() - _hover_start_us)) / 1000 + 50), () => {
                            _leave_timeout_id = 0;
                            _hovered = false;
                            update_autohide_state();
                            return GLib.Source.REMOVE;
                        });
                        return GLib.Source.REMOVE;
                    }
                    var surface = get_surface();
                    if (surface != null) {
                        var display = Gdk.Display.get_default();
                        var seat = display?.get_default_seat();
                        var pointer = seat?.get_pointer();
                        if (pointer != null) {
                            double cx, cy;
                            Gdk.ModifierType mod_type;
                            if (surface.get_device_position(pointer, out cx, out cy, out mod_type)) {
                                return GLib.Source.REMOVE;
                            }
                        }
                    }
                    _hovered = false;
                    update_autohide_state();
                    return GLib.Source.REMOVE;
                });
            });
            // Attach to the window widget so the hot-strip at the screen edge
            // (visible when dock is hidden) reliably fires enter/leave.
            ((Sit.Widget) this).add_controller(motion);
            map.connect_after(() => update_input_region());

            _sig_app_title_changed = app_system.app_title_changed.connect((win) => {
                Widget? child = dock_box.get_first_child();
                while (child != null) {
                    void* handle = child.get_data<void*>("win_handle");
                    if (handle == win.handle) {
                        var lbl = child.get_data<Label>("title_label");
                        if (lbl != null) lbl.label = win.title;
                        break;
                    }
                    child = child.get_next_sibling();
                }
            });

            _sig_workspaces_changed = app_system.workspaces_changed.connect(() => {
                schedule_refresh();
                update_autohide_state();
            });
            _sig_any_fullscreen = app_system.any_fullscreen_changed.connect(() => {
                update_fullscreen_mode();
            });
            _sig_app_closed = app_system.app_closed.connect((handle) => {
                update_fullscreen_mode();
                schedule_refresh();
            });

            update_settings();
            schedule_refresh();

            var plugin_ctx = Singularity.PluginManager.get_default().get_context();
            _signals.add(plugin_ctx, plugin_ctx.dock_context_menu_provider_added.connect((provider) => {
                _menu_providers.add(provider);
            }));
            _signals.add(plugin_ctx, plugin_ctx.dock_context_menu_provider_removed.connect((provider) => {
                _menu_providers.remove(provider);
            }));
            _signals.add(plugin_ctx, plugin_ctx.dock_item_extension_added.connect(register_item_extension));
            _signals.add(plugin_ctx, plugin_ctx.dock_item_extension_removed.connect(unregister_item_extension));

            // Load the kept-expanded set
            foreach (string s in _settings.get_strv("dock-pinned-suffixes")) {
                if (s != null && s.length > 0) _kept_expanded.add(s);
            }

            // Primary dock owns the DBus service so multi-monitor doesn't conflict
            if (is_primary) {
                _dbus_service = Singularity.DockDBusService.get_default();
                register_item_extension(_dbus_service);
                _menu_providers.add(_dbus_service);
            }
            update_clock();
            _sig_clock = SharedClock.get_default().minute_changed.connect(() => update_clock());
            setup_dnd();

        }

        private void update_background_effect() {
            Sit.Widget[] shapes = dock_style == "panel"
                ? new Sit.Widget[] { main_container }
                : new Sit.Widget[] { start_viewport, center_viewport, end_viewport };
            Singularity.Style.BackgroundEffect.apply_shapes(this, shapes,
                Singularity.Style.BackgroundEffect.read(_settings));
        }

        private void update_settings() {
            _enabled = _settings.get_boolean("dock-enabled");
            autohide = _settings.get_boolean("dock-autohide");
            intellihide = _settings.get_boolean("dock-intellihide");
            update_style();
            update_visibility_mode();
            update_alignment();
            update_fusion();
            update_position();
            update_gap();
            update_autohide_state();
        }

        private void update_gap() {
            int gap = _settings.get_int("dock-gap");
            string pos = _settings.get_string("dock-position");
            // Reset all margins
            main_container.margin_top = 0;
            main_container.margin_bottom = 0;
            main_container.margin_start = 0;
            main_container.margin_end = 0;
            set_margin(this, Sit.LayerShell.Edge.BOTTOM, 0);
            set_margin(this, Sit.LayerShell.Edge.LEFT, 0);
            set_margin(this, Sit.LayerShell.Edge.RIGHT, 0);
            set_margin(this, Sit.LayerShell.Edge.TOP, 0);
            _rest_margin = 0;
            if (dock_style == "panel") {
                _current_margin = 0;
                return;
            }
            if (pos == "left") {
                _current_margin = gap;
                _rest_margin = gap;
                set_margin(this, Sit.LayerShell.Edge.LEFT, gap);
                main_container.margin_end = gap + magnifier.headroom(true);
            } else if (pos == "right") {
                _current_margin = gap;
                _rest_margin = gap;
                set_margin(this, Sit.LayerShell.Edge.RIGHT, gap);
                main_container.margin_start = gap + magnifier.headroom(true);
            } else {
                _current_margin = gap;
                // The dock-box casts a 16px bottom shadow that lives in the
                // container's bottom margin. Pull the surface down by that
                // much so the shadow is not clipped at the surface edge,
                // while the dock stays at the same visual gap (#162).
                _rest_margin = int.max(0, gap - 21);
                set_margin(this, Sit.LayerShell.Edge.BOTTOM, _rest_margin);
                main_container.margin_top = gap + magnifier.headroom(true);
            }
        }

        private void update_position() {
            string pos = _settings.get_string("dock-position");

            set_anchor(this, Sit.LayerShell.Edge.BOTTOM, false);
            set_anchor(this, Sit.LayerShell.Edge.LEFT, false);
            set_anchor(this, Sit.LayerShell.Edge.RIGHT, false);
            set_anchor(this, Sit.LayerShell.Edge.TOP, false);

            dock_box.orientation = Orientation.HORIZONTAL;
            start_area.orientation = Orientation.HORIZONTAL;
            start_viewport.halign = Align.START;
            start_viewport.valign = Align.CENTER;
            center_wrapper.orientation = Orientation.HORIZONTAL;
            center_viewport.halign = Align.CENTER;
            center_viewport.valign = Align.CENTER;
            end_area.orientation = Orientation.HORIZONTAL;
            end_viewport.halign = Align.END;
            end_viewport.valign = Align.CENTER;

            // Always anchor along the perpendicular axis as well, even in
            // floating mode. With a single-edge anchor labwc keeps the
            // surface's top-left fixed across size changes, causing the
            // dock to visibly shift. Anchoring both perpendicular edges
            // makes the surface span the full screen dimension while the
            // content (dock_box) stays centered via halign - the visual
            // pill never moves, content scrolls inside it smoothly.

            if (pos == "left") {
                set_anchor(this, Sit.LayerShell.Edge.LEFT, true);
                set_anchor(this, Sit.LayerShell.Edge.TOP, true);
                set_anchor(this, Sit.LayerShell.Edge.BOTTOM, true);
                dock_box.orientation = Orientation.VERTICAL;
                start_area.orientation = Orientation.VERTICAL;
                start_viewport.halign = Align.CENTER;
                start_viewport.valign = Align.START;
                center_wrapper.orientation = Orientation.VERTICAL;
                center_viewport.halign = Align.CENTER;
                center_viewport.valign = Align.CENTER;
                end_area.orientation = Orientation.VERTICAL;
                end_viewport.halign = Align.CENTER;
                end_viewport.valign = Align.END;
            } else if (pos == "right") {
                set_anchor(this, Sit.LayerShell.Edge.RIGHT, true);
                set_anchor(this, Sit.LayerShell.Edge.TOP, true);
                set_anchor(this, Sit.LayerShell.Edge.BOTTOM, true);
                dock_box.orientation = Orientation.VERTICAL;
                start_area.orientation = Orientation.VERTICAL;
                start_viewport.halign = Align.CENTER;
                start_viewport.valign = Align.START;
                center_wrapper.orientation = Orientation.VERTICAL;
                center_viewport.halign = Align.CENTER;
                center_viewport.valign = Align.CENTER;
                end_area.orientation = Orientation.VERTICAL;
                end_viewport.halign = Align.CENTER;
                end_viewport.valign = Align.END;
            } else {
                set_anchor(this, Sit.LayerShell.Edge.BOTTOM, true);
                set_anchor(this, Sit.LayerShell.Edge.LEFT, true);
                set_anchor(this, Sit.LayerShell.Edge.RIGHT, true);
            }
            update_layout_surface_size();
            update_layout_viewports();
        }

        private void update_layout_surface_size() {
            int body_extent = Singularity.FormShell.dock_icon_size(_settings, get_target_monitor()) + 20;
            if (is_dock_vertical()) {
                layout_surface.set_size_request(body_extent, -1);
            } else {
                layout_surface.set_size_request(-1, body_extent);
            }
        }

        private ScrolledWindow create_layout_viewport(Box section, string css_class) {
            var viewport = new ScrolledWindow();
            viewport.add_css_class("dock-layout-viewport");
            viewport.add_css_class("dock-box");
            viewport.add_css_class(css_class);
            viewport.focusable = false;
            viewport.has_frame = false;
            viewport.set_policy(PolicyType.NEVER, PolicyType.NEVER);
            viewport.kinetic_scrolling = false;
            viewport.overlay_scrolling = false;
            viewport.propagate_natural_width = true;
            viewport.propagate_natural_height = true;
            viewport.set_child(section);
            return viewport;
        }

        private void update_layout_viewports() {
            if (_disposed) return;
            bool editing = _settings.get_boolean("bar-layout-edit-mode");
            bool vertical = is_dock_vertical();
            int span = 0;
            var monitor = get_target_monitor() ?? find_shell_monitor();
            if (monitor != null) {
                var geometry = monitor.get_geometry();
                span = vertical ? geometry.height : geometry.width;
            }
            if (span < 1) span = vertical ? get_height() : get_width();

            int limit = editing && span > 0 ? int.max(48, span / 3 - 24) : -1;
            ScrolledWindow[] viewports = { start_viewport, center_viewport, end_viewport };
            foreach (ScrolledWindow viewport in viewports) {
                viewport.max_content_width = vertical ? -1 : limit;
                viewport.max_content_height = vertical ? limit : -1;
                viewport.overflow = magnifier.enabled && !editing ? Overflow.VISIBLE : Overflow.HIDDEN;
                var inner = viewport.get_child();
                if (inner != null) inner.overflow = viewport.overflow;
                if (editing) viewport.add_css_class("editing");
                else viewport.remove_css_class("editing");
            }

            start_viewport.visible = start_area.visible;
            center_viewport.visible = center_wrapper.visible;
            end_viewport.visible = end_area.visible;
            align_layout_viewports();
        }

        private void align_layout_viewports() {
            if (_disposed) return;
            bool editing = _settings.get_boolean("bar-layout-edit-mode");
            bool vertical = is_dock_vertical();
            Sit.Adjustment start_adjustment = vertical
                ? start_viewport.vadjustment : start_viewport.hadjustment;
            Sit.Adjustment center_adjustment = vertical
                ? center_viewport.vadjustment : center_viewport.hadjustment;
            Sit.Adjustment end_adjustment = vertical
                ? end_viewport.vadjustment : end_viewport.hadjustment;

            start_adjustment.value = start_adjustment.lower;
            if (editing) {
                center_adjustment.value = double.max(
                    center_adjustment.lower,
                    center_adjustment.upper - center_adjustment.page_size
                );
                end_adjustment.value = double.max(
                    end_adjustment.lower,
                    end_adjustment.upper - end_adjustment.page_size
                );
            } else {
                center_adjustment.value = center_adjustment.lower;
                end_adjustment.value = end_adjustment.lower;
            }
        }

        private void update_style() {
            dock_style = _settings.get_string("dock-style");

            if (dock_style == "panel") {
                add_css_class("dock-panel-mode");
                remove_css_class("dock-floating-mode");
                set_margin(this, Sit.LayerShell.Edge.BOTTOM, 0);
                set_margin(this, Sit.LayerShell.Edge.LEFT, 0);
                set_margin(this, Sit.LayerShell.Edge.RIGHT, 0);
            } else {
                add_css_class("dock-floating-mode");
                remove_css_class("dock-panel-mode");
            }
            center_viewport.halign = Align.CENTER;
            center_viewport.valign = Align.CENTER;
            update_position();
            update_gap();
            this.set_size_request(-1, -1);
            this.queue_resize();
        }

        private void update_alignment() {
            dock_alignment = _settings.get_string("dock-alignment");
            reload_bar_layout();
        }

        private bool has_custom_bar_layout() {
            return _settings.get_user_value("dock-layout-left") != null
                || _settings.get_user_value("dock-layout-center") != null
                || _settings.get_user_value("dock-layout-right") != null;
        }

        private void reload_bar_layout() {
            string[] left = _settings.get_strv("dock-layout-left");
            string[] center = _settings.get_strv("dock-layout-center");
            string[] right = _settings.get_strv("dock-layout-right");

            if (!has_custom_bar_layout()) {
                if (dock_alignment == "start") {
                    left = { "overview", "applications" };
                    center = {};
                    right = { "system", "clock" };
                } else if (dock_alignment == "end") {
                    left = { "overview" };
                    center = {};
                    right = { "applications", "system", "clock" };
                }
            }

            bar_layout = new BarLayout(
                { "overview", "applications", "system", "clock" },
                { "overview" },
                { "applications" },
                { "system", "clock" },
                left,
                center,
                right
            );
            apply_bar_layout();
        }

        private void apply_bar_layout() {
            if (bar_layout == null) return;
            layout_editor?.detach_controls();
            foreach (Sit.Widget widget in layout_items.values) detach_layout_item(widget);
            append_layout_section(start_area, bar_layout.get_items(BarSection.LEFT));
            append_layout_section(center_wrapper, bar_layout.get_items(BarSection.CENTER));
            append_layout_section(end_area, bar_layout.get_items(BarSection.RIGHT));
            layout_editor?.sync();
            update_layout_viewports();
            queue_resize();
        }

        private void save_bar_layout() {
            if (bar_layout == null) return;
            saving_bar_layout = true;
            _settings.delay();
            _settings.set_value(
                "dock-layout-left",
                new GLib.Variant.strv(bar_layout.get_items(BarSection.LEFT))
            );
            _settings.set_value(
                "dock-layout-center",
                new GLib.Variant.strv(bar_layout.get_items(BarSection.CENTER))
            );
            _settings.set_value(
                "dock-layout-right",
                new GLib.Variant.strv(bar_layout.get_items(BarSection.RIGHT))
            );
            _settings.apply();
            saving_bar_layout = false;
            apply_bar_layout();
        }

        private void append_layout_section(Box section, string[] item_ids) {
            foreach (string item_id in item_ids) {
                Sit.Widget? widget = layout_items[item_id];
                if (widget != null) section.append(widget);
            }
        }

        private void detach_layout_item(Sit.Widget widget) {
            if (widget.parent is Box) ((Box) widget.parent).remove(widget);
        }

        private void set_body_class(string css_class, bool enabled) {
            Sit.Widget[] bodies = { start_viewport, center_viewport, end_viewport };
            foreach (Sit.Widget body in bodies) {
                if (enabled) body.add_css_class(css_class);
                else body.remove_css_class(css_class);
            }
        }

        private void remove_dynamic_layout_item(string item_id) {
            Sit.Widget? widget = layout_items[item_id];
            if (widget == null) return;
            detach_layout_item(widget);
            layout_items.unset(item_id);
        }

        private bool applications_centered() {
            return bar_layout != null
                && bar_layout.get_section("applications") == BarSection.CENTER;
        }

        // When a media/suffix widget expands, freeze the center body leading edge
        // so the hovered icon stays put instead of the whole centered dock
        // sliding sideways (issue #113). Only the bottom dock recenters along
        // the horizontal axis via halign; side docks are left untouched.
        private void pin_expansion() {
            _expanded_count++;
            if (_dock_pinned || is_dock_vertical() || !applications_centered()) return;
            Sit.Allocation alloc;
            center_viewport.get_allocation(out alloc);
            if (alloc.x <= 0) return;
            center_viewport.margin_start = alloc.x;
            center_viewport.halign = Align.START;
            _dock_pinned = true;
        }

        private void unpin_expansion() {
            if (_expanded_count > 0) _expanded_count--;
            if (_expanded_count > 0 || !_dock_pinned) return;
            center_viewport.margin_start = 0;
            center_viewport.halign = Align.CENTER;
            _dock_pinned = false;
        }

        private void update_fusion() {
            panel_fusion = _settings.get_boolean("panel-fusion");
            remove_dynamic_layout_item("overview");
            remove_dynamic_layout_item("system");
            remove_dynamic_layout_item("clock");

            if (panel_fusion) {
                var start_btn = new Button();
                start_btn.add_css_class("dock-item");
                start_btn.add_css_class("start-button");

                var logo = new Image.from_icon_name("view-app-grid-symbolic");
                var icon_theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
                if (icon_theme.has_icon("emblem-singularity")) {
                    logo.icon_name = "emblem-singularity";
                }

                int icon_size = Singularity.FormShell.dock_icon_size(_settings, get_target_monitor());
                logo.pixel_size = icon_size;
                start_btn.set_child(logo);

                start_btn.clicked.connect(() => {
                    activities_clicked();
                });
                layout_items["overview"] = start_btn;

                int sys_icon_size = icon_size > 22 ? 22 : icon_size;

                var sys_box = new Box(Orientation.HORIZONTAL, 4);
                sys_box.add_css_class("dock-system-box");

                var network = SystemMonitor.get_default().network;
                var net_icon = new Image.from_icon_name(network.wifi_icon);
                net_icon.pixel_size = sys_icon_size;
                sys_box.append(net_icon);

                var audio = SystemMonitor.get_default().audio;
                var audio_icon = new Image.from_icon_name(audio.icon_name);
                audio_icon.pixel_size = sys_icon_size;
                sys_box.append(audio_icon);

                var power = SystemMonitor.get_default().power;
                var bat_icon = new Image.from_icon_name(power.icon_name);
                bat_icon.pixel_size = sys_icon_size;
                sys_box.append(bat_icon);

                _signals.add(network, network.state_changed.connect(() => { net_icon.icon_name = network.wifi_icon; }));
                _signals.add(audio, audio.state_changed.connect(() => { audio_icon.icon_name = audio.icon_name; }));
                _signals.add(power, power.state_changed.connect(() => { bat_icon.icon_name = power.icon_name; }));

                layout_items["system"] = sys_box;

                var clock_box = new Box(Orientation.HORIZONTAL, 4);
                clock_box.add_css_class("dock-clock-box");
                clock_label = new Label("00:00");
                clock_label.add_css_class("dock-clock");
                clock_box.append(clock_label);
                layout_items["clock"] = clock_box;

                var gesture = new GestureClick();
                gesture.released.connect(() => {
                    system_clicked();
                });
                sys_box.add_controller(gesture);
            }
            reload_bar_layout();
        }

        public signal void activities_clicked();
        public signal void workspace_clicked();
        public signal void system_clicked();
        public signal void dock_visibility_changed(bool hidden);

        private bool scrolling_tiling_active() {
            return SafeMode.get_default().allows(SafeFeature.TILING)
                && _settings.get_boolean("tiling-enabled")
                && _settings.get_string("tiling-layout") == "scrolling";
        }

        private bool hidden_by_scrolling_tiling() {
            return !is_primary && scrolling_tiling_active();
        }

        private void update_dock_reservation() {
            if (hidden_by_scrolling_tiling()) {
                set_exclusive_zone(this, 0);
                return;
            }
            bool scrolling_tiling = scrolling_tiling_active();
            bool reserve = _enabled
                && !_hidden
                && !_hidden_for_fullscreen
                && (scrolling_tiling || (visibility_mode == "always"
                    && !autohide && !intellihide));
            int headroom = dock_style == "panel" ? 0 : magnifier.headroom(true);
            int zone = reserve ? int.max(0, _last_dimension - SHADOW_BOTTOM_PX - headroom) : 0;
            bool changed = app_system.shell_dock_height != zone;
            set_exclusive_zone(this, zone);
            app_system.shell_dock_height = zone;
            if (changed) app_system.config_changed("dock-reservation");
        }

        public int shown_extent() {
            if (!_enabled || hidden_by_scrolling_tiling()) return 0;
            int headroom = dock_style == "panel" ? 0 : magnifier.headroom(true);
            int body = _last_dimension > 10
                ? _last_dimension - SHADOW_BOTTOM_PX - headroom
                : _settings.get_int("dock-icon-size") + 20 + _settings.get_int("dock-gap");
            return int.max(0, body) + _rest_margin;
        }

        // Every present() in this class goes through here, so a late signal or
        // timer cannot bring a destroyed dock back on screen.
        public new void present() {
            if (_disposed) return;
            base.present();
        }

        // Whoever asks (present(), set_visible(), a property binding), a
        // destroyed dock never maps again.
        public override void show() {
            if (_disposed || window_was_destroyed(this)) return;
            base.show();
        }

        private void update_autohide_state() {
            if (_disposed) return;
            if (hidden_by_scrolling_tiling()) {
                _set_reveal_barrier_active(false);
                return;
            }
            if (_settings.get_boolean("bar-layout-edit-mode")) {
                if (_hidden) {
                    _hidden = false;
                    animate_dock(false);
                }
                present();
                _set_reveal_barrier_active(false);
                return;
            }
            if (!_enabled) return;
            if (visibility_mode == "overview-only" && !_overview_active) return;
            if (_last_dimension <= 10) return;

            bool should_hide = false;
            if (autohide) {
                should_hide = true;
            } else if (intellihide) {
                should_hide = is_any_window_maximized_on_my_monitor();
            }

            if (_hovered || _overview_active || _menu_open || _preview_open) {
                should_hide = false;
            }

            if (should_hide != _hidden) {
                _hidden = should_hide;
                animate_dock(_hidden);
                dock_visibility_changed(_hidden);
                update_input_region();
            } else if (!_hidden) {
                update_dock_reservation();
            }

            _set_reveal_barrier_active(_hidden);
        }

        public string[] debug_list_vars() {
            var edge = _dock_edge();
            int gls_margin = Sit.LayerShell.get_margin(this, edge);
            int excl = Sit.LayerShell.get_exclusive_zone(this);
            string layer = Sit.LayerShell.get_layer(this).to_string();
            string box_size = (dock_box != null)
                ? "%dx%d".printf(dock_box.get_width(), dock_box.get_height()) : "null";
            string box_mapped = (dock_box != null) ? dock_box.get_mapped().to_string() : "null";
            double fps = 0;
            var clock = get_frame_clock();
            if (clock != null) fps = clock.get_fps();
            return {
                "bool:hidden=%s".printf(_hidden.to_string()),
                "bool:hovered=%s".printf(_hovered.to_string()),
                "bool:overview_active=%s".printf(_overview_active.to_string()),
                "bool:menu_open=%s".printf(_menu_open.to_string()),
                "bool:hidden_for_fullscreen=%s".printf(_hidden_for_fullscreen.to_string()),
                "bool:autohide=%s".printf(autohide.to_string()),
                "bool:intellihide=%s".printf(intellihide.to_string()),
                "int:current_margin=%d".printf(_current_margin),
                "int:last_dimension=%d".printf(_last_dimension),
                "str:visibility_mode=%s".printf(visibility_mode),
                "str:win_mapped=%s".printf(get_mapped().to_string()),
                "str:win_visible=%s".printf(get_visible().to_string()),
                "str:win_size=%dx%d".printf(get_width(), get_height()),
                "str:gls_margin=%d".printf(gls_margin),
                "str:excl_zone=%d".printf(excl),
                "str:layer=%s".printf(layer),
                "str:box_mapped=%s".printf(box_mapped),
                "str:box_size=%s".printf(box_size),
                "str:fps=%.1f".printf(fps)
            };
        }

        public void debug_set_var(string name, string value) {
            bool b = (value == "true" || value == "1");
            int iv = int.parse(value);
            switch (name) {
                case "hidden":                _hidden = b; update_autohide_state(); break;
                case "hovered":               _hovered = b; update_autohide_state(); break;
                case "overview_active":       _overview_active = b; update_autohide_state(); break;
                case "menu_open":             _menu_open = b; update_autohide_state(); break;
                case "hidden_for_fullscreen": _hidden_for_fullscreen = b; break;
                case "autohide":              autohide = b; update_autohide_state(); break;
                case "intellihide":           intellihide = b; update_autohide_state(); break;
                case "current_margin":
                    _current_margin = iv;
                    set_margin(this, _dock_edge(), iv);
                    queue_draw();
                    break;
                case "visibility_mode":       visibility_mode = value; update_visibility_mode(); break;
            }
        }

        public string[] debug_actions() {
            return { "force_show", "update_autohide_state", "present_redraw", "remap", "queue_resize" };
        }

        public void debug_run_action(string name) {
            switch (name) {
                case "force_show":
                    _hidden = false;
                    _hovered = false;
                    int gap = _settings.get_int("dock-gap");
                    _current_margin = gap;
                    present();
                    set_margin(this, _dock_edge(), gap);
                    set_exclusive_zone(this, int.max(0, _last_dimension - SHADOW_BOTTOM_PX));
                    queue_resize();
                    queue_draw();
                    break;
                case "update_autohide_state":
                    update_autohide_state();
                    break;
                case "present_redraw":
                    present();
                    queue_draw();
                    break;
                case "remap":
                    close_layer_window (this);
                    present();
                    queue_draw();
                    break;
                case "queue_resize":
                    queue_resize();
                    queue_draw();
                    break;
            }
        }

        private Sit.LayerShell.Edge _dock_edge() {
            string pos = _settings.get_string("dock-position");
            if (pos == "left") return Sit.LayerShell.Edge.LEFT;
            if (pos == "right") return Sit.LayerShell.Edge.RIGHT;
            return Sit.LayerShell.Edge.BOTTOM;
        }

        private bool is_any_window_maximized_on_my_monitor() {
            var display = Gdk.Display.get_default();
            var monitor = this.get_target_monitor() ?? find_shell_monitor();
            if (monitor == null && display != null && display.get_monitors().get_n_items() > 0)
                monitor = display.get_monitors().get_item(0) as Gdk.Monitor;
            bool single = (display == null) || (display.get_monitors().get_n_items() <= 1);
            string? target_conn = (monitor != null) ? monitor.get_connector() : null;
            Gdk.Monitor? primary = (display != null)
                ? display.get_monitors().get_item(0) as Gdk.Monitor : null;
            bool target_is_primary = (primary != null && monitor != null)
                && (primary == monitor || (target_conn != null && primary.get_connector() == target_conn));

            // Only windows on the active workspace AND on this dock's monitor
            // count: a maximized window on another workspace or another monitor
            // must not hide this dock.
            foreach (var win in app_system.get_active_workspace_windows()) {
                if (!win.is_maximized || win.is_minimized) continue;
                if (single || monitor == null) return true;
                var wmon = Singularity.wayland_get_window_monitor(win.handle);
                if (wmon == null) { if (target_is_primary) return true; continue; }
                if (wmon == monitor) return true;
                if (target_conn != null && wmon.get_connector() == target_conn) return true;
            }
            return false;
        }

        private void pulse_frame_clock() {
            var fc = get_frame_clock();
            if (fc == null) return;
            fc.begin_updating();
            // End the clock we began, not whatever get_frame_clock() returns
            // 350ms later: closing a layer window now drops the GdkSurface, so
            // the next present allocates a NEW frame clock. Re-fetching here
            // would leave the original permanently updating and double-end the
            // new one on a quick pointer leave/re-enter.
            GLib.Timeout.add(350, () => {
                fc.end_updating();
                return GLib.Source.REMOVE;
            });
        }

        private void animate_dock(bool hide) {
            if (_slide_timer_id != 0) {
                GLib.Source.remove(_slide_timer_id);
                _slide_timer_id = 0;
            }
            if (_fade_timer_id != 0) {
                GLib.Source.remove(_fade_timer_id);
                _fade_timer_id = 0;
            }
            if (!_hidden_for_fullscreen) {
                set_layer(this, Sit.LayerShell.Layer.OVERLAY);
            }
            update_dock_reservation();
            if (!hide && !get_mapped()) present();
            slide_content(hide, _dock_edge());
            pulse_frame_clock();
        }

        private void slide_content(bool hide, Sit.LayerShell.Edge edge) {
            bool vertical = edge != Sit.LayerShell.Edge.BOTTOM;
            string property = vertical ? "translate-x" : "translate-y";
            string other = vertical ? "translate-y" : "translate-x";
            Singularity.Motion.cancel(hide_motion, other);
            if (vertical) hide_motion.translate_y = 0.0;
            else hide_motion.translate_x = 0.0;
            double distance = double.max(_last_dimension, vertical ? get_width() : get_height()) + 8.0;
            double target = 0.0;
            if (hide) target = edge == Sit.LayerShell.Edge.LEFT ? -distance : distance;
            if (Singularity.Motion.reduced()) {
                Singularity.Motion.cancel(hide_motion, property);
                if (vertical) hide_motion.translate_x = 0.0;
                else hide_motion.translate_y = 0.0;
                Singularity.Motion.tween(hide_motion, "opacity", hide ? 0.0 : 1.0,
                    Singularity.Motion.Duration.SMALL, Singularity.Motion.Curve.LINEAR)
                    .done.connect(settle_input_region);
                return;
            }
            Singularity.Motion.cancel(hide_motion, "opacity");
            hide_motion.opacity = 1.0;
            Singularity.Motion.tween(hide_motion, property, target,
                Singularity.Motion.Duration.LARGE, Singularity.Motion.Curve.STANDARD)
                .done.connect(settle_input_region);
        }

        private void settle_input_region() {
            update_input_region();
            queue_draw();
        }

        public override void snapshot(Sit.Snapshot snapshot) {
            Gdk.RGBA clear = { 0.0f, 0.0f, 0.0f, 0.0f };
            snapshot.append_color(clear, Graphene.Rect() { origin = { 0.0f, 0.0f }, size = { 1.0f, 1.0f } });
            update_background_effect();
            base.snapshot(snapshot);
        }

        // A dedicated thin layer-shell surface pinned to the dock's edge. A
        // slid-off dock receives no pointer events on this compositor, so this
        // always-on-screen strip is what catches the cursor to reveal the dock.
        private void _set_reveal_barrier_active(bool active) {
            if (_disposed) return;
            if (!active) {
                if (_reveal_barrier != null) _reveal_barrier.set_visible(false);
                return;
            }
            var edge = _dock_edge();
            if (_reveal_barrier != null && _reveal_barrier_edge != edge) {
                _reveal_barrier.destroy();
                _reveal_barrier = null;
            }
            if (_reveal_barrier == null) {
                _reveal_barrier_edge = edge;
                var bar = new Sit.Window();
                bar.application = this.application;
                bar.add_css_class("dock-reveal-barrier");
                Sit.LayerShell.init_for_window(bar);
                var mon = get_target_monitor() ?? find_shell_monitor();
                if (mon != null) Sit.LayerShell.set_monitor(bar, mon);
                Sit.LayerShell.set_layer(bar, Sit.LayerShell.Layer.TOP);
                Sit.LayerShell.set_namespace(bar, "singularity-dock-reveal");
                Sit.LayerShell.set_exclusive_zone(bar, 0);
                var content = new Box(Orientation.HORIZONTAL, 0);
                if (edge == Sit.LayerShell.Edge.BOTTOM) {
                    Sit.LayerShell.set_anchor(bar, Sit.LayerShell.Edge.BOTTOM, true);
                    Sit.LayerShell.set_anchor(bar, Sit.LayerShell.Edge.LEFT, true);
                    Sit.LayerShell.set_anchor(bar, Sit.LayerShell.Edge.RIGHT, true);
                    content.set_size_request(-1, 2);
                } else {
                    Sit.LayerShell.set_anchor(bar, edge, true);
                    Sit.LayerShell.set_anchor(bar, Sit.LayerShell.Edge.TOP, true);
                    Sit.LayerShell.set_anchor(bar, Sit.LayerShell.Edge.BOTTOM, true);
                    content.set_size_request(2, -1);
                }
                bar.set_child(content);
                var motion = new Sit.EventControllerMotion();
                motion.enter.connect(() => {
                    if (_leave_timeout_id != 0) {
                        GLib.Source.remove(_leave_timeout_id);
                        _leave_timeout_id = 0;
                    }
                    _hovered = true;
                    _hover_start_us = GLib.get_monotonic_time();
                    update_autohide_state();
                });
                ((Sit.Widget) bar).add_controller(motion);
                _reveal_barrier = bar;
            }
            _reveal_barrier.present();
        }

        private void update_visibility_mode() {
            if (_disposed) return;
            if (hidden_by_scrolling_tiling()) {
                close_layer_window(this);
                set_exclusive_zone(this, 0);
                _set_reveal_barrier_active(false);
                return;
            }
            if (_settings.get_boolean("bar-layout-edit-mode")) {
                set_layer(this, Sit.LayerShell.Layer.OVERLAY);
                present();
                queue_resize();
                return;
            }
            if (!_enabled) {
                close_layer_window (this);
                set_exclusive_zone(this, 0);
                app_system.shell_dock_height = 0;
                _set_reveal_barrier_active(false);
                return;
            }
            visibility_mode = _settings.get_string("dock-visibility-mode");

            if (panel_fusion) {
                visibility_mode = "always";
            }

            if (visibility_mode == "always") {
                present();
                // Re-trigger size_allocate to restore the correct exclusive zone
                queue_resize();
            } else if (visibility_mode == "overview-only") {
                close_layer_window (this);
                set_exclusive_zone(this, 0);
            }
            update_autohide_state();
        }

        // A window is fullscreen on THIS dock's monitor. Using the global
        // focused-fullscreen check made every monitor's dock hide when a video
        // went fullscreen on one monitor (#99/#100).
        private bool is_any_window_fullscreen_on_my_monitor() {
            void* focused = app_system.get_focused_window_handle();
            if (focused == null) return false;
            var display = Gdk.Display.get_default();
            var monitor = this.get_target_monitor() ?? find_shell_monitor();
            if (monitor == null && display != null && display.get_monitors().get_n_items() > 0)
                monitor = display.get_monitors().get_item(0) as Gdk.Monitor;
            bool single = (display == null) || (display.get_monitors().get_n_items() <= 1);
            string? target_conn = (monitor != null) ? monitor.get_connector() : null;
            Gdk.Monitor? primary = (display != null)
                ? display.get_monitors().get_item(0) as Gdk.Monitor : null;
            bool target_is_primary = (primary != null && monitor != null)
                && (primary == monitor || (target_conn != null && primary.get_connector() == target_conn));
            foreach (var win in app_system.get_windows()) {
                if (win.handle != focused) continue;
                if (!win.is_fullscreen || win.is_minimized) continue;
                if (single || monitor == null) return true;
                var wmon = Singularity.wayland_get_window_monitor(win.handle);
                if (wmon == null) { if (target_is_primary) return true; continue; }
                if (wmon == monitor) return true;
                if (target_conn != null && wmon.get_connector() == target_conn) return true;
            }
            return false;
        }

        private void update_fullscreen_mode() {
            if (_disposed || hidden_by_scrolling_tiling()) return;
            bool fs = is_any_window_fullscreen_on_my_monitor();
            if (_settings.get_boolean("bar-layout-edit-mode")) {
                _hidden_for_fullscreen = fs;
                set_layer(this, Sit.LayerShell.Layer.OVERLAY);
                present();
                return;
            }
            if (fs == _hidden_for_fullscreen) return;
            _hidden_for_fullscreen = fs;
            if (fs) {
                set_exclusive_zone(this, 0);
                set_layer(this, Sit.LayerShell.Layer.BACKGROUND);
            } else {
                set_layer(this, Sit.LayerShell.Layer.OVERLAY);
                // A layer change on an idle, occluded surface (e.g. a maximized
                // window covering it) is not composited until a frame is
                // committed, so closing a focused fullscreen window left the
                // dock buried. Remap to force a fresh buffer and present.
                close_layer_window (this);
                present();
                update_visibility_mode();
                pulse_frame_clock();
            }
        }

        public void set_overview_mode(bool visible) {
            _overview_active = visible;
            set_body_class("transparent", visible);

            if (hidden_by_scrolling_tiling()) return;

            if (visibility_mode == "overview-only") {
                if (visible) present();
                else hide();
            }
            update_autohide_state();
        }

        private bool update_clock() {
            if (clock_label != null) {
                var now = new DateTime.now_local();
                clock_label.label = now.format(_("%H:%M"));
            }
            return true;
        }

        private void update_active_app(string? app_id) {
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                // Dock items are wrapper Boxes that stash dock_button in data;
                // workspace/window buttons are direct Buttons.
                Sit.Button? btn = child as Sit.Button;
                string? btn_id = null;
                if (btn != null) {
                    btn_id = btn.get_data<string>("app_id");
                } else if (child is Sit.Box) {
                    btn = (child as Sit.Box).get_data<Sit.Button>("dock_button");
                    btn_id = child.get_data<string>("app_id");
                }
                if (btn != null && btn_id != null) {
                    bool match = app_id != null && app_system.app_ids_match(btn_id, app_id);
                    if (match) {
                        btn.add_css_class("active");
                        (child as Sit.Box)?.add_css_class("active-wrapper");
                    } else {
                        btn.remove_css_class("active");
                        (child as Sit.Box)?.remove_css_class("active-wrapper");
                    }
                }
                child = child.get_next_sibling();
            }
        }

        // Trigger the dock-pulse animation on the icon matching app_id.

        public void pulse_app_icon(string app_id) {
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                string? wrapper_id = child.get_data<string>("app_id");
                if (wrapper_id != null && app_system.app_ids_match(wrapper_id, app_id)) {
                    var wrapper = child as Sit.Box;
                    if (wrapper != null) {
                        DockLaunchFeedback.play(wrapper, _settings.get_string("dock-position"));
                    }
                    break;
                }
                child = child.get_next_sibling();
            }
        }

        private void update_active_window(void* handle) {
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                void* btn_win_handle = child.get_data<void*>("win_handle");
                if (btn_win_handle != null) {
                    if (btn_win_handle == handle) child.add_css_class("active");
                    else child.remove_css_class("active");
                }
                child = child.get_next_sibling();
            }
        }

        private void invalidate_app_items() {
            var drop = new ArrayList<string>();
            foreach (var k in _item_cache.keys)
                if (k.has_prefix("pin:") || k.has_prefix("run:")) drop.add(k);
            foreach (var k in drop) {
                var w = _item_cache[k];
                if (w != null) dock_box.remove(w);
                _item_cache.unset(k);
            }
        }

        private bool _badges_shown = true;

        private void schedule_refresh() {
            if (_disposed) return;
            if (_refresh_timeout_id != 0) GLib.Source.remove(_refresh_timeout_id);
            _refresh_timeout_id = GLib.Timeout.add(150, () => {
                _refresh_timeout_id = 0;
                refresh();
                return GLib.Source.REMOVE;
            }, GLib.Priority.DEFAULT_IDLE);
        }

        private void force_rebuild() {
            if (_disposed) return;
            _item_cache.clear();
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                Widget next = child.get_next_sibling();
                dock_box.remove(child);
                child = next;
            }
            schedule_refresh();
        }

        private void register_item_extension(Singularity.DockItemExtension ext) {
            if (_item_extensions.contains(ext)) return;
            _item_extensions.add(ext);
            ulong h = ext.changed.connect((app_id) => {
                Widget? child = dock_box.get_first_child();
                while (child != null) {
                    string? wid = child.get_data<string>("app_id");
                    if (wid != null && (app_id == "" || app_system.app_ids_match(wid, app_id))) {
                        var info = child.get_data<GLib.AppInfo?>("app_info_ref");
                        int sz = child.get_data<int>("icon_size");
                        apply_extensions_to_item(child, wid, info, sz > 0 ? sz : Singularity.FormShell.dock_icon_size(_settings, get_target_monitor()));
                    }
                    child = child.get_next_sibling();
                }
            });
            _item_extension_handlers[ext] = h;
            // Apply on existing items immediately.
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                string? wid = child.get_data<string>("app_id");
                if (wid != null) {
                    var info = child.get_data<GLib.AppInfo?>("app_info_ref");
                    int sz = child.get_data<int>("icon_size");
                    apply_extensions_to_item(child, wid, info, sz > 0 ? sz : Singularity.FormShell.dock_icon_size(_settings, get_target_monitor()));
                }
                child = child.get_next_sibling();
            }
        }

        private void unregister_item_extension(Singularity.DockItemExtension ext) {
            if (!_item_extensions.contains(ext)) return;
            if (_item_extension_handlers.has_key(ext)) {
                GLib.SignalHandler.disconnect(ext, _item_extension_handlers[ext]);
                _item_extension_handlers.unset(ext);
            }
            _item_extensions.remove(ext);
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                string? wid = child.get_data<string>("app_id");
                if (wid != null) {
                    var info = child.get_data<GLib.AppInfo?>("app_info_ref");
                    int sz = child.get_data<int>("icon_size");
                    apply_extensions_to_item(child, wid, info, sz > 0 ? sz : Singularity.FormShell.dock_icon_size(_settings, get_target_monitor()));
                }
                child = child.get_next_sibling();
            }
        }

        /**
         * (Re)build the icon and suffix-area of a dock item based on currently
         * registered DockItemExtensions and any DBus-pushed widgets. Idempotent.
         */
        private void apply_extensions_to_item(Sit.Widget wrapper, string app_id, GLib.AppInfo? app_info, int icon_size) {
            var btn = wrapper.get_data<Button>("dock_button");
            var item_overlay = wrapper.get_data<Overlay>("item_overlay");
            var suffix_box = wrapper.get_data<Sit.Box>("suffix_box");
            var suffix_revealer = wrapper.get_data<Sit.Revealer>("suffix_revealer");
            if (btn == null || item_overlay == null || suffix_box == null || suffix_revealer == null) return;

            var previous = wrapper.get_data<Gee.ArrayList<Sit.Widget>>("extension_overlays");
            if (previous != null) {
                foreach (var old in previous) {
                    if (old.get_parent() == item_overlay) item_overlay.remove_overlay(old);
                }
            }
            var added = new Gee.ArrayList<Sit.Widget>();
            wrapper.set_data("extension_overlays", added);
            // Clear suffix area
            Widget? sc = suffix_box.get_first_child();
            while (sc != null) {
                Widget snext = sc.get_next_sibling();
                suffix_box.remove(sc);
                sc = snext;
            }

            // Pick first matching extension for icon override and collect
            // all suffix widgets + icon overlays.
            Gdk.Paintable? icon_override = null;
            bool has_suffix = false;
            var icon_overlays = new Gee.ArrayList<Sit.Widget>();
            foreach (var ext in _item_extensions) {
                if (!ext.matches(app_id)) continue;
                if (icon_override == null) icon_override = ext.get_icon_override(app_id);
                var w = ext.create_suffix_widget(app_id);
                if (w != null) {
                    if (is_dock_vertical()) flip_suffix_to_vertical(w);
                    suffix_box.append(w);
                    has_suffix = true;
                }
                var ov = ext.create_icon_overlay(app_id);
                if (ov != null) icon_overlays.add(ov);
            }

            if (icon_override != null) {
                // Use Sit.Image (not Picture) so the paintable is rendered at
                // exactly icon_size - Picture's natural size = the texture's
                // natural size, which would blow up the dock.
                var artwork = new Singularity.Widgets.MediaArtwork(icon_size, 18);
                artwork.halign = Align.CENTER;
                artwork.valign = Align.CENTER;
                artwork.add_css_class("dock-mpris-artwork");
                artwork.cover = icon_override;
                artwork.app_icon = app_info != null && app_info.get_icon() != null
                    ? app_info.get_icon() : new ThemedIcon(strip_desktop(app_id));
                btn.set_child(magnifier.wrap(artwork));
            } else {
                var img = new Image();
                img.pixel_size = icon_size;
                img.halign = Align.CENTER;
                img.valign = Align.CENTER;
                load_app_icon(img, app_id, app_info);
                btn.set_child(magnifier.wrap(img));
            }

            // Icon overlays from plugins - small badges positioned at the
            // bottom-centre of the icon. Used by launcher-entry-dock for
            // unread counts so they don't take horizontal pill space.
            foreach (var ov in icon_overlays) {
                ov.visible = _badges_shown;
                ov.halign = Align.CENTER;
                ov.valign = Align.END;
                ov.can_target = false;
                ov.add_css_class("dock-icon-badge");
                item_overlay.add_overlay(ov);
                added.add(ov);
            }

            // Pill styling only when there's a suffix widget to show.
            var pill = wrapper.get_data<Sit.Box>("pill");
            if (pill != null) {
                if (has_suffix) pill.add_css_class("has-suffix");
                else pill.remove_css_class("has-suffix");
                if (!has_suffix) pill.remove_css_class("expanded");
            }

            if (has_suffix && _kept_expanded.contains(app_id)) {
                if (pill != null) pill.add_css_class("expanded");
                suffix_revealer.reveal_child = true;
            } else if (!has_suffix) {
                suffix_revealer.reveal_child = false;
            }
        }

        public bool has_extension_for_app(string app_id) {
            foreach (var ext in _item_extensions) {
                if (ext.matches(app_id)) return true;
            }
            return false;
        }

        public void toggle_keep_expanded(string app_id) {
            if (_kept_expanded.contains(app_id)) _kept_expanded.remove(app_id);
            else _kept_expanded.add(app_id);
            string[] arr = {};
            foreach (string s in _kept_expanded) arr += s;
            _settings.set_strv("dock-pinned-suffixes", arr);
            // Refresh affected items
            Widget? child = dock_box.get_first_child();
            while (child != null) {
                string? wid = child.get_data<string>("app_id");
                if (wid != null && app_system.app_ids_match(wid, app_id)) {
                    var info = child.get_data<GLib.AppInfo?>("app_info_ref");
                    int sz = child.get_data<int>("icon_size");
                    apply_extensions_to_item(child, wid, info, sz > 0 ? sz : Singularity.FormShell.dock_icon_size(_settings, get_target_monitor()));
                }
                child = child.get_next_sibling();
            }
        }

        private void refresh() {
            dismiss_window_previews();
            int icon_size = Singularity.FormShell.dock_icon_size(_settings, get_target_monitor());
            bool extended = _settings.get_boolean("dock-extended-mode") && (dock_style == "panel");

            if (_app_items_dirty) {
                _app_items_dirty = false;
                invalidate_app_items();
            }

            // Full cache reset when structure-affecting _settings change
            if (icon_size != _cached_icon_size || extended != _cached_extended) {
                _cached_icon_size = icon_size;
                _cached_extended = extended;
                _item_cache.clear();
                Widget? c = dock_box.get_first_child();
                while (c != null) {
                    Widget nc = c.get_next_sibling();
                    dock_box.remove(c);
                    c = nc;
                }
                _expanded_count = 0;
                if (_dock_pinned) {
                    center_viewport.margin_start = 0;
                    center_viewport.halign = Align.CENTER;
                    _dock_pinned = false;
                }
            }

            string[] pinned = app_system.pinned_apps;

            // Build desired ordered item keys
            var desired_keys = new ArrayList<string>();
            // In fusion mode the activities button is rendered in start_area
            // by update_fusion(), so do NOT also add it to dock_box (would
            // duplicate). In non-fusion modes the activities button isn't
            // shown in the dock at all - the overview is reachable via
            // keyboard shortcut.
            if (Singularity.FormFactor.at(get_target_monitor() ?? Singularity.FormFactor.main_monitor()) == Singularity.FormFactorKind.TABLET)
                desired_keys.add("__apps__");
            desired_keys.add("__ws__");

            if (extended) {
                if (is_primary) {
                    foreach (var desktop_id in pinned) {
                        if (!app_system.is_app_running(desktop_id) && app_system.get_app_info(desktop_id) != null)
                            desired_keys.add("ext:" + desktop_id);
                    }
                }
                var windows = app_system.get_active_workspace_windows();
                if (is_primary && windows.length() > 0 && pinned.length > 0)
                    desired_keys.add("sep");
                foreach (var win in windows) {
                    if (!is_primary && gdk_monitor != null) {
                        var wmon = Singularity.wayland_get_window_monitor(win.handle);
                        if (wmon != gdk_monitor) continue;
                    }
                    desired_keys.add("win:" + win_handle_key(win));
                }
            } else {
                if (is_primary) {
                    // Unified pinned + resource section, interleaved per
                    // dock-order so apps and dropped resources can be
                    // reordered relative to each other.
                    foreach (var k in unified_pinned_order(pinned))
                        desired_keys.add(k);
                }
                var running = app_system.get_running_apps();
                // Cache monitor-visibility per app (avoids repeated wayland_get_window_monitor calls)
                var monitor_cache = new HashMap<string, bool>();
                foreach (var _aid in running)
                    monitor_cache[_aid] = is_primary
                        ? app_visible_on_primary(_aid, secondary_monitors)
                        : app_has_window_on_monitor(_aid);
                bool has_running = false;
                foreach (var app_id in running) {
                    if (hidden_from_dock(app_id)) continue;
                    if (is_primary) {
                        if (!app_system.is_pinned(app_id) && !is_covered_by_pinned(app_id, pinned)
                            && monitor_cache[app_id])
                            has_running = true;
                    } else {
                        if (monitor_cache[app_id])
                            has_running = true;
                    }
                }
                if (is_primary && has_running)
                    desired_keys.add("sep");
                foreach (var app_id in running) {
                    if (hidden_from_dock(app_id)) continue;
                    if (is_primary) {
                        if (!app_system.is_pinned(app_id) && !is_covered_by_pinned(app_id, pinned)
                            && monitor_cache[app_id])
                            desired_keys.add("run:" + app_id);
                    } else {
                        if (monitor_cache[app_id])
                            desired_keys.add("run:" + app_id);
                    }
                }
            }

            if (is_primary && Singularity.Runtime.is_sinty_os())
                desired_keys.add("__update__");

            // Remove stale cached items
            var desired_set = new HashSet<string>();
            foreach (var k in desired_keys) desired_set.add(k);
            var stale = new ArrayList<string>();
            foreach (var k in _item_cache.keys)
                if (!desired_set.contains(k)) stale.add(k);
            foreach (var k in stale) {
                dock_box.remove(_item_cache[k]);
                _item_cache.unset(k);
            }

            // Create and append missing items
            foreach (var key in desired_keys) {
                if (!_item_cache.has_key(key)) {
                    var widget = create_item_for_key(key, pinned, icon_size);
                    if (widget != null) {
                        _item_cache[key] = widget;
                        dock_box.append(widget);
                    }
                }
            }

            // Reorder to match desired sequence
            Sit.Widget? prev = null;
            foreach (var key in desired_keys) {
                if (_item_cache.has_key(key)) {
                    dock_box.reorder_child_after(_item_cache[key], prev);
                    prev = _item_cache[key];
                }
            }

            // Update win_count indicator dots in-place for standard mode items
            if (!extended) {
                foreach (var key in desired_keys) {
                    if (key.has_prefix("pin:") || key.has_prefix("run:")) {
                        string app_id = key.substring(4);
                        int win_count = count_app_windows(app_id);
                        if (_item_cache.has_key(key))
                            update_dock_item_indicators(_item_cache[key], win_count);
                    }
                }
            }

            announce_opened_apps(desired_keys);
            update_active_app(app_system.get_focused_app_id());
            this.queue_resize();

            if (!_refreshed_once && is_primary) {
                _refreshed_once = true;
                if (_intro_pending) {
                    _intro_pending = false;
                    play_intro();
                }
            }
        }

        private void announce_opened_apps(Gee.Collection<string> keys) {
            var open = new Gee.HashSet<string>();
            foreach (var key in keys) {
                if (!key.has_prefix("pin:") && !key.has_prefix("run:")) continue;
                string app_id = key.substring(4);
                if (count_app_windows(app_id) == 0) continue;
                open.add(app_id);
                if (_open_apps != null && !_open_apps.contains(app_id) && _item_cache.has_key(key)) {
                    DockIconMotion.opened(_item_cache[key]);
                }
            }
            _open_apps = open;
        }

        public void play_intro() {
            if (!is_primary || _intro_played) return;
            if (!_refreshed_once) { _intro_pending = true; return; }
            _intro_played = true;
            GLib.Idle.add(() => {
                main_container.opacity = 1.0;
                intro_motion.opacity = 0.0;
                if (!Singularity.Motion.reduced()) intro_motion.translate_y = INTRO_DISTANCE;
                Singularity.Motion.tween(intro_motion, "opacity", 1.0,
                    Singularity.Motion.Duration.MEDIUM, Singularity.Motion.Curve.ENTER);
                Singularity.Motion.tween(intro_motion, "translate-y", 0.0,
                    Singularity.Motion.Duration.LARGE, Singularity.Motion.Curve.EMPHASIZED);
                return GLib.Source.REMOVE;
            });
        }

        private static string win_handle_key(Singularity.AppSystem.Window win) {
            return "%lu".printf((ulong) win.handle);
        }

        private void update_dock_item_indicators(Sit.Widget wrapper, int win_count) {
            var indicator_row = wrapper.get_data<Sit.Box>("indicator_row");
            if (indicator_row == null) return;
            Widget? kept = null;
            if (win_count > 0) kept = DockLaunchFeedback.take_dot(wrapper);
            else if (DockLaunchFeedback.launching(wrapper)) return;
            Widget? dot = indicator_row.get_first_child();
            while (dot != null) {
                Widget nd = dot.get_next_sibling();
                if (dot != kept) indicator_row.remove(dot);
                dot = nd;
            }
            int dot_count = win_count > 0 ? int.min(win_count, 3) : 0;
            for (int i = kept != null ? 1 : 0; i < dot_count; i++) {
                var d = new Box(Orientation.HORIZONTAL, 0);
                d.add_css_class("dock-indicator-dot");
                d.valign = Align.CENTER;
                indicator_row.append(d);
            }
        }

        private void cancel_preview_dismiss() {
            if (_preview_dismiss_id != 0) {
                GLib.Source.remove(_preview_dismiss_id);
                _preview_dismiss_id = 0;
            }
        }

        private void schedule_preview_dismiss() {
            cancel_preview_dismiss();
            _preview_dismiss_id = GLib.Timeout.add(120, () => {
                _preview_dismiss_id = 0;
                dismiss_window_previews();
                return GLib.Source.REMOVE;
            });
        }

        private void cancel_preview_show() {
            if (_preview_show_id != 0) {
                GLib.Source.remove(_preview_show_id);
                _preview_show_id = 0;
            }
        }

        private void arm_preview_show(Sit.Widget anchor, string app_id, void* handle = null) {
            if (!_settings.get_boolean("dock-window-previews")) return;
            string key = "%s:%lu".printf(app_id, (ulong) handle);
            if (_preview_open && _preview_app_id != key) {
                dismiss_window_previews();
            } else if (_preview_open || _preview_show_id != 0) {
                return;
            }
            _preview_show_id = GLib.Timeout.add(350, () => {
                _preview_show_id = 0;
                show_window_previews(anchor, app_id, handle);
                return GLib.Source.REMOVE;
            });
        }

        private void dismiss_window_previews() {
            cancel_preview_dismiss();
            cancel_preview_show();
            _preview_app_id = null;
            if (_preview_popover != null) {
                var pop = _preview_popover;
                _preview_popover = null;
                var rev = pop.get_child() as Sit.Revealer;
                if (rev != null && rev.reveal_child) {
                    rev.reveal_child = false;
                    GLib.Timeout.add(rev.transition_duration, () => {
                        pop.popdown();
                        pop.unparent();
                        return GLib.Source.REMOVE;
                    });
                } else {
                    pop.popdown();
                    pop.unparent();
                }
            }
            if (_preview_open) {
                _preview_open = false;
                update_autohide_state();
            }
        }

        private Sit.Widget build_preview_tile(AppSystem.Window win) {
            void* h = win.handle;
            var overlay = new Sit.Overlay();
            overlay.add_css_class("dock-window-preview");
            overlay.set_size_request(240, 150);

            var pic = new Sit.Picture();
            pic.content_fit = Sit.ContentFit.CONTAIN;
            overlay.set_child(pic);

            if (h != null) {
                int scale = get_scale_factor();
                PreviewCache.get_default().request(h, 240 * scale, 150 * scale, (tex) => {
                    if (tex == null) return;
                    var pb = Gdk.pixbuf_get_from_texture(tex);
                    if (pb == null) { pic.paintable = tex; return; }
                    double sc = double.min(240.0 * scale / pb.width, 150.0 * scale / pb.height);
                    if (sc > 1.0) sc = 1.0;
                    int nw = int.max(1, (int)(pb.width * sc));
                    int nh = int.max(1, (int)(pb.height * sc));
                    var sp = pb.scale_simple(nw, nh, Gdk.InterpType.BILINEAR);
                    pic.paintable = (sp != null) ? Gdk.Texture.for_pixbuf(sp) : tex;
                });
            }

            var title = new Sit.Label(win.title != null && win.title != "" ? win.title : win.app_id);
            title.add_css_class("dock-window-preview-title");
            title.ellipsize = Pango.EllipsizeMode.END;
            title.halign = Align.START;
            title.valign = Align.END;
            title.max_width_chars = 18;
            overlay.add_overlay(title);

            var close = new Singularity.Widgets.CircularButton("window-close-symbolic", _("Close"), 12);
            close.halign = Align.END;
            close.valign = Align.START;
            close.margin_top = 4;
            close.margin_end = 4;
            close.clicked.connect(() => {
                if (h != null) Singularity.close_window(h);
                GLib.Idle.add(() => {
                    dismiss_window_previews();
                    return GLib.Source.REMOVE;
                });
            });
            overlay.add_overlay(close);

            var click = new Sit.GestureClick();
            click.pressed.connect(() => {
                if (h != null) Singularity.wayland_activate_window(h);
                dismiss_window_previews();
            });
            pic.add_controller(click);

            return overlay;
        }

        private void show_window_previews(Sit.Widget anchor, string app_id, void* handle = null) {
            if (_menu_open) return;
            var wins = new Gee.ArrayList<AppSystem.Window>();
            foreach (var win in app_system.get_windows()) {
                if (win.app_id != null && app_system.app_ids_match(app_id, win.app_id)
                        && (handle == null || win.handle == handle)) wins.add(win);
            }
            if (wins.size == 0) return;

            Graphene.Rect anchor_bounds;
            if (!anchor.compute_bounds(main_container, out anchor_bounds)) return;
            var pointing_to = Gdk.Rectangle() {
                x = (int)Math.floor(anchor_bounds.origin.x),
                y = (int)Math.floor(anchor_bounds.origin.y),
                width = (int)Math.ceil(anchor_bounds.size.width),
                height = (int)Math.ceil(anchor_bounds.size.height)
            };

            dismiss_window_previews();

            var pop = new Sit.Popover();
            pop.autohide = false;
            pop.has_arrow = false;
            pop.add_css_class("dock-window-previews");
            var edge = _dock_edge();
            pop.position = (edge == Sit.LayerShell.Edge.LEFT) ? Sit.PositionType.RIGHT
                : (edge == Sit.LayerShell.Edge.RIGHT) ? Sit.PositionType.LEFT
                : Sit.PositionType.TOP;

            var row = new Sit.Box(Orientation.HORIZONTAL, 8);
            row.add_css_class("dock-window-previews-row");
            foreach (var win in wins) row.append(build_preview_tile(win));

            var revealer = new Sit.Revealer();
            revealer.transition_duration = 160;
            revealer.transition_type = (edge == Sit.LayerShell.Edge.LEFT) ? Sit.RevealerTransitionType.SLIDE_RIGHT
                : (edge == Sit.LayerShell.Edge.RIGHT) ? Sit.RevealerTransitionType.SLIDE_LEFT
                : (edge == Sit.LayerShell.Edge.TOP) ? Sit.RevealerTransitionType.SLIDE_DOWN
                : Sit.RevealerTransitionType.SLIDE_UP;
            revealer.reveal_child = false;
            revealer.set_child(row);
            pop.set_child(revealer);

            var pm = new Sit.EventControllerMotion();
            pm.enter.connect((x, y) => cancel_preview_dismiss());
            pm.leave.connect(() => schedule_preview_dismiss());
            ((Sit.Widget) pop).add_controller(pm);

            pop.set_parent(main_container);
            pop.set_pointing_to(pointing_to);
            _preview_popover = pop;
            _preview_open = true;
            _preview_app_id = "%s:%lu".printf(app_id, (ulong) handle);
            update_autohide_state();
            revealer.reveal_child = true;
            pop.popup();
        }

        /** True when the dock is on the left or right edge (vertical layout). */
        private bool is_dock_vertical() {
            return dock_box.orientation == Orientation.VERTICAL;
        }

        // Plugin suffix widgets are authored as horizontal Sit.Box rows
        // (icon, icon, icon). When the dock flips to vertical we recursively
        // re-orient any contained Sit.Box so the row stacks top-to-bottom
        // instead of left-to-right. The plugin ABI stays unchanged.
        private void flip_suffix_to_vertical(Sit.Widget w) {
            var b = w as Sit.Box;
            if (b != null) b.orientation = Orientation.VERTICAL;
            for (var c = w.get_first_child(); c != null; c = c.get_next_sibling())
                flip_suffix_to_vertical(c);
        }

        /**
         * Build the outer geometry of a "shell" item. The pill axis follows
         * the dock axis so the suffix expands ALONG the dock (rightward on
         * bottom, downward on left/right) - items stay in their column /
         * row without forcing the dock perpendicular dimension to grow.
         */
        private void build_shell_geometry(out Sit.Box wrapper, out Sit.Box pill, int icon_size) {
            bool vertical = is_dock_vertical();
            wrapper = new Sit.Box(Orientation.VERTICAL, 0);
            wrapper.add_css_class("dock-item-wrapper");

            pill = new Sit.Box(vertical ? Orientation.VERTICAL : Orientation.HORIZONTAL, 0);
            pill.add_css_class("dock-item-pill");
            pill.halign = Align.CENTER;
            wrapper.append(pill);

            var indicator_row = new Sit.Box(Orientation.HORIZONTAL, 3);
            indicator_row.halign = Align.CENTER;
            indicator_row.add_css_class("dock-indicator-row");
            wrapper.append(indicator_row);
        }

        private void animate_shell_button(Sit.Box wrapper, Sit.Box pill, Sit.Button btn) {
            wrapper.set_data("dock_button", btn);
            unowned Sit.Box item_weak = wrapper;
            var hover = new Sit.EventControllerMotion();
            hover.enter.connect(() => DockIconMotion.entered(item_weak, magnifier.enabled));
            hover.leave.connect(() => DockIconMotion.left(item_weak));
            pill.add_controller(hover);
            btn.clicked.connect(() => DockIconMotion.activated(item_weak));
            DockIconMotion.pressable(wrapper);
        }

        private Sit.Widget? create_item_for_key(string key, string[] pinned, int icon_size) {
            if (key == "__update__") {
                Sit.Box wrapper, pill;
                build_shell_geometry(out wrapper, out pill, icon_size);
                var indicator = new UpdateIndicator(icon_size);
                indicator.restart_requested.connect((version) => {
                    var app = (Sit.Application) GLib.Application.get_default();
                    var dialog = new PowerConfirmDialog(
                        app,
                        version,
                        "sinty",
                        _("The update was downloaded and verified. Restart to apply it. Your session will close."),
                        _("Restart now"),
                        () => indicator.apply_update()
                    );
                    dialog.open_dialog();
                });
                indicator.live_requested.connect((version, live_class) => {
                    var app = (Sit.Application) GLib.Application.get_default();
                    bool relogin = live_class == "relogin";
                    var dialog = new PowerConfirmDialog(
                        app,
                        version,
                        "sinty",
                        relogin
                            ? _("Log out and back in to finish updating.")
                            : _("An update is ready and can be applied now: some parts of the desktop restart, your work and apps stay open."),
                        relogin ? _("Log Out") : _("Apply Now"),
                        () => {
                            if (relogin)
                                SessionManager.get_default().logout();
                            else
                                indicator.apply_live.begin();
                        },
                        relogin
                    );
                    dialog.open_dialog();
                });
                indicator.reload_needed.connect(() => {
                    Singularity.SystemMonitor.get_default().notifications.save_now();
                    Process.exit(UpdateIndicator.RELOAD_EXIT_CODE);
                });
                pill.append(indicator);
                wrapper.visible = indicator.visible;
                indicator.notify["visible"].connect(() => {
                    wrapper.visible = indicator.visible;
                });
                return wrapper;
            }
            if (key == "__activities__") {
                Sit.Box wrapper, pill;
                build_shell_geometry(out wrapper, out pill, icon_size);
                var btn = new Button();
                btn.add_css_class("dock-item");
                btn.add_css_class("start-button");
                btn.has_frame = false;
                btn.set_size_request(icon_size + 4, icon_size + 4);
                var icon_theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
                var logo = new Image.from_icon_name(
                    icon_theme.has_icon("emblem-singularity")
                        ? "emblem-singularity"
                        : "view-app-grid-symbolic");
                logo.pixel_size = icon_size;
                btn.set_child(logo);
                btn.clicked.connect(() => { activities_clicked(); });
                pill.append(btn);
                return wrapper;
            }
            if (key == "__apps__") {
                Sit.Box wrapper, pill;
                build_shell_geometry(out wrapper, out pill, icon_size);
                var btn = new Button();
                btn.add_css_class("dock-item");
                btn.add_css_class("apps-button");
                btn.has_frame = false;
                btn.set_size_request(icon_size + 4, icon_size + 4);
                var apps_icon = new Image.from_icon_name("dev.sinty.apps");
                apps_icon.pixel_size = icon_size;
                btn.set_child(apps_icon);
                btn.tooltip_text = _("Apps");
                btn.update_property(Sit.AccessibleProperty.LABEL, _("Apps"), -1);
                btn.clicked.connect(() => { activities_clicked(); });
                pill.append(btn);
                return wrapper;
            }
            if (key == "__ws__") {
                Sit.Box wrapper, pill;
                build_shell_geometry(out wrapper, out pill, icon_size);
                var btn = new Button();
                btn.add_css_class("dock-item");
                btn.add_css_class("workspace-button");
                btn.has_frame = false;
                btn.set_size_request(icon_size + 4, icon_size + 4);
                var ws_icon = new Image.from_icon_name("dev.sinty.workspaces");
                ws_icon.pixel_size = icon_size;
                btn.set_child(ws_icon);
                var sc_ws = SystemMonitor.get_default().shortcuts;
                btn.tooltip_text = sc_ws.tooltip_for(_("Workspaces"), "toggle_workspace_overview");
                _signals.add(sc_ws, sc_ws.shortcut_changed.connect((action, accel) => {
                    if (action == "toggle_workspace_overview")
                        btn.tooltip_text = sc_ws.tooltip_for(_("Workspaces"), "toggle_workspace_overview");
                }));
                btn.clicked.connect(() => { workspace_clicked(); });
                pill.append(btn);
                animate_shell_button(wrapper, pill, btn);
                return wrapper;
            }
            if (key == "sep" || key == "ressep") {
                var sep = new Box(Orientation.VERTICAL, 0);
                sep.add_css_class("dock-separator");
                return sep;
            }
            if (key.has_prefix("res:")) {
                string uri = key.substring(4);
                return create_resource_item(uri, icon_size);
            }
            if (key.has_prefix("pin:")) {
                string app_id = key.substring(4);
                var app_info = app_system.get_app_info(app_id);
                int win_count = count_app_windows(app_id);
                return create_dock_item(app_id, app_info, win_count, true, icon_size);
            }
            if (key.has_prefix("run:")) {
                string app_id = key.substring(4);
                var app_info = app_system.resolve_app_for_id(app_id);
                int win_count = count_app_windows(app_id);
                return create_dock_item(app_id, app_info, win_count, false, icon_size);
            }
            if (key.has_prefix("ext:")) {
                string app_id = key.substring(4);
                var app_info = app_system.get_app_info(app_id);
                if (app_info != null) return create_app_button(app_info, icon_size, true);
                return null;
            }
            if (key.has_prefix("win:")) {
                ulong h = ulong.parse(key.substring(4));
                foreach (var win in app_system.get_active_workspace_windows())
                    if ((ulong) win.handle == h) return create_window_button(win, icon_size);
                return null;
            }
            return null;
        }

        // --- dock item with running indicator and context menu ---

        private static string strip_desktop(string id) {
            string s = id.down();
            if (s.has_suffix(".desktop")) return s[0:s.length - 8];
            return s;
        }


        private void announce_launch(GLib.AppInfo? app_info, string? app_id = null) {
            if (motion_hints == null) return;
            string? id = app_id ?? (app_info != null ? app_info.get_id() : null);
            if (id != null) motion_hints.launch(id);
        }

        private int count_app_windows(string app_id) {
            int n = 0;
            foreach (var win in app_system.get_windows()) {
                if (win.app_id != null && app_system.app_ids_match(app_id, win.app_id)) n++;
            }
            if (n == 0) {
                foreach (var running_id in app_system.get_running_apps()) {
                    if (app_system.app_ids_match(app_id, running_id)) return 1;
                }
            }
            return n;
        }

        // Returns the handle of the first window matching app_id, null if none

        private void* get_window_handle_for_app(string app_id) {
            foreach (var win in app_system.get_windows()) {
                if (app_system.app_ids_match(win.app_id, app_id)) return win.handle;
            }
            return null;
        }

        // True if running_id is already represented by any pinned app

        private HashMap<string, bool> no_dock_cache = new HashMap<string, bool>();

        private bool hidden_from_dock(string app_id) {
            if (no_dock_cache.has_key(app_id)) return no_dock_cache[app_id];
            bool hidden = false;
            string id = app_id.has_suffix(".desktop") ? app_id : app_id + ".desktop";
            var info = new GLib.DesktopAppInfo(id);
            if (info != null && info.has_key("X-Singularity-NoDock")) {
                hidden = info.get_boolean("X-Singularity-NoDock");
            }
            no_dock_cache[app_id] = hidden;
            return hidden;
        }

        private bool is_covered_by_pinned(string running_id, string[] pinned) {
            foreach (var pinned_id in pinned) {
                if (app_system.app_ids_match(pinned_id, running_id)) return true;
            }
            return false;
        }

        // First running window matching app_id, so the dock can reuse the icon
        // and title already resolved on the Window object (the same data the
        // alt-tab switcher uses), instead of resolving only from the desktop
        // entry and missing it for apps like Minecraft or Bitwig (#159, #161).
        private AppSystem.Window? find_window_for(string app_id) {
            foreach (var win in app_system.get_windows()) {
                if (win.app_id == app_id || app_system.app_ids_match(app_id, win.app_id)) return win;
            }
            return null;
        }

        private void load_app_icon(Sit.Image img, string app_id, GLib.AppInfo? app_info,
                                   AppSystem.Window? win = null) {
            var theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
            if (app_info != null) {
                var icon = app_info.get_icon();
                if (icon is ThemedIcon) {
                    foreach (var name in ((ThemedIcon)icon).get_names()) {
                        if (theme.has_icon(name)) { img.icon_name = name; return; }
                    }
                } else if (icon != null) {
                    img.set_from_gicon(icon); return;
                }
            }
            string lower = strip_desktop(app_id);
            if (theme.has_icon(lower)) { img.icon_name = lower; return; }
            // Running window: reuse the icon the switcher already resolved,
            // including the window's own gicon and its title for the XWayland
            // _NET_WM_ICON lookup, before falling back to the generic gear.
            if (win != null) {
                if (win.gicon != null) { img.set_from_gicon(win.gicon); return; }
                string[] cands = {};
                if (win.icon_name != null && win.icon_name != "") cands += win.icon_name;
                if (win.app_id != null && win.app_id != "") {
                    cands += win.app_id;
                    cands += win.app_id.down();
                    int dot = win.app_id.last_index_of(".");
                    if (dot >= 0 && dot + 1 < win.app_id.length)
                        cands += win.app_id.substring(dot + 1).down();
                }
                foreach (string c in cands)
                    if (theme.has_icon(c)) { img.icon_name = c; return; }
                var wtex = Singularity.xwayland_icon(win.app_id, win.title);
                if (wtex != null) { img.set_from_paintable(wtex); return; }
            }
            // XWayland apps (games, Wine, Discord) carry their icon in
            // _NET_WM_ICON; use it before the generic placeholder (#93).
            var tex = Singularity.xwayland_icon(app_id, null);
            if (tex != null) { img.set_from_paintable(tex); return; }
            img.icon_name = "application-x-executable";
        }

        private void show_app_context_menu(Widget parent, string app_id, GLib.AppInfo? app_info,
                                            int win_count, bool is_pinned_app, bool shift_held = false,
                                            AppSystem.Window? window = null) {
            bool is_running = win_count > 0;
            string display_name = app_info != null ? app_info.get_display_name() : app_id;
            var menu = new Singularity.Widgets.ContextMenu(parent);
            menu.position = Sit.PositionType.TOP;
            menu.unmap.connect(() => {
                _menu_open = false;
                update_autohide_state();
            });
            _menu_open = true;
            update_autohide_state();

            // "Keep expanded" toggle for items with a suffix widget extension active
            if (has_extension_for_app(app_id)) {
                bool kept = _kept_expanded.contains(app_id);
                menu.add_item(kept ? "Auto-hide widget" : "Keep widget expanded",
                              kept ? "view-restore-symbolic" : "view-fullscreen-symbolic", () => {
                    toggle_keep_expanded(app_id);
                });
                menu.add_separator();
            }

            // Plugin-provided context menu items
            var request = new Singularity.DockContextMenuRequest(
                app_id, display_name, is_running, is_pinned_app, win_count);
            bool plugin_added = false;
            foreach (var provider in _menu_providers) {
                if (provider.populate_context_menu(menu, request))
                    plugin_added = true;
            }
            if (plugin_added) menu.add_separator();

            if (!is_running) {
                menu.add_item("Open", "system-run-symbolic", () => {
                    if (app_info != null) {
                        announce_launch(app_info, app_id);
                        AppSystem.launch_app(app_info);
                    }
                });
                if (app_info != null && GpuOffload.get_default().available && !GpuOffload.prefers(app_info)) {
                    menu.add_item(_("Open with Dedicated GPU"), "video-display-symbolic", () => {
                        announce_launch(app_info, app_id);
                        AppSystem.launch_app(app_info, null, true);
                    });
                }
            } else {
                menu.add_item("New Window", "window-new-symbolic", () => {
                    if (app_info == null) return;
                    announce_launch(app_info, app_id);
                    if (!launch_new_window_action(app_info))
                        AppSystem.launch_app(app_info);
                });
            }
            var dai = app_info as DesktopAppInfo;
            if (dai != null) {
                var entry = new KeyFile();
                string? entry_path = dai.get_filename();
                if (entry_path != null) {
                    try {
                        entry.load_from_file(entry_path, KeyFileFlags.NONE);
                    } catch (Error e) {
                        entry = new KeyFile();
                    }
                }
                foreach (string action_id in dai.list_actions()) {
                    string captured_id = action_id.dup();
                    string action_name = dai.get_action_name(captured_id);
                    if (is_running && (action_name.down().contains("new window")
                            || captured_id.down().contains("new-window"))) continue;
                    string group = "Desktop Action " + captured_id;
                    GLib.Icon icon = new ThemedIcon("go-next-symbolic");
                    bool wants_reply = false;
                    try {
                        if (entry.has_key(group, "Icon")) {
                            string icon_value = entry.get_string(group, "Icon").strip();
                            if (icon_value != "") icon = GLib.Icon.new_for_string(icon_value);
                        }
                        if (entry.has_key(group, "X-Singularity-Dock-Reply"))
                            wants_reply = entry.get_boolean(group, "X-Singularity-Dock-Reply");
                    } catch (Error e) { }
                    menu.add_item_gicon(action_name, icon, () => {
                        if (!ParentalEnforcer.get_default().allows(dai)) return;
                        if (wants_reply) activate_action_reply.begin(dai, captured_id);
                        else dai.launch_action(captured_id, Gdk.Display.get_default().get_app_launch_context());
                    });
                }
            }

            if (is_running) Singularity.ContinueMenu.append(menu, { app_id });

            menu.add_separator();

            if (is_pinned_app) {
                menu.add_item("Remove from Dock", "list-remove-symbolic", () => {
                    app_system.unpin_app(app_id);
                });
            } else if (is_running) {
                menu.add_item("Keep in Dock", "starred-symbolic", () => {
                    app_system.pin_app(app_id);
                });
            }

            if (is_running) {
                menu.add_separator();
                if (window != null) {
                    menu.add_item(_("Close Window"), "window-close-symbolic", () => {
                        if (window.handle != null) Singularity.close_window(window.handle);
                    });
                }
                var pause = Singularity.AppPause.get_default();
                if (pause.is_paused(app_id)) {
                    menu.add_item(_("Resume"), "media-playback-start-symbolic", () => {
                        pause.resume(app_id);
                    });
                } else if (pause.can_pause(app_id)) {
                    menu.add_item(_("Pause"), "media-playback-pause-symbolic", () => {
                        pause.pause(app_id);
                    });
                }
                menu.add_item("Quit", "application-exit-symbolic", () => {
                    // Close this app's own windows, not whatever is focused.
                    foreach (var win in app_system.get_windows()) {
                        if (app_system.app_ids_match(win.app_id, app_id))
                            Singularity.close_window(win.handle);
                    }
                });
                var force_separator = new Sit.Separator(Sit.Orientation.HORIZONTAL);
                var force_row = new Singularity.Widgets.MenuRow("Force Kill", "process-stop-symbolic");
                force_row.halign = Sit.Align.FILL;
                force_row.add_css_class("destructive-action");
                force_separator.visible = shift_held;
                force_row.visible = shift_held;
                unowned var menu_weak = menu;
                force_row.clicked.connect(() => {
                    menu_weak.popdown();
                    force_kill_app.begin(app_id);
                });
                menu.add_widget(force_separator);
                menu.add_widget(force_row);
                var seat = parent.get_display().get_default_seat();
                var keyboard = seat != null ? seat.get_keyboard() : null;
                if (keyboard != null) {
                    ulong watch = keyboard.notify["modifier-state"].connect(() => {
                        bool shift = (keyboard.modifier_state & Gdk.ModifierType.SHIFT_MASK) != 0;
                        force_separator.visible = shift;
                        force_row.visible = shift;
                    });
                    menu.unmap.connect(() => {
                        if (watch != 0) keyboard.disconnect(watch);
                        watch = 0;
                    });
                }
            }
            if (app_system.app_ids_match(app_id, "dev.sinty.leafs") && FileUtils.test("/usr/bin/ush", FileTest.IS_EXECUTABLE)) {
                var host_separator = new Sit.Separator(Sit.Orientation.HORIZONTAL);
                var host_row = new Singularity.Widgets.MenuRow(_("Host Shell"), "utilities-terminal-symbolic");
                host_row.halign = Sit.Align.FILL;
                host_row.add_css_class("destructive-action");
                host_separator.visible = shift_held;
                host_row.visible = shift_held;
                unowned var host_menu = menu;
                host_row.clicked.connect(() => {
                    host_menu.popdown();
                    launch_host_shell(app_info);
                });
                menu.add_widget(host_separator);
                menu.add_widget(host_row);
                var host_seat = parent.get_display().get_default_seat();
                var host_keyboard = host_seat != null ? host_seat.get_keyboard() : null;
                if (host_keyboard != null) {
                    ulong host_watch = host_keyboard.notify["modifier-state"].connect(() => {
                        bool shift = (host_keyboard.modifier_state & Gdk.ModifierType.SHIFT_MASK) != 0;
                        host_separator.visible = shift;
                        host_row.visible = shift;
                    });
                    menu.unmap.connect(() => {
                        if (host_watch != 0) host_keyboard.disconnect(host_watch);
                        host_watch = 0;
                    });
                }
            }
            menu.popup();
        }

        private void launch_host_shell(GLib.AppInfo? app_info) {
            string exe = app_info != null && app_info.get_executable() != null ? app_info.get_executable() : "singularity-leafs";
            try {
                var host = GLib.AppInfo.create_from_commandline(GLib.Shell.quote(exe) + " --host-shell", _("Host Shell"), AppInfoCreateFlags.NONE);
                host.launch(null, Gdk.Display.get_default().get_app_launch_context());
            } catch (Error e) {
                warning("dock: cannot open the host shell: %s", e.message);
            }
        }

        private async void activate_action_reply(DesktopAppInfo dai, string action_id) {
            string app_id = dai.get_id() ?? "";
            if (app_id.has_suffix(".desktop")) app_id = app_id.substring(0, app_id.length - 8);
            bool done = false;
            if (app_id != "" && GLib.Application.id_is_valid(app_id)) {
                try {
                    var bus = yield GLib.Bus.get(BusType.SESSION);
                    done = yield DockDBusService.call_reply(bus, app_id,
                        Singularity.DockMenu.reply_path_for(app_id), action_id, true);
                } catch (Error e) {
                    warning("dock: cannot reach %s: %s", app_id, e.message);
                }
            }
            if (!done && ParentalEnforcer.get_default().allows(dai)) dai.launch_action(action_id, Gdk.Display.get_default().get_app_launch_context());
        }

        private bool launch_new_window_action(GLib.AppInfo app_info) {
            var dai = app_info as DesktopAppInfo;
            if (dai == null) return false;
            foreach (string aid in dai.list_actions()) {
                string an = dai.get_action_name(aid).down();
                if (an.contains("new window") || aid.down().contains("new-window")) {
                    if (!ParentalEnforcer.get_default().allows(dai)) return true;
                    dai.launch_action(aid, Gdk.Display.get_default().get_app_launch_context());
                    return true;
                }
            }
            return false;
        }

        private async void force_kill_app(string app_id) {
            var terminator = new ProcessTerminator();
            bool has_windows = false;
            foreach (var win in app_system.get_windows()) {
                if (!app_system.app_ids_match(win.app_id, app_id)) continue;
                has_windows = true;
                int pid;
                uint source;
                if (ProcessInfo.get_pid(win.handle, out pid, out source) && !terminator.add(pid))
                    message("dock: force quit of %s skips pid %d", app_id, pid);
            }
            int[] pids = terminator.list_pids();
            if (pids.length == 0) {
                string name = app_id;
                var info = app_system.resolve_app_for_id(app_id);
                if (info != null && info.get_display_name() != null) name = info.get_display_name();
                string body = has_windows
                    ? _("The system could not tell which process owns its windows, so nothing was stopped.")
                    : _("It has no open windows to identify its process, so nothing was stopped.");
                var hints = new HashTable<string, Variant>(str_hash, str_equal);
                hints.insert("urgency", new Variant.byte(1));
                SystemMonitor.get_default().notifications.notify(_("Dock"), 0,
                    "process-stop-symbolic", _("Cannot force quit %s").printf(name), body, {}, hints, -1);
                message("dock: force quit of %s: no process found", app_id);
                return;
            }
            string[] listed = {};
            foreach (int p in pids) listed += p.to_string();
            message("dock: force quit of %s: pids %s", app_id, string.joinv(" ", listed));
            int killed = yield terminator.terminate();
            if (killed > 0) message("dock: force quit of %s: %d processes ignored SIGTERM and were killed", app_id, killed);
        }

        // A dropped resource rendered as a dock item - identical pill
        // geometry, hover and click behaviour to an app icon (no special
        // bounce / styling), just a different icon and click action.
        private Sit.Widget create_resource_item(string uri, int icon_size) {
            Sit.Box wrapper, pill;
            build_shell_geometry(out wrapper, out pill, icon_size);
            wrapper.set_data<string>("res_uri", uri);

            var btn = new Button();
            btn.add_css_class("dock-item");
            btn.has_frame = false;
            btn.set_size_request(icon_size + 4, icon_size + 4);
            btn.tooltip_text = resources_area.tooltip_for(uri);

            var visual = resources_area.make_visual(uri, icon_size);
            visual.halign = Align.CENTER;
            visual.valign = Align.CENTER;
            btn.set_child(visual);

            btn.clicked.connect(() => resources_area.activate(uri, btn));

            var rc = new GestureClick();
            rc.button = Gdk.BUTTON_SECONDARY;
            unowned Button btn_weak = btn;
            rc.pressed.connect((n, x, y) => {
                resources_area.show_menu(uri, btn_weak, x, y);
            });
            btn.add_controller(rc);

            // Drag source to reorder among resources / apps.
            var drag = new DragSource();
            drag.actions = Gdk.DragAction.MOVE;
            string captured = "res:" + uri;
            unowned Button vis_weak = btn;
            drag.prepare.connect((x, y) => new Gdk.ContentProvider.for_value(captured));
            drag.drag_begin.connect((d) => {
                var snap = snapshot_paintable(vis_weak);
                if (snap != null)
                    drag.set_icon(snap, vis_weak.get_width() / 2, vis_weak.get_height() / 2);
            });
            btn.add_controller(drag);

            pill.append(btn);
            return wrapper;
        }

        private Sit.Box create_dock_item(string app_id, GLib.AppInfo? app_info, int win_count, bool is_pinned_app, int icon_size) {
            bool is_running = win_count > 0;
            AppSystem.Window? rep_win = is_running ? find_window_for(app_id) : null;
            string display_name = app_info != null
                ? app_info.get_display_name()
                : (rep_win != null && rep_win.title != null && rep_win.title != "" ? rep_win.title : app_id);

            // Pill axis follows the dock axis: horizontal on bottom dock
            // (icon | suffix), vertical on left/right dock (icon stacked
            // above the suffix). The wrapper stays VERTICAL in both cases
            // because the running-indicator dots always go below the pill.
            bool vertical = is_dock_vertical();
            var wrapper = new Sit.Box(Orientation.VERTICAL, 0);
            wrapper.set_data("app_id", app_id.dup());
            wrapper.add_css_class("dock-item-wrapper");

            var pill = new Sit.Box(vertical ? Orientation.VERTICAL : Orientation.HORIZONTAL, 0);
            pill.add_css_class("dock-item-pill");
            pill.halign = Align.CENTER;
            wrapper.append(pill);
            wrapper.set_data("pill", pill);

            var btn = new Button();
            btn.add_css_class("dock-item");
            btn.has_frame = false;
            btn.set_data("app_id", app_id.dup());
            btn.set_size_request(icon_size + 4, icon_size + 4);
            btn.tooltip_text = display_name;

            var img = new Image();
            img.pixel_size = icon_size;
            img.halign = Align.CENTER;
            img.valign = Align.CENTER;
            load_app_icon(img, app_id, app_info, rep_win);
            btn.set_child(magnifier.wrap(img));

            var item_overlay = new Overlay();
            item_overlay.set_child(btn);
            pill.append(item_overlay);

            wrapper.set_data("dock_button", btn);
            wrapper.set_data("item_overlay", item_overlay);
            wrapper.set_data("app_info_ref", app_info);
            wrapper.set_data<int>("icon_size", icon_size);

            // Suffix revealer - slide direction matches the pill axis:
            // bottom dock -> slide-right, side dock -> slide-down.
            var suffix_revealer = new Sit.Revealer();
            suffix_revealer.transition_type = vertical
                ? Sit.RevealerTransitionType.SLIDE_DOWN
                : Sit.RevealerTransitionType.SLIDE_RIGHT;
            suffix_revealer.transition_duration = 200;
            suffix_revealer.reveal_child = false;
            var suffix_box = new Sit.Box(
                vertical ? Orientation.VERTICAL : Orientation.HORIZONTAL, 4);
            suffix_box.add_css_class("dock-suffix-area");
            suffix_box.halign = vertical ? Align.CENTER : Align.START;
            suffix_box.valign = vertical ? Align.START  : Align.CENTER;
            suffix_revealer.set_child(suffix_box);
            pill.append(suffix_revealer);
            wrapper.set_data("suffix_revealer", suffix_revealer);
            wrapper.set_data("suffix_box", suffix_box);

            // Indicator dots beneath the pill - wrapper is VERTICAL even
            // when the dock is on the side.
            var indicator_row = new Box(Orientation.HORIZONTAL, 3);
            indicator_row.halign = Align.CENTER;
            indicator_row.add_css_class("dock-indicator-row");
            int dot_count = is_running ? int.min(win_count, 3) : 0;
            for (int i = 0; i < dot_count; i++) {
                var dot = new Box(Orientation.HORIZONTAL, 0);
                dot.add_css_class("dock-indicator-dot");
                indicator_row.append(dot);
            }
            wrapper.append(indicator_row);

            // Hover handled on the pill so the dot row never expands the suffix.
            var hover = new Sit.EventControllerMotion();
            unowned Sit.Box pill_weak = pill;
            unowned Sit.Revealer rev_weak = suffix_revealer;
            unowned Sit.Box item_weak = wrapper;
            hover.enter.connect(() => {
                DockIconMotion.entered(item_weak, magnifier.enabled);
                if (suffix_box.get_first_child() != null && !rev_weak.reveal_child) {
                    pin_expansion();
                    pill_weak.add_css_class("expanded");
                    rev_weak.reveal_child = true;
                }
                cancel_preview_dismiss();
                arm_preview_show(pill_weak, app_id);
            });
            hover.motion.connect((x, y) => {
                cancel_preview_dismiss();
                arm_preview_show(pill_weak, app_id);
            });
            hover.leave.connect(() => {
                DockIconMotion.left(item_weak);
                if (!_kept_expanded.contains(app_id) && rev_weak.reveal_child) {
                    pill_weak.remove_css_class("expanded");
                    rev_weak.reveal_child = false;
                    unpin_expansion();
                }
                cancel_preview_show();
                if (_preview_popover != null) schedule_preview_dismiss();
            });
            pill.add_controller(hover);
            DockIconMotion.pressable(wrapper);

            // No surface-recenter workaround needed: the dock window is
            // anchored on all perpendicular edges, so growing/shrinking the
            // pill only re-layouts dock_box (halign=CENTER) within the
            // stable full-width surface.

            // Apply current extension state
            apply_extensions_to_item(wrapper, app_id, app_info, icon_size);

            // Click: minimize if app is active/focused, raise if running, launch if not
            unowned Sit.Box wrapper_weak = wrapper;
            unowned Button btn_weak = btn;
            var pause = Singularity.AppPause.get_default();
            if (pause.is_paused(app_id)) btn.add_css_class("paused");
            ulong pause_watch = pause.changed.connect((changed_id, paused) => {
                if (AppPause.scope_name(changed_id) != AppPause.scope_name(app_id)) return;
                if (paused) btn_weak.add_css_class("paused");
                else btn_weak.remove_css_class("paused");
            });
            btn.destroy.connect(() => pause.disconnect(pause_watch));
            btn.clicked.connect(() => {
                pause.resume(app_id);
                DockIconMotion.activated(wrapper_weak);
                var app_wins = new Gee.ArrayList<AppSystem.Window>();
                foreach (var w in app_system.get_windows())
                    if (w.app_id != null && app_system.app_ids_match(app_id, w.app_id)) app_wins.add(w);

                if (app_wins.size > 1) {
                    var focused = app_system.get_focused_window_handle();
                    int cur = -1;
                    for (int i = 0; i < app_wins.size; i++)
                        if (app_wins[i].handle == focused) { cur = i; break; }
                    Singularity.wayland_activate_window(app_wins[(cur + 1) % app_wins.size].handle);
                    return;
                }

                void* handle = get_window_handle_for_app(app_id);
                if (handle != null) {
                    var focused = app_system.get_focused_window_handle();
                    var win = app_system.get_window_by_handle(handle);
                    bool minimized = win != null && win.is_minimized;
                    if (focused == handle && !minimized) {
                        Singularity.minimize_window(handle);
                    } else {
                        Singularity.wayland_activate_window(handle);
                    }
                } else if (app_info != null) {
                    announce_launch(app_info, app_id);
                    AppSystem.launch_app(app_info);
                    DockLaunchFeedback.play(wrapper_weak, _settings.get_string("dock-position"));
                }
            });

            // Right-click context menu - recompute win_count live.
            // Holding Shift while right-clicking exposes destructive actions
            // (Force Kill) - the gesture's current_event_state lets us peek
            // at the modifier without a separate controller.
            var right_click = new GestureClick();
            right_click.button = Gdk.BUTTON_SECONDARY;
            unowned GestureClick rc_weak = right_click;
            right_click.pressed.connect((n, x, y) => {
                dismiss_window_previews();
                int current_win_count = count_app_windows(app_id);
                bool shift = (rc_weak.get_current_event_state() & Gdk.ModifierType.SHIFT_MASK) != 0;
                show_app_context_menu(btn_weak, app_id, app_info, current_win_count, is_pinned_app, shift);
            });
            btn.add_controller(right_click);

            // Drag source for reordering pinned apps
            var drag_source = new DragSource();
            drag_source.set_actions(Gdk.DragAction.MOVE);
            unowned DragSource ds_weak = drag_source;
            drag_source.prepare.connect((x, y) => {
                return new Gdk.ContentProvider.for_value(app_id);
            });
            unowned Button icon_btn_weak = btn;
            drag_source.drag_begin.connect((drag) => {
                // Drag the actual icon (a snapshot of the dock button), not
                // the GTK default which renders the string value as text.
                var snap = snapshot_paintable(icon_btn_weak);
                if (snap != null) {
                    ds_weak.set_icon(snap, icon_btn_weak.get_width() / 2,
                                     icon_btn_weak.get_height() / 2);
                } else if (app_info != null) {
                    var icon = app_info.get_icon();
                    if (icon is ThemedIcon) {
                        var theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
                        var names = ((ThemedIcon)icon).get_names();
                        if (names.length > 0) {
                            var paintable = theme.lookup_icon(names[0], null, icon_size, 1, TextDirection.NONE, 0);
                            if (paintable != null) ds_weak.set_icon(paintable, 0, 0);
                        }
                    }
                }
            });
            wrapper.add_controller(drag_source);
            wrapper.set_data("indicator_row", indicator_row);

            return wrapper;
        }

        private Button create_window_button(Singularity.AppSystem.Window win, int icon_size) {
            var btn = new Button();
            btn.add_css_class("dock-item");
            btn.add_css_class("dock-item-extended");
            btn.has_frame = false;
            btn.set_data("win_handle", win.handle);
            btn.set_data("app_id", win.app_id);

            var box = new Box(Orientation.HORIZONTAL, 8);
            box.valign = Align.CENTER;

            // Resolve the AppInfo for the window's app_id so we can fall back
            // to its themed icon + display name when the Wayland surface
            // didn't expose a usable gicon (Chromium apps) or when title still
            // holds the raw app_id (e.g. "dev.sinty.leafs" before the window
            // sets its title).
            var app_info = app_system.get_app_info(win.app_id);

            var img = new Image();
            img.pixel_size = icon_size;
            if (win.gicon != null) {
                img.set_from_gicon(win.gicon);
            } else if (app_info != null) {
                load_app_icon(img, win.app_id, app_info);
            } else if (win.icon_name != null && win.icon_name.length > 0) {
                img.set_from_icon_name(win.icon_name);
            } else {
                img.icon_name = "application-x-executable";
            }
            box.append(img);

            string title = win.title;
            bool title_is_raw_id =
                title == null || title.length == 0 ||
                title == win.app_id ||
                title.down() == win.app_id.down() ||
                title.has_prefix("dev.sinty.") ||
                (title.contains(".") && !title.contains(" "));
            if (title_is_raw_id && app_info != null)
                title = app_info.get_display_name();
            if (title == null || title.length == 0)
                title = win.app_id;

            var lbl = new Label(title);
            lbl.add_css_class("dock-item-title");
            lbl.ellipsize = Pango.EllipsizeMode.END;
            lbl.max_width_chars = 15;
            btn.set_data("title_label", lbl);
            box.append(lbl);

            btn.set_child(box);
            btn.add_css_class("running");

            btn.clicked.connect(() => {
                Singularity.wayland_activate_window(win.handle);
            });
            var motion = new EventControllerMotion();
            motion.enter.connect(() => {
                cancel_preview_dismiss();
                arm_preview_show(btn, win.app_id, win.handle);
            });
            motion.leave.connect(() => {
                cancel_preview_show();
                schedule_preview_dismiss();
            });
            btn.add_controller(motion);
            var context = new GestureClick();
            context.button = Gdk.BUTTON_SECONDARY;
            context.pressed.connect(() => {
                dismiss_window_previews();
                bool shift = (context.get_current_event_state() & Gdk.ModifierType.SHIFT_MASK) != 0;
                show_app_context_menu(btn, win.app_id, app_info, count_app_windows(win.app_id),
                    app_system.is_pinned(win.app_id), shift, win);
            });
            btn.add_controller(context);
            var close = new GestureClick();
            close.button = Gdk.BUTTON_MIDDLE;
            close.pressed.connect(() => {
                if (win.handle != null) Singularity.close_window(win.handle);
            });
            btn.add_controller(close);
            return btn;
        }

        private Button create_app_button(GLib.AppInfo app_info, int icon_size, bool is_quick_launch) {
            var btn = new Button();
            btn.add_css_class("dock-item");
            if (is_quick_launch) {
                btn.add_css_class("dock-item-quick-launch");
            }
            btn.has_frame = false;
            btn.set_data("app_id", app_info.get_id());
            btn.set_size_request(icon_size + 4, icon_size + 4);

            var icon = app_info.get_icon();
            var img = new Image();
            img.pixel_size = icon_size;

            if (icon is ThemedIcon) {
                var theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
                bool set = false;
                foreach (var name in ((ThemedIcon) icon).get_names()) {
                    if (theme.has_icon(name)) {
                        img.icon_name = name;
                        set = true;
                        break;
                    }
                }
                if (!set) img.icon_name = "application-x-executable";
            } else if (icon != null) {
                img.set_from_gicon(icon);
            } else {
                img.icon_name = "application-x-executable";
            }

            btn.set_child(img);
            if (!is_quick_launch && app_system.is_app_running(app_info.get_id())) {
                btn.add_css_class("running");
            }

            var drag_source = new DragSource();
            drag_source.set_actions(Gdk.DragAction.MOVE);
            unowned DragSource ds2_weak = drag_source;
            drag_source.prepare.connect((x, y) => {
                return new Gdk.ContentProvider.for_value(app_info.get_id());
            });
            drag_source.drag_begin.connect((drag) => {
                var drag_icon = app_info.get_icon();
                if (drag_icon != null && drag_icon is ThemedIcon) {
                    var theme = Sit.IconTheme.get_for_display(Gdk.Display.get_default());
                    var names = ((ThemedIcon)drag_icon).get_names();
                    if (names.length > 0) {
                        var paintable = theme.lookup_icon(names[0], null, icon_size, 1, TextDirection.NONE, 0);
                        if (paintable != null) ds2_weak.set_icon(paintable, 0, 0);
                    }
                }
            });
            btn.add_controller(drag_source);

            btn.clicked.connect(() => {
                announce_launch(app_info);
                AppSystem.launch_app(app_info);
            });
            var context = new GestureClick();
            context.button = Gdk.BUTTON_SECONDARY;
            context.pressed.connect(() => {
                dismiss_window_previews();
                bool shift = (context.get_current_event_state() & Gdk.ModifierType.SHIFT_MASK) != 0;
                show_app_context_menu(btn, app_info.get_id(), app_info,
                    count_app_windows(app_info.get_id()), app_system.is_pinned(app_info.get_id()), shift);
            });
            btn.add_controller(context);
            return btn;
        }

        private Widget? placeholder = null;

        // Interleaved pinned-apps + resources, ordered by `dock-order`.
        // Items missing from dock-order fall back to the end, in their own
        // settings' order (so newly pinned apps / freshly dropped resources
        // still appear). Returns keys like "pin:<id>" / "res:<uri>".
        private Gee.ArrayList<string> unified_pinned_order(string[] pinned) {
            var result = new Gee.ArrayList<string>();
            var seen = new Gee.HashSet<string>();

            // Membership sets.
            var pin_set = new Gee.HashSet<string>();
            foreach (var p in pinned) {
                if (!ParentalEnforcer.get_default().hides(p) && app_system.get_app_info(p) != null) pin_set.add("pin:" + p);
            }
            var res_set = new Gee.HashSet<string>();
            foreach (var u in resources_area.uris()) res_set.add("res:" + u);

            // 1) Honour saved order for items that still exist.
            foreach (var k in _settings.get_strv("dock-order")) {
                if (seen.contains(k)) continue;
                if ((k.has_prefix("pin:") && pin_set.contains(k)) ||
                    (k.has_prefix("res:") && res_set.contains(k))) {
                    result.add(k);
                    seen.add(k);
                }
            }
            // 2) Append pinned apps not yet placed (newly pinned).
            foreach (var p in pinned) {
                string k = "pin:" + p;
                if (!seen.contains(k) && pin_set.contains(k)) { result.add(k); seen.add(k); }
            }
            // 3) Append resources not yet placed (freshly dropped).
            foreach (var u in resources_area.uris()) {
                string k = "res:" + u;
                if (!seen.contains(k)) { result.add(k); seen.add(k); }
            }
            return result;
        }

        // Persist a reordering: place `key` at `index` within the unified
        // pinned+resource sequence, then write dock-order.
        private void reorder_unified(string key, int index) {
            var cur = unified_pinned_order(app_system.pinned_apps);
            cur.remove(key);
            index = int.max(0, int.min(index, cur.size));
            cur.insert(index, key);
            string[] arr = {};
            foreach (var k in cur) arr += k;
            _settings.set_strv("dock-order", arr);
            schedule_refresh();
        }

        // Count pinned/resource items (pin:/res:) before the placeholder.
        private int unified_index_at_placeholder() {
            int idx = 0;
            Widget? child = dock_box.get_first_child();
            while (child != null && child != placeholder) {
                if (child.get_data<string>("res_uri") != null ||
                    child.get_data<string>("app_id") != null) {
                    // Only count items that belong to the pinned section.
                    idx++;
                }
                child = child.get_next_sibling();
            }
            // Subtract the workspace button (always first, has neither
            // res_uri nor app_id -> not counted) - nothing to subtract.
            return idx;
        }

        private void setup_dnd() {
            var drop_target = new DropTarget(typeof(string), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
            var drop_motion = new DropControllerMotion();

            drop_motion.enter.connect((x, y) => {
                if (placeholder == null) {
                    int i_size = Singularity.FormShell.dock_icon_size(_settings, get_target_monitor());
                    placeholder = new Button();
                    placeholder.add_css_class("dock-item");
                    placeholder.add_css_class("placeholder");
                    placeholder.set_size_request(i_size + 4, i_size + 4);
                    placeholder.opacity = 0.5;
                    dock_box.append(placeholder);
                }
            });

            drop_motion.motion.connect((x, y) => {
                if (placeholder == null) return;
                Widget? insert_after = null;
                Widget? child = dock_box.get_first_child();
                while (child != null) {
                    if (child == placeholder) { child = child.get_next_sibling(); continue; }
                    Graphene.Rect bounds;
                    if (child.compute_bounds(dock_box, out bounds)) {
                        double mid = bounds.origin.x + bounds.size.width / 2;
                        if (x > mid) insert_after = child;
                        else break;
                    }
                    child = child.get_next_sibling();
                }
                dock_box.reorder_child_after(placeholder, insert_after);
            });

            drop_motion.leave.connect(() => {
                if (placeholder != null) {
                    dock_box.remove(placeholder);
                    placeholder = null;
                }
            });

            drop_target.drop.connect((value, x, y) => {
                string app_id = (string)value;
                if (app_id.has_prefix("dock:")) {
                    if (placeholder != null) {
                        dock_box.remove(placeholder);
                        placeholder = null;
                    }
                    return false;
                }
                int uni_index = unified_index_at_placeholder();

                // Reordering an existing resource item.
                if (app_id.has_prefix("res:")) {
                    if (placeholder != null) {
                        dock_box.remove(placeholder);
                        placeholder = null;
                    }
                    reorder_unified(app_id, uni_index);
                    return true;
                }

                // A dropped string that looks like a file/URL is a NEW
                // RESOURCE - add it, then position it where it was dropped.
                string first = app_id.strip().split("\n")[0].strip();
                if (first.has_prefix("file://") || first.has_prefix("http://") ||
                    first.has_prefix("https://") || first.has_prefix("/")) {
                    if (placeholder != null) {
                        dock_box.remove(placeholder);
                        placeholder = null;
                    }
                    string uri = first.has_prefix("/")
                        ? GLib.File.new_for_path(first).get_uri()
                        : first;
                    resources_area.add_uri(uri);
                    reorder_unified("res:" + uri, uni_index);
                    return true;
                }

                // Otherwise it's an app. Pin it if needed, then place it at
                // the drop position within the unified pinned+resource order.
                if (placeholder != null) {
                    dock_box.remove(placeholder);
                    placeholder = null;
                }
                if (!app_system.is_pinned(app_id))
                    app_system.insert_pinned_app(app_id, 0);
                reorder_unified("pin:" + app_id, uni_index);
                return true;
            });

            dock_box.add_controller(drop_target);
            dock_box.add_controller(drop_motion);

            setup_resource_dnd();
        }

        // Accept files / folders / links dropped onto the dock from any app.
        private void setup_resource_dnd() {
            // GdkFileList covers files dragged from file managers; the URI /
            // string types cover links dragged from browsers and editors.
            var rt = new DropTarget(typeof(Gdk.FileList), Gdk.DragAction.COPY);
            rt.set_gtypes(new GLib.Type[] {
                typeof(Gdk.FileList), typeof(GLib.File), typeof(string)
            });
            rt.drop.connect((value, x, y) => {
                bool handled = false;
                if (value.holds(typeof(Gdk.FileList))) {
                    var fl = (Gdk.FileList) value.get_boxed();
                    foreach (unowned GLib.File f in fl.get_files()) {
                        resources_area.add_uri(f.get_uri());
                        handled = true;
                    }
                } else if (value.holds(typeof(GLib.File))) {
                    var f = (GLib.File) value.get_object();
                    if (f != null) { resources_area.add_uri(f.get_uri()); handled = true; }
                } else if (value.holds(typeof(string))) {
                    string s = value.get_string().strip();
                    // A dropped string may be a URL or one-or-more URIs/paths.
                    foreach (var tok in s.split("\n")) {
                        string t = tok.strip();
                        if (t == "") continue;
                        if (t.has_prefix("http://") || t.has_prefix("https://")) {
                            resources_area.add_uri(t); handled = true;
                        } else if (t.has_prefix("file://")) {
                            resources_area.add_uri(t); handled = true;
                        } else if (t.has_prefix("/")) {
                            resources_area.add_uri(GLib.File.new_for_path(t).get_uri());
                            handled = true;
                        }
                    }
                }
                return handled;
            });
            // Add to the whole dock surface so users can drop anywhere on it.
            main_container.add_controller(rt);
        }

        // destroy() does not run dispose() in GTK4 (see window_was_destroyed),
        // so the teardown has to happen here, not only when the last reference
        // goes: otherwise a replaced dock keeps answering signals.
        public new void destroy() {
            teardown();
            base.destroy();
            // Not inline: the caller may still be inside one of our handlers.
            GLib.Idle.add(() => {
                release_window_tree(this);
                return GLib.Source.REMOVE;
            });
        }

        ~Dock() {
            debug("Dock released");
        }

        private void teardown() {
            if (_disposed) return;
            _disposed = true;
            _signals.clear();
            // Its alias callback references this dock.
            motion_hints = null;
            foreach (var entry in _item_extension_handlers.entries)
                GLib.SignalHandler.disconnect(entry.key, entry.value);
            _item_extension_handlers.clear();
            _item_extensions.clear();
            _menu_providers.clear();
            _dbus_service = null;
            if (_preview_dismiss_id != 0) {
                GLib.Source.remove(_preview_dismiss_id);
                _preview_dismiss_id = 0;
            }
            if (_preview_show_id != 0) {
                GLib.Source.remove(_preview_show_id);
                _preview_show_id = 0;
            }
            var as = app_system;
            if (_sig_config_changed != 0)       { GLib.SignalHandler.disconnect(as, _sig_config_changed); _sig_config_changed = 0; }
            if (_sig_apps_changed != 0)          { GLib.SignalHandler.disconnect(as, _sig_apps_changed); _sig_apps_changed = 0; }
            if (_sig_running_apps_changed != 0)  { GLib.SignalHandler.disconnect(as, _sig_running_apps_changed); _sig_running_apps_changed = 0; }
            if (_sig_app_focused != 0)           { GLib.SignalHandler.disconnect(as, _sig_app_focused); _sig_app_focused = 0; }
            if (_sig_window_focused != 0)        { GLib.SignalHandler.disconnect(as, _sig_window_focused); _sig_window_focused = 0; }
            if (_sig_pulse_app != 0)             { GLib.SignalHandler.disconnect(as, _sig_pulse_app); _sig_pulse_app = 0; }
            if (_sig_any_maximized != 0)         { GLib.SignalHandler.disconnect(as, _sig_any_maximized); _sig_any_maximized = 0; }
            if (_sig_window_output != 0)         { GLib.SignalHandler.disconnect(as, _sig_window_output); _sig_window_output = 0; }
            if (_sig_app_title_changed != 0)     { GLib.SignalHandler.disconnect(as, _sig_app_title_changed); _sig_app_title_changed = 0; }
            if (_sig_workspaces_changed != 0)    { GLib.SignalHandler.disconnect(as, _sig_workspaces_changed); _sig_workspaces_changed = 0; }
            if (_sig_any_fullscreen != 0)        { GLib.SignalHandler.disconnect(as, _sig_any_fullscreen); _sig_any_fullscreen = 0; }
            if (_sig_app_closed != 0)            { GLib.SignalHandler.disconnect(as, _sig_app_closed); _sig_app_closed = 0; }
            if (_sig_background_effect != 0) {
                _settings.disconnect(_sig_background_effect);
                _sig_background_effect = 0;
            }
            if (_sig_blur_strength != 0) {
                _settings.disconnect(_sig_blur_strength);
                _sig_blur_strength = 0;
            }
            if (_sig_clock != 0) {
                GLib.SignalHandler.disconnect(SharedClock.get_default(), _sig_clock);
                _sig_clock = 0;
            }
            if (_refresh_timeout_id != 0) {
                GLib.Source.remove(_refresh_timeout_id);
                _refresh_timeout_id = 0;
            }
            if (_slide_timer_id != 0) {
                GLib.Source.remove(_slide_timer_id);
                _slide_timer_id = 0;
            }
            if (_fade_timer_id != 0) {
                GLib.Source.remove(_fade_timer_id);
                _fade_timer_id = 0;
            }
            if (_leave_timeout_id != 0) {
                GLib.Source.remove(_leave_timeout_id);
                _leave_timeout_id = 0;
            }
            if (_reveal_barrier != null) {
                _reveal_barrier.destroy();
                _reveal_barrier = null;
            }
        }

        protected override void dispose() {
            teardown();
            base.dispose();
        }

        private bool app_has_window_on_monitor(string app_id) {
            if (gdk_monitor == null) return true;
            foreach (var win in app_system.get_windows()) {
                if (win.app_id == app_id) {
                    var wmon = Singularity.wayland_get_window_monitor(win.handle);
                    if (wmon == gdk_monitor) return true;
                }
            }
            return false;
        }

        // For the primary dock in multi-monitor mode: returns true if app has
        // at least one window NOT on a known secondary dock monitor.

        private bool app_visible_on_primary(string app_id, Gee.List<Gdk.Monitor> secondary_monitors) {
            if (scrolling_tiling_active() || secondary_monitors.is_empty)
                return true;
            foreach (var win in app_system.get_windows()) {
                if (win.app_id != app_id) continue;
                var wmon = Singularity.wayland_get_window_monitor(win.handle);
                if (wmon == null) return true; // unknown, show on primary
                bool is_on_secondary = false;
                foreach (var smon in secondary_monitors) {
                    if (smon == wmon) { is_on_secondary = true; break; }
                }
                if (!is_on_secondary) return true;
            }
            return false;
        }

        private static Gdk.Monitor? find_shell_monitor() {
            return Singularity.Panel.find_primary_monitor();
        }

        private void add_input_bounds(Cairo.Region region, Widget widget) {
            Graphene.Rect bounds;
            if (!widget.compute_bounds(this, out bounds)) return;
            if (bounds.size.width < 1 || bounds.size.height < 1) return;
            region.union_rectangle(Cairo.RectangleInt() {
                x = (int)Math.floor(bounds.origin.x),
                y = (int)Math.floor(bounds.origin.y),
                width = (int)Math.ceil(bounds.size.width),
                height = (int)Math.ceil(bounds.size.height)
            });
        }

        private void update_input_region() {
            var surface = get_surface();
            if (surface == null || get_width() < 1 || get_height() < 1) return;

            var region = new Cairo.Region();
            if (_hidden) {
                var edge = _dock_edge();
                int strip = int.min(4, int.min(get_width(), get_height()));
                if (edge == Sit.LayerShell.Edge.BOTTOM) {
                    region.union_rectangle(Cairo.RectangleInt() {
                        x = 0, y = get_height() - strip, width = get_width(), height = strip
                    });
                } else if (edge == Sit.LayerShell.Edge.LEFT) {
                    region.union_rectangle(Cairo.RectangleInt() {
                        x = 0, y = 0, width = strip, height = get_height()
                    });
                } else {
                    region.union_rectangle(Cairo.RectangleInt() {
                        x = get_width() - strip, y = 0, width = strip, height = get_height()
                    });
                }
                surface.set_input_region(region);
                return;
            }
            if (dock_style == "panel") {
                region.union_rectangle(Cairo.RectangleInt() {
                    x = 0, y = 0, width = get_width(), height = get_height()
                });
            } else {
                if (_settings.get_boolean("bar-layout-edit-mode")) {
                    add_input_bounds(region, start_viewport);
                    add_input_bounds(region, center_viewport);
                    add_input_bounds(region, end_viewport);
                } else {
                    foreach (Sit.Widget widget in layout_items.values) {
                        if (widget.visible) add_input_bounds(region, widget);
                    }
                }
            }
            surface.set_input_region(region);
        }

        // Override size_allocate to set exclusive zone = height - shadow margin,
        // so windows snap to the visual dock top, not the shadow's bottom edge.
        private const int SHADOW_BOTTOM_PX = 4;

        public override void size_allocate(int width, int height, int baseline) {
            base.size_allocate(width, height, baseline);

            string pos = _settings.get_string("dock-position");
            int dimension = (pos == "left" || pos == "right") ? width : height;

            if (dimension > 10) {
                if (_last_dimension != dimension) {
                    _last_dimension = dimension;
                    update_autohide_state();
                }
            }

            update_dock_reservation();
            update_input_region();
            update_background_effect();
        }

        private Widget create_corner_hint(string corner_class) {
            var overlay = new Overlay();
            overlay.add_css_class("corner-hint");
            overlay.add_css_class(corner_class);

            var glow = new Box(Orientation.HORIZONTAL, 0);
            glow.add_css_class("corner-hint-glow");
            overlay.set_child(glow);

            var badge = new Box(Orientation.HORIZONTAL, 0);
            badge.add_css_class("corner-hint-badge");
            badge.halign = corner_class.has_suffix("br") ? Align.END : Align.START;
            badge.valign = Align.END;
            badge.margin_bottom = 12;
            if (badge.halign == Align.START) badge.margin_start = 12;
            else badge.margin_end = 12;
            badge.homogeneous = true;
            var icon = new Image.from_icon_name("view-app-grid-symbolic");
            icon.pixel_size = 18;
            icon.halign = Align.CENTER;
            icon.valign = Align.CENTER;
            badge.append(icon);
            overlay.add_overlay(badge);
            overlay.set_data<Image>("corner-icon", icon);
            return overlay;
        }

        private static string icon_for_corner_action(string? action) {
            switch (action) {
                case "workspaces": return "dev.sinty.workspaces-symbolic";
                case "overview":   return "view-app-grid-symbolic";
                case "settings":   return "emblem-system-symbolic";
                default:           return "go-next-symbolic";
            }
        }

        public void set_corner_active(int corner, bool active, string? action = null) {
            Widget? w = null;
            if (corner == 2) w = _corner_bl;
            else if (corner == 3) w = _corner_br;
            if (w == null) return;
            var icon = w.get_data<Image>("corner-icon");
            if (icon != null && action != null) icon.icon_name = icon_for_corner_action(action);
            if (active) w.add_css_class("visible");
            else w.remove_css_class("visible");
        }

        // Snapshot a widget into a paintable for use as a DnD drag icon.
        private Gdk.Paintable? snapshot_paintable(Sit.Widget w) {
            int width = w.get_width();
            int height = w.get_height();
            if (width <= 0 || height <= 0) return null;
            var snapshot = new Sit.Snapshot();
            w.snapshot(snapshot);
            var node = snapshot.to_node();
            if (node == null) return null;
            return new DockSnapshotPaintable(node, width, height);
        }
    }

    // Paintable that renders a captured render node - drag icon for dock items.
    private class DockSnapshotPaintable : Object, Gdk.Paintable {
        private Gsk.RenderNode node;
        private int w;
        private int h;
        public DockSnapshotPaintable(Gsk.RenderNode node, int w, int h) {
            this.node = node; this.w = w; this.h = h;
        }
        public void snapshot(Gdk.Snapshot snap, double width, double height) {
            ((Sit.Snapshot) snap).append_node(node);
        }
        public Gdk.PaintableFlags get_flags() { return 0; }
        public int get_intrinsic_width()  { return w; }
        public int get_intrinsic_height() { return h; }
    }
}
