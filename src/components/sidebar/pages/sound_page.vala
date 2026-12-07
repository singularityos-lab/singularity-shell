using Sit;
using Singularity.Widgets;

namespace Singularity {

    public class SoundPage : SettingsPage {

        public SoundPage(SettingsView view) {
            base(_("Sound"));
            back_clicked.connect(() => {
                view.go_home();
            });
            var audio = SystemMonitor.get_default().audio;
            var out_group = new PreferencesGroup(_("Output"));
            var vol_row = new PreferencesRow();
            var vol_box = new Box(Orientation.HORIZONTAL, 12);
            vol_box.margin_top = 12;
            vol_box.margin_bottom = 12;
            vol_box.margin_start = 12;
            vol_box.margin_end = 12;
            var vol_icon = new Image.from_icon_name("audio-volume-high-symbolic");
            var vol_scale = new Scale.with_range(Orientation.HORIZONTAL, 0, audio.max_volume, 1);
            vol_scale.draw_value = false;
            if (audio.max_volume > 100) vol_scale.add_mark(100, PositionType.BOTTOM, null);
            audio.notify["max-volume"].connect(() => {
                vol_scale.set_range(0, audio.max_volume);
                vol_scale.clear_marks();
                if (audio.max_volume > 100) vol_scale.add_mark(100, PositionType.BOTTOM, null);
            });
            vol_scale.value_pos = PositionType.RIGHT;
            vol_scale.hexpand = true;
            vol_scale.set_value(audio.volume);
            vol_scale.value_changed.connect(() => {
                audio.update_volume(vol_scale.get_value());
            });
            audio.state_changed.connect(() => {
                if (vol_scale.get_value() != audio.volume)
                    vol_scale.set_value(audio.volume);
            });
            vol_box.append(vol_icon);
            vol_box.append(vol_scale);
            vol_box.append(value_label(vol_scale));
            vol_row.set_child(vol_box);
            out_group.add_row(vol_row);
            out_group.add_row(new HearingRiskRow(audio));
            var eq_row = EqualizerPage.entry_row(view);
            out_group.add_row(eq_row);
            EqualizerPage.register_search(this, view, eq_row);
            var output_device_rows = new List<Widget>();
            update_audio_devices_list(out_group, ref output_device_rows, audio);
            audio.devices_changed.connect(() => {
                update_audio_devices_list(out_group, ref output_device_rows, audio);
            });
            var eq_manager = EqualizerManager.get_default();
            ulong eq_handler = eq_manager.changed.connect(() => {
                update_audio_devices_list(out_group, ref output_device_rows, audio);
            });
            destroy.connect(() => eq_manager.disconnect(eq_handler));
            add_group(out_group);
            var in_group = new PreferencesGroup(_("Input"));
            var in_vol_row = new PreferencesRow();
            var in_vol_box = new Box(Orientation.HORIZONTAL, 12);
            in_vol_box.margin_top = 12;
            in_vol_box.margin_bottom = 12;
            in_vol_box.margin_start = 12;
            in_vol_box.margin_end = 12;
            var in_vol_icon = new Image.from_icon_name("audio-input-microphone-symbolic");
            var in_vol_scale = new Scale.with_range(Orientation.HORIZONTAL, 0, 100, 1);
            in_vol_scale.draw_value = false;
            in_vol_scale.value_pos = PositionType.RIGHT;
            in_vol_scale.hexpand = true;
            in_vol_scale.set_value(audio.input_volume);
            in_vol_scale.value_changed.connect(() => {
                audio.update_input_volume(in_vol_scale.get_value());
            });
            audio.state_changed.connect(() => {
                if (in_vol_scale.get_value() != audio.input_volume)
                    in_vol_scale.set_value(audio.input_volume);
            });
            in_vol_box.append(in_vol_icon);
            in_vol_box.append(in_vol_scale);
            in_vol_box.append(value_label(in_vol_scale));
            in_vol_row.set_child(in_vol_box);
            in_group.add_row(in_vol_row);
            var input_device_rows = new List<Widget>();
            update_input_devices_list(in_group, ref input_device_rows, audio);
            audio.devices_changed.connect(() => {
                update_input_devices_list(in_group, ref input_device_rows, audio);
            });
            add_group(in_group);
            var app_group = new PreferencesGroup(_("Applications"));
            var app_rows = new List<Widget>();
            update_app_list(app_group, ref app_rows, audio);
            audio.mixer_changed.connect(() => {
                update_app_list(app_group, ref app_rows, audio);
            });
            add_group(app_group);

            var media_group = new PreferencesGroup(_("Media"));
            var media_settings = new GLib.Settings("dev.sinty.desktop");
            var exclusive_row = new SwitchRow(_("One Player at a Time"),
                _("Pause other media when something starts playing"),
                media_settings.get_boolean("media-exclusive-playback"));
            media_settings.bind("media-exclusive-playback", exclusive_row.switch_btn, "active", SettingsBindFlags.DEFAULT);
            media_group.add_row(exclusive_row);
            var mixer = AppAudio.get_default();
            var duck_row = new SwitchRow(_("Lower Other Sounds During Calls"),
                _("Music and videos get quieter during calls and voice messages"), mixer.duck_for_voice);
            duck_row.switch_btn.notify["active"].connect(() => mixer.duck_for_voice = duck_row.switch_btn.active);
            media_group.add_row(duck_row);
            add_group(media_group);

            var recent_group = new PreferencesGroup(_("Recent Sounds"),
                _("Apps that played sound in the last days, newest first."));
            var recent_rows = new List<Widget>();
            update_recent(recent_group, ref recent_rows, mixer);
            ulong history_handler = mixer.history_changed.connect(() => update_recent(recent_group, ref recent_rows, mixer));
            destroy.connect(() => mixer.disconnect(history_handler));
            add_group(recent_group);
        }

        private void update_recent(PreferencesGroup group, ref List<Widget> rows, AppAudio mixer) {
            foreach (var row in rows) group.remove_row(row);
            rows = new List<Widget>();
            var events = mixer.history();
            if (events.size == 0) {
                var empty = new ActionRow(_("Nothing Played Yet"), null, "audio-volume-muted-symbolic");
                group.add_row(empty);
                rows.append(empty);
                return;
            }
            int shown = 0;
            foreach (var e in events) {
                if (shown++ >= 12) break;
                var row = new ActionRow(e.name != "" ? e.name : e.key, recent_detail(e));
                var icon = new Image();
                icon.pixel_size = 20;
                load_notification_icon(icon, e.icon_name, e.name);
                row.add_prefix(icon);
                group.add_row(row);
                rows.append(row);
            }
            if (events.size > 0) {
                var clear = new ActionRow(_("Clear History"), null, "edit-clear-all-symbolic");
                clear.activatable = true;
                clear.activated.connect(() => mixer.clear_history());
                group.add_row(clear);
                rows.append(clear);
            }
        }

        private static string recent_detail(AppAudioEvent e) {
            var when = new DateTime.from_unix_local(e.started);
            var today = new DateTime.now_local();
            string day = when.get_day_of_year() == today.get_day_of_year() && when.get_year() == today.get_year()
                ? when.format("%H:%M") : when.format("%e %b, %H:%M").strip();
            int64 minutes = e.seconds / 60;
            string length = minutes >= 1 ? ngettext("%d minute", "%d minutes", (ulong) minutes).printf((int) minutes)
                : ngettext("%d second", "%d seconds", (ulong) e.seconds).printf((int) e.seconds);
            return _("%s, for %s").printf(day, length);
        }

        private static Label value_label(Scale scale) {
            var label = new Label("%.0f".printf(scale.get_value()));
            label.width_chars = 4;
            label.xalign = 1;
            label.add_css_class("numeric");
            scale.value_changed.connect(() => label.label = "%.0f".printf(scale.get_value()));
            return label;
        }

        private void update_audio_devices_list(PreferencesGroup group, ref List<Widget> rows, AudioManager audio) {
            foreach (var row in rows) {
                group.remove_row(row);
            }
            rows = new List<Widget>();
            unowned var all_sinks = audio.sinks;
            var equalizer = EqualizerManager.get_default();
            var sinks = new List<AudioManager.AudioDevice?>();
            foreach (var s in all_sinks) {
                if (!equalizer.is_virtual(s.name)) sinks.append(s);
            }
            string routed = equalizer.routed_default();
            if (sinks.length() == 0) {
                var lbl_row = new PreferencesRow();
                var lbl = new Label(_("No output devices found"));
                lbl.add_css_class("dim-label");
                lbl.margin_top = 12;
                lbl.margin_bottom = 12;
                lbl_row.set_child(lbl);
                group.add_row(lbl_row);
                rows.append(lbl_row);
                return;
            }
            foreach (var sink in sinks) {
                bool is_default = (sink.index == audio.default_sink_index) || (routed != "" && sink.name == routed);
                string? detail = equalizer.is_equalizing(sink.name) ? _("Equalizer on") : null;
                var row = new ActionRow(sink.description, detail, "audio-card-symbolic");
                row.activatable = true;
                if (is_default) {
                    row.add_suffix(new Image.from_icon_name("object-select-symbolic"));
                    row.add_css_class("selected");
                }
                var gesture = new GestureClick();
                gesture.released.connect(() => {
                    if (!is_default) {
                        audio.set_default_sink(sink.name);
                    }
                });
                row.add_controller(gesture);
                group.add_row(row);
                rows.append(row);
            }
        }

        private void update_input_devices_list(PreferencesGroup group, ref List<Widget> rows, AudioManager audio) {
            foreach (var row in rows) {
                group.remove_row(row);
            }
            rows = new List<Widget>();
            unowned var sources = audio.sources;
            if (sources.length() == 0) {
                var lbl_row = new PreferencesRow();
                var lbl = new Label(_("No input devices found"));
                lbl.add_css_class("dim-label");
                lbl.margin_top = 12;
                lbl.margin_bottom = 12;
                lbl_row.set_child(lbl);
                group.add_row(lbl_row);
                rows.append(lbl_row);
                return;
            }
            foreach (var source in sources) {
                bool is_default = (source.index == audio.default_source_index);
                var row = new ActionRow(source.description, null, "audio-input-microphone-symbolic");
                row.activatable = true;
                if (is_default) {
                    row.add_suffix(new Image.from_icon_name("object-select-symbolic"));
                }
                var gesture = new GestureClick();
                gesture.released.connect(() => {
                    if (!is_default) {
                        audio.set_default_source(source.name);
                    }
                });
                row.add_controller(gesture);
                group.add_row(row);
                rows.append(row);
            }
        }

        private string app_list_key = "";

        private Popover app_options(AudioManager audio, AppAudio mixer, uint32 idx, Scale volume) {
            var pop = new Popover();
            var box = new Box(Orientation.VERTICAL, 6);
            box.margin_top = 10;
            box.margin_bottom = 10;
            box.margin_start = 10;
            box.margin_end = 10;
            box.width_request = 260;

            var out_title = new Label(_("Play On"));
            out_title.add_css_class("heading");
            out_title.halign = Align.START;
            box.append(out_title);
            string current = mixer.output_of(idx);
            var equalizer = EqualizerManager.get_default();
            foreach (var sink in audio.sinks) {
                if (equalizer.is_virtual(sink.name)) continue;
                string name = sink.name;
                var b = new Button();
                b.add_css_class("flat");
                var line = new Box(Orientation.HORIZONTAL, 8);
                var label = new Label(sink.description);
                label.halign = Align.START;
                label.hexpand = true;
                label.ellipsize = Pango.EllipsizeMode.END;
                line.append(label);
                var mark = new Image.from_icon_name("object-select-symbolic");
                mark.visible = name == current;
                line.append(mark);
                b.child = line;
                b.clicked.connect(() => {
                    mixer.set_output(idx, name);
                    pop.popdown();
                });
                box.append(b);
            }

            var cap_title = new Label(_("Maximum Volume"));
            cap_title.add_css_class("heading");
            cap_title.halign = Align.START;
            cap_title.margin_top = 8;
            box.append(cap_title);
            var cap_line = new Box(Orientation.HORIZONTAL, 8);
            var cap = new Scale.with_range(Orientation.HORIZONTAL, 5, 100, 5);
            cap.hexpand = true;
            cap.draw_value = false;
            cap.set_value(mixer.max_of(idx));
            cap_line.append(cap);
            cap_line.append(value_label(cap));
            box.append(cap_line);
            var hint = new Label(_("Kept for this app, also when it plays again or moves to another device."));
            hint.add_css_class("caption");
            hint.add_css_class("dim-label");
            hint.wrap = true;
            hint.xalign = 0;
            hint.max_width_chars = 30;
            box.append(hint);
            cap.value_changed.connect(() => {
                string key = audio.stream_key(idx);
                if (key == "") return;
                mixer.set_max(key, cap.get_value());
                volume.clear_marks();
                if (cap.get_value() < 100) volume.add_mark(cap.get_value(), PositionType.BOTTOM, null);
                if (volume.get_value() > cap.get_value()) volume.set_value(cap.get_value());
            });
            pop.child = box;
            return pop;
        }

        private void update_app_list(PreferencesGroup group, ref List<Widget> rows, AudioManager audio) {
            var key = new StringBuilder();
            foreach (var input in audio.sink_inputs) key.append_printf("%u:%s;", input.index, input.app_name);
            if (rows.length() > 0 && key.str == app_list_key) return;
            app_list_key = key.str;
            foreach (var row in rows) {
                group.remove_row(row);
            }
            rows = new List<Widget>();
            unowned var inputs = audio.sink_inputs;
            if (inputs.length() == 0) {
                var lbl_row = new PreferencesRow();
                var lbl = new Label(_("No applications playing audio"));
                lbl.add_css_class("dim-label");
                lbl.margin_top = 12;
                lbl.margin_bottom = 12;
                lbl_row.set_child(lbl);
                group.add_row(lbl_row);
                rows.append(lbl_row);
                return;
            }
            foreach (var input in inputs) {
                if (input.app_name.contains("speech-dispatcher") || input.app_name.contains("dummy")) {
                    continue;
                }
                var row = new PreferencesRow();
                var row_box = new Box(Orientation.HORIZONTAL, 12);
                row_box.margin_top = 10;
                row_box.margin_bottom = 10;
                row_box.margin_start = 12;
                row_box.margin_end = 12;

                var app_icon = new Image();
                app_icon.pixel_size = 20;
                app_icon.valign = Align.CENTER;
                load_notification_icon(app_icon, input.icon_name, input.app_name);

                var name_label = new Label(input.app_name);
                name_label.halign = Align.START;
                name_label.hexpand = true;
                name_label.ellipsize = Pango.EllipsizeMode.END;

                uint32 idx = input.index;
                var mixer = AppAudio.get_default();
                var scale = new Scale.with_range(Orientation.HORIZONTAL, 0, 100, 1);
                scale.set_size_request(150, -1);
                scale.draw_value = false;
                scale.set_value(input.volume);
                scale.valign = Align.CENTER;
                double cap = mixer.max_of(idx);
                if (cap < 100) scale.add_mark(cap, PositionType.BOTTOM, null);

                var options = new MenuButton();
                options.icon_name = "view-more-symbolic";
                options.valign = Align.CENTER;
                options.has_frame = false;
                options.tooltip_text = _("Output and Limit for %s").printf(input.app_name);
                options.popover = app_options(audio, mixer, idx, scale);

                row_box.append(app_icon);
                row_box.append(name_label);
                row_box.append(scale);
                row_box.append(options);
                row.set_child(row_box);

                scale.value_changed.connect(() => {
                    double limit = mixer.max_of(idx);
                    if (scale.get_value() > limit) {
                        scale.set_value(limit);
                        return;
                    }
                    mixer.set_volume(idx, scale.get_value());
                });
                group.add_row(row);
                rows.append(row);
            }
        }
    }
}
