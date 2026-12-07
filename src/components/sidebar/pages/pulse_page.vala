using Gtk;
using Singularity.Widgets;

namespace Singularity.SidebarPages {

    public class PulsePage : SettingsPage {
        public const string PAGE = "pulse";
        public const string ARTWORK = "singularity-pulse";

        private SettingsView view;
        private PreferencesGroup gestures_group;
        private ulong store_handler = 0;

        public static ActionRow entry_row(SettingsView view) {
            var service = PulseService.get_default();
            var row = new ActionRow(_("Pulse Gestures"), status(service), "input-touchpad-symbolic");
            row.activatable = true;
            row.add_suffix(NotificationSettingsPage.chevron());
            row.activated.connect(() => view.navigate_to(PAGE));
            var settings = service.get_settings();
            if (settings != null) {
                ulong h = settings.changed["enabled"].connect(() => row.subtitle = status(service));
                row.destroy.connect(() => settings.disconnect(h));
            }
            return row;
        }

        private static string status(PulseService service) {
            var settings = service.get_settings();
            if (settings == null || !settings.get_boolean("enabled")) return _("Off");
            return _("On, hold Super and draw on the touchpad");
        }

        public PulsePage(SettingsView view) {
            base(_("Pulse Gestures"));
            this.view = view;
            back_btn.visible = true;
            back_clicked.connect(() => view.navigate_to("keyboard"));
            var service = PulseService.get_default();
            var settings = service.get_settings();

            if (settings == null) {
                var missing = new StatusPage();
                missing.icon_name = ARTWORK;
                missing.title = _("Pulse Gestures Unavailable");
                missing.description = _("The Pulse settings schema is not installed on this system.");
                add_widget(missing);
                return;
            }

            var general = new PreferencesGroup(_("Drawing"),
                _("Hold Super and draw on the touchpad. When the drawing matches one of your gestures, its action appears under it: lift your finger to run it. Scribble back and forth to cancel."));
            var enabled = new SwitchRow(_("Draw Gestures"), _("Super and the touchpad draw instead of moving the pointer"));
            settings.bind("enabled", enabled.switch_btn, "active", SettingsBindFlags.DEFAULT);
            general.add_row(enabled);
            var mouse = new SwitchRow(_("Draw With the Mouse"), _("Hold Super and the left button to draw instead of moving the window under the pointer"));
            settings.bind("mouse", mouse.switch_btn, "active", SettingsBindFlags.DEFAULT);
            general.add_row(mouse);
            general.add_row(tolerance_row(settings));
            if (!service.supported) {
                var limited = new ActionRow(_("Not Available in This Session"),
                    _("The compositor does not hand drawings to the desktop, so gestures can be recorded here but not used."),
                    "dialog-warning-symbolic");
                general.add_row(limited);
            }
            add_group(general);

            gestures_group = new PreferencesGroup(_("Gestures"));
            var add_btn = new Button.with_label(_("New Gesture"));
            add_btn.add_css_class("pill");
            add_btn.valign = Align.CENTER;
            add_btn.clicked.connect(() => view.open_subpage(new PulseGesturePage(view, null), PulseGesturePage.PAGE));
            gestures_group.add_header_suffix(add_btn);
            add_group(gestures_group);
            refresh();
            store_handler = service.store.changed.connect(refresh);
            destroy.connect(() => {
                if (store_handler != 0) service.store.disconnect(store_handler);
                store_handler = 0;
            });
        }

        private PreferencesRow tolerance_row(GLib.Settings settings) {
            var row = new PreferencesRow();
            var box = new Box(Orientation.VERTICAL, 8);
            box.margin_top = 12;
            box.margin_bottom = 12;
            box.margin_start = 12;
            box.margin_end = 12;
            var title = new Label(_("Tolerance"));
            title.add_css_class("title");
            title.halign = Align.START;
            box.append(title);
            var scale = new Scale.with_range(Orientation.HORIZONTAL, 0.0, 1.0, 0.05);
            scale.draw_value = false;
            scale.hexpand = true;
            scale.add_mark(0.0, PositionType.BOTTOM, _("Precise"));
            scale.add_mark(1.0, PositionType.BOTTOM, _("Relaxed"));
            scale.set_value(settings.get_double("tolerance"));
            scale.value_changed.connect(() => settings.set_double("tolerance", scale.get_value()));
            box.append(scale);
            var hint = new Label(_("How closely a drawing must follow the recorded gesture to run it"));
            hint.add_css_class("dim-label");
            hint.wrap = true;
            hint.xalign = 0;
            box.append(hint);
            row.set_child(box);
            return row;
        }

        private void refresh() {
            gestures_group.clear();
            var store = PulseService.get_default().store;
            if (store.gestures.size == 0) {
                var empty = new ActionRow(_("No Gestures Yet"),
                    _("Choose New Gesture, pick what it does and draw it"), null);
                empty.activatable = false;
                empty.sensitive = false;
                gestures_group.add_row(empty);
                return;
            }
            foreach (var gesture in store.gestures) {
                var row = new ActionRow(gesture.name, PulseService.action_title(gesture),
                    PulseGesturePage.kind_icon(gesture.action_kind));
                row.activatable = true;
                row.add_suffix(NotificationSettingsPage.chevron());
                string id = gesture.id;
                row.activated.connect(() => {
                    var current = PulseService.get_default().store.find(id);
                    if (current != null) view.open_subpage(new PulseGesturePage(view, current), PulseGesturePage.PAGE);
                });
                gestures_group.add_row(row);
            }
        }
    }

    public class PulseGesturePage : SettingsPage {
        public const string PAGE = "pulse-gesture";

        private SettingsView view;
        private Pulse.Gesture? gesture;
        private Pulse.Stroke drawing;
        private Pulse.TrailView trail;
        private Label pad_hint;
        private EntryRow name_row;
        private SelectionRow kind_row;
        private SearchableExpanderRow target_row;
        private Button save_btn;
        private string kind = PulseService.KIND_APP;
        private string target = "";
        private string target_label = "";
        private bool drawn = false;
        private ulong recorded_handler = 0;
        private ulong began_handler = 0;
        private Pulse.Point[] pad_points = {};

        private static string[] kinds() {
            return { PulseService.KIND_APP, PulseService.KIND_SHORTCUT, PulseService.KIND_MODE };
        }

        private static string kind_title(string kind) {
            switch (kind) {
                case PulseService.KIND_SHORTCUT: return _("Shortcut");
                case PulseService.KIND_MODE: return _("Profile");
            }
            return _("App");
        }

        public static string kind_icon(string kind) {
            switch (kind) {
                case PulseService.KIND_SHORTCUT: return "input-keyboard-symbolic";
                case PulseService.KIND_MODE: return "focus-custom-symbolic";
            }
            return "view-app-grid-symbolic";
        }

        public PulseGesturePage(SettingsView view, Pulse.Gesture? gesture) {
            base(gesture != null ? gesture.name : _("New Gesture"));
            this.view = view;
            this.gesture = gesture;
            back_btn.visible = true;
            back_clicked.connect(() => view.navigate_to(PulsePage.PAGE));
            var service = PulseService.get_default();
            drawing = new Pulse.Stroke(service.recognizer);
            drawing.detect_scribble = false;

            if (gesture != null) {
                kind = gesture.action_kind;
                target = gesture.action_target;
                target_label = gesture.action_label;
            }

            add_group(build_pad(gesture != null));
            add_group(build_details());

            if (gesture != null) {
                var manage = new PreferencesGroup(_("Remove"));
                var remove = new ConfirmRow(_("Delete Gesture"), _("The drawing and its action are removed"), "user-trash-symbolic");
                remove.confirm_label = _("Delete");
                string id = gesture.id;
                remove.confirmed.connect(() => {
                    PulseService.get_default().store.remove(id);
                    view.navigate_to(PulsePage.PAGE);
                });
                manage.add_row(remove);
                add_group(manage);
            }

            map.connect(() => {
                service.start_recording();
                if (recorded_handler == 0) recorded_handler = service.recorded.connect(on_recorded);
                if (began_handler == 0) began_handler = service.stroke_began.connect(() => {
                    trail.stroke = service.stroke;
                    pad_hint.visible = false;
                });
            });
            unmap.connect(stop_recording);
            destroy.connect(stop_recording);
            update_save();
        }

        private void stop_recording() {
            var service = PulseService.get_default();
            if (began_handler != 0) {
                service.disconnect(began_handler);
                began_handler = 0;
            }
            if (recorded_handler != 0) {
                service.disconnect(recorded_handler);
                recorded_handler = 0;
                service.stop_recording();
            }
        }

        private PreferencesGroup build_pad(bool editing) {
            var group = new PreferencesGroup(_("Drawing"),
                editing ? _("Draw again to replace the recorded shape, or leave it as it is.") : null);
            var row = new PreferencesRow();
            row.activatable = false;
            var box = new Box(Orientation.VERTICAL, 8);
            box.margin_top = 12;
            box.margin_bottom = 12;
            box.margin_start = 12;
            box.margin_end = 12;
            var pad = new Overlay();
            pad.add_css_class("pulse-record-pad");
            pad.height_request = 240;
            pad.hexpand = true;
            trail = new Pulse.TrailView();
            trail.stroke = drawing;
            pad.set_child(trail);
            pad_hint = new Label(_("Hold Super and draw on the touchpad, or drag here"));
            pad_hint.add_css_class("dim-label");
            pad_hint.wrap = true;
            pad_hint.justify = Justification.CENTER;
            pad_hint.halign = Align.CENTER;
            pad_hint.valign = Align.CENTER;
            pad_hint.can_target = false;
            pad.add_overlay(pad_hint);
            var drag = new GestureDrag();
            drag.drag_begin.connect((x, y) => {
                drag.set_state(EventSequenceState.CLAIMED);
                trail.stroke = drawing;
                drawing.begin();
                pad_hint.visible = false;
            });
            drag.drag_update.connect((dx, dy) => drawing.move_to(dx, dy));
            drag.drag_end.connect(() => accept(drawing.get_points()));
            pad.add_controller(drag);
            box.append(pad);
            if (gesture != null && gesture.samples.size > 0) show_sample(gesture.samples[0].points);
            row.set_child(box);
            group.add_row(row);
            return group;
        }

        private void show_sample(Pulse.Point[] points) {
            drawing.begin();
            foreach (var p in points) drawing.move_to(p.x * 160.0, p.y * 160.0);
            drawing.finish();
            pad_hint.visible = false;
        }

        private void on_recorded(Pulse.Point[] points) {
            trail.stroke = drawing;
            drawing.begin();
            foreach (var p in points) drawing.move_to(p.x, p.y);
            accept(points);
        }

        private void accept(Pulse.Point[] points) {
            drawing.finish();
            if (Pulse.Recognizer.normalize(points) == null) {
                drawing.reset();
                pad_hint.label = _("Too short, draw a larger shape");
                pad_hint.visible = true;
                drawn = false;
                update_save();
                return;
            }
            pad_points = points;
            drawn = true;
            pad_hint.visible = false;
            update_save();
        }

        private PreferencesGroup build_details() {
            var group = new PreferencesGroup(_("Gesture"));
            name_row = new EntryRow(_("Name"));
            name_row.text = gesture != null ? gesture.name : "";
            name_row.entry_changed.connect(update_save);
            group.add_row(name_row);

            string[] titles = {};
            foreach (var k in kinds()) titles += kind_title(k);
            kind_row = new SelectionRow(_("Action"), titles, kind_title(kind));
            kind_row.selected.connect((item) => {
                foreach (var k in kinds()) {
                    if (kind_title(k) == item && k != kind) {
                        kind = k;
                        target = "";
                        target_label = "";
                        target_row.subtitle = _("Choose one");
                        populate(target_row.search_entry.text);
                        update_save();
                    }
                }
            });
            group.add_row(kind_row);

            target_row = new SearchableExpanderRow(_("Runs"), target_label != "" ? target_label : _("Choose one"), "system-run-symbolic");
            target_row.search_entry.search_changed.connect((entry) => populate(entry.text));
            target_row.notify["expanded"].connect(() => {
                if (target_row.expanded) populate(target_row.search_entry.text);
            });
            group.add_row(target_row);

            save_btn = new Button.with_label(gesture != null ? _("Save Changes") : _("Save Gesture"));
            save_btn.add_css_class("pill");
            save_btn.add_css_class("suggested-action");
            save_btn.valign = Align.CENTER;
            save_btn.clicked.connect(save);
            group.add_header_suffix(save_btn);
            return group;
        }

        private void update_save() {
            if (save_btn == null || name_row == null) return;
            bool has_shape = drawn || gesture != null;
            save_btn.sensitive = has_shape && name_row.text.strip() != "" && target != "";
        }

        private void choose(string id, string label) {
            target = id;
            target_label = label;
            target_row.subtitle = label;
            target_row.expanded = false;
            if (name_row.text.strip() == "") name_row.text = label;
            update_save();
        }

        private void clear_targets() {
            var list = target_row.list_box;
            Widget? child = list.get_first_child();
            while (child != null) {
                list.remove(child);
                child = list.get_first_child();
            }
        }

        private void add_target(string id, string title, string label, Icon? icon, string? icon_name) {
            var item = new ActionRow(title, null, icon_name);
            item.activatable = true;
            if (icon != null) {
                var img = new Image.from_gicon(icon);
                img.pixel_size = 24;
                img.margin_end = 12;
                item.add_prefix(img);
            }
            if (id == target) item.add_suffix(new Image.from_icon_name("object-select-symbolic"));
            item.activated.connect(() => choose(id, label));
            target_row.list_box.append(item);
        }

        private void populate(string query) {
            clear_targets();
            string q = query.strip().down();
            switch (kind) {
                case PulseService.KIND_SHORTCUT:
                    foreach (var sc in SystemMonitor.get_default().shortcuts.shortcuts) {
                        if (q != "" && !sc.name.down().contains(q)) continue;
                        add_target(sc.action_name, sc.name, sc.name, null, null);
                    }
                    break;
                case PulseService.KIND_MODE:
                    populate_profiles.begin(q);
                    break;
                default:
                    var apps = new Gee.ArrayList<DesktopAppInfo>();
                    foreach (var ai in AppInfo.get_all()) {
                        var dai = ai as DesktopAppInfo;
                        if (dai == null || !dai.should_show() || dai.get_id() == null) continue;
                        if (q != "" && !dai.get_display_name().down().contains(q)) continue;
                        apps.add(dai);
                    }
                    apps.sort((a, b) => GLib.strcmp(a.get_display_name().down(), b.get_display_name().down()));
                    foreach (var dai in apps) {
                        add_target(dai.get_id(), dai.get_display_name(),
                            _("Open %s").printf(dai.get_display_name()), dai.get_icon(), null);
                    }
                    break;
            }
        }

        private async void populate_profiles(string q) {
            Singularity.Profiles.ProfileSet profile_set;
            try {
                profile_set = yield Singularity.Profiles.Client.get_default().load();
            } catch (Error e) {
                var none = new ActionRow(_("Profiles Unavailable"), e.message, null);
                none.activatable = false;
                target_row.list_box.append(none);
                return;
            }
            if (kind != PulseService.KIND_MODE) return;
            clear_targets();
            foreach (var p in profile_set.profiles) {
                if (q != "" && !p.name.down().contains(q)) continue;
                add_target(p.id, p.name, _("Turn On %s").printf(p.name), null, p.icon_name);
            }
        }

        private void save() {
            var store = PulseService.get_default().store;
            string name = name_row.text.strip();
            if (gesture == null) {
                if (store.add(name, kind, target, target_label, pad_points) == null) return;
            } else {
                store.rename(gesture.id, name);
                store.set_action(gesture.id, kind, target, target_label);
                if (drawn) store.replace_samples(gesture.id, pad_points);
            }
            view.navigate_to(PulsePage.PAGE);
        }
    }
}
