using Sit;

namespace Singularity {

    public class RunDialog : Singularity.Shell.ShellDialog {
        private Entry entry;
        private TextView ai_text;
        private ScrolledWindow ai_text_scroll;
        private Label ai_placeholder;
        private Label action_prefix;
        private Label error_label;
        private Revealer suggestions_revealer;
        private ListBox suggestions_list;
        private Revealer preview_revealer;
        private Box preview_box;
        private SearchManager search_manager;
        private SearchSession? search_session = null;
        private Singularity.Animation.TimedAnimation? dialog_animation;
        private bool closing = false;
        private uint close_guard = 0;
        private GLib.Settings _desktop_settings = new GLib.Settings("dev.sinty.desktop");
        private bool action_mode = false;
        private bool ai_mode = false;
        private Box ai_controls;
        private bool ai_direct = false;
        private bool ai_compact = false;
        private Subprocess? ai_process = null;
        private bool input_locked = false;
        private string ai_conversation = "";
        private Spinner ai_spinner;
        private AgentOrb ai_orb;
        private uint ai_orb_rest = 0;
        private Singularity.Widgets.ChoiceButton ai_mode_select;
        private Singularity.Widgets.ChoiceButton ai_provider_select;
        private static string choice_text(Singularity.Widgets.ChoiceButton button) {
            var item = button.selected_item as StringObject;
            return item != null ? item.string : "";
        }

        private const string[] AI_PROVIDERS = { "local", "claude-code", "claude-api", "codex", "ollama" };
        private string ai_provider = "";
        private Box ai_cards;
        private HashTable<string, Widget> ai_card_keys = new HashTable<string, Widget>(str_hash, str_equal);
        private bool ai_mode_syncing = false;
        private const string[] AGENT_MODES = { "plan", "ask", "auto", "autopilot" };
        private Button ai_close;
        private Button ai_undo;
        private uint ai_last_change = 0;
        private Button ai_voice;
        private AgentVoice voice;
        private Label ai_answer;
        private Box ai_working;
        private Label ai_question;
        private Label ai_status;
        private string ai_status_text = "";
        private int64 ai_status_since = 0;
        private uint ai_status_tick = 0;
        private ScrolledWindow ai_scroll;
        private bool updating_text = false;
        private string active_query = "";

        private string[] _history = {};
        private int _history_pos = -1;

        private class PaletteAction {
            public string id;
            public string key;
            public string icon_name;
            public string title;
            public string subtitle;
            public bool developer_only;

            public PaletteAction(string id, string key, string icon_name,
                                 string title, string subtitle,
                                 bool developer_only = false) {
                this.id = id;
                this.key = key;
                this.icon_name = icon_name;
                this.title = title;
                this.subtitle = subtitle;
                this.developer_only = developer_only;
            }
        }

        private PaletteAction[] _actions;

        public RunDialog(Sit.Application app) {
            Object(
                application: app,
                anchor_top: true,
                anchor_bottom: true,
                anchor_left: true,
                anchor_right: true
            );
            add_css_class("run-dialog");
            var compact_css = new CssProvider();
            compact_css.load_from_string(
                "window.run-dialog.run-compact { background-color: transparent; }" +
                ".agent-card { padding: 12px; border-radius: 14px; background-color: alpha(currentColor, 0.06); }" +
                "button.agent-voice.live, button.agent-voice.live image { color: @accent_color; }");
            StyleContext.add_provider_for_display(Gdk.Display.get_default(), compact_css,
                STYLE_PROVIDER_PRIORITY_USER);
            search_manager = SearchManager.get_default();

            _actions = {
                new PaletteAction("customize", "e", "document-edit-symbolic",
                    _("Customize Panel and Dock"), _("Arrange desktop bar items directly on screen")),
                new PaletteAction("settings", "s", "preferences-system-symbolic",
                    _("Open Settings"), _("Open Singularity desktop settings")),
                new PaletteAction("lock", "l", "system-lock-screen-symbolic",
                    _("Lock Screen"), _("Lock this session")),
                new PaletteAction("workspaces", "w", "view-grid-symbolic",
                    _("Workspace Overview"), _("Show windows and workspaces")),
                new PaletteAction("launcher", "a", "view-app-grid-symbolic",
                    _("Application Launcher"), _("Browse installed applications")),
                new PaletteAction("terminal", "t", "utilities-terminal-symbolic",
                    _("Open Terminal"), _("Start the default terminal")),
                new PaletteAction("emoji", "m", "face-smile-symbolic",
                    _("Emoji Picker"), _("Insert an emoji or symbol")),
                new PaletteAction("screenshot", "p", "camera-photo-symbolic",
                    _("Take Screenshot"), _("Open the screenshot tool")),
                new PaletteAction("tiling", "i", "view-grid-symbolic",
                    _("Toggle Tiling"), _("Enable or disable automatic window tiling")),
                new PaletteAction("retile", "g", "view-refresh-symbolic",
                    _("Retile Windows"), _("Arrange the current windows again")),
                new PaletteAction("restart", "r", "system-reboot-symbolic",
                    _("Restart Shell"), _("Restart the desktop shell")),
                new PaletteAction("reload", "c", "view-refresh-symbolic",
                    _("Reload Compositor Configuration"), _("Regenerate and reload labwc settings"), true),
                new PaletteAction("nested", "n", "utilities-terminal-symbolic",
                    _("Start Nested Session"), _("Open a test desktop inside this session"), true)
            };

            entry = new Entry();
            entry.placeholder_text = _("Search apps or run a command...");
            entry.primary_icon_name = "system-search-symbolic";
            entry.primary_icon_activatable = false;
            entry.primary_icon_sensitive = false;
            entry.width_request = 450;
            entry.add_css_class("run-entry");
            entry.activate.connect(on_activate);
            entry.changed.connect(on_text_changed);

            ai_text = new TextView();
            ai_text.wrap_mode = WrapMode.WORD_CHAR;
            ai_text.accepts_tab = false;
            ai_text.left_margin = 40;
            ai_text.top_margin = 12;
            ai_text.bottom_margin = 12;
            ai_text.add_css_class("run-ai-text");
            ai_text.buffer.changed.connect(() => {
                sync_ai_placeholder();
                sync_ai_height();
                on_text_changed();
            });
            var ai_text_keys = new EventControllerKey();
            ai_text_keys.key_pressed.connect((keyval, keycode, state) => {
                if ((keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter)
                        && (state & Gdk.ModifierType.SHIFT_MASK) == 0) {
                    on_activate();
                    return true;
                }
                return on_entry_key_pressed(keyval, keycode, state);
            });
            ai_text.add_controller(ai_text_keys);
            ai_text_scroll = new ScrolledWindow();
            ai_text_scroll.hscrollbar_policy = PolicyType.NEVER;
            ai_text_scroll.vscrollbar_policy = PolicyType.NEVER;
            ai_text_scroll.propagate_natural_height = true;
            ai_text_scroll.max_content_height = 400;
            ai_text_scroll.width_request = 450;
            ai_text_scroll.add_css_class("run-ai-input");
            ai_text_scroll.set_child(ai_text);
            ai_text_scroll.vadjustment.changed.connect(pin_ai_scroll);
            ai_text.notify["scale-factor"].connect(sync_ai_height);
            var gtk_settings = Sit.Settings.get_default();
            if (gtk_settings != null) {
                gtk_settings.notify["gtk-font-name"].connect(sync_ai_height);
                gtk_settings.notify["gtk-xft-dpi"].connect(sync_ai_height);
            }
            ai_text_scroll.vadjustment.value_changed.connect(pin_ai_scroll);
            ai_text_scroll.visible = false;
            var input_box = new Box(Orientation.VERTICAL, 0);
            input_box.append(entry);
            input_box.append(ai_text_scroll);

            var entry_overlay = new Overlay();
            entry_overlay.halign = Align.START;
            entry_overlay.set_child(input_box);
            ai_placeholder = new Label(_("Ask Sinty AI"));
            ai_placeholder.add_css_class("run-ai-placeholder");
            ai_placeholder.halign = Align.START;
            ai_placeholder.valign = Align.CENTER;
            ai_placeholder.margin_start = 40;
            ai_placeholder.can_target = false;
            ai_placeholder.visible = false;
            entry_overlay.add_overlay(ai_placeholder);
            action_prefix = new Label("!");
            action_prefix.add_css_class("run-action-prefix");
            action_prefix.halign = Align.START;
            action_prefix.valign = Align.CENTER;
            action_prefix.margin_start = 13;
            action_prefix.can_target = false;
            action_prefix.visible = false;
            entry_overlay.add_overlay(action_prefix);
            ai_orb = new AgentOrb(16);
            ai_orb.halign = Align.START;
            ai_orb.valign = Align.CENTER;
            ai_orb.margin_start = 8;
            ai_orb.visible = false;
            entry_overlay.add_overlay(ai_orb);

            ai_controls = new Box(Orientation.HORIZONTAL, 6);
            ai_controls.halign = Align.END;
            ai_controls.valign = Align.CENTER;
            ai_controls.margin_end = 6;
            ai_voice = new Button.from_icon_name("audio-input-microphone-symbolic");
            ai_voice.add_css_class("flat");
            ai_voice.add_css_class("circular");
            ai_voice.add_css_class("agent-voice");
            ai_voice.tooltip_text = _("Talk to Sinty AI");
            ai_voice.visible = false;
            ai_voice.clicked.connect(on_voice_clicked);
            ai_controls.append(ai_voice);
            voice = new AgentVoice();
            voice.notify["preview"].connect(() => {
                if (!voice.listening) return;
                updating_text = true;
                set_input_text(voice.preview);
                updating_text = false;
            });
            voice.notify["listening"].connect(sync_voice);
            voice.notify["speaking"].connect(sync_voice);
            voice.notify["active"].connect(sync_voice);
            voice.heard.connect((text) => {
                updating_text = true;
                set_input_text(text);
                updating_text = false;
                ask_ai();
            });
            voice.failed.connect((message) => {
                error_label.label = message;
                error_label.visible = true;
                queue_resize();
            });
            ai_mode_select = new Singularity.Widgets.ChoiceButton.from_strings({
                _("Plan"), _("Ask First"), _("Automatic"), _("Autopilot")
            });
            ai_mode_select.icon_names = {
                "sinty-ai-plan-symbolic", "sinty-ai-ask-symbolic", "sinty-ai-automatic-symbolic", "sinty-ai-autopilot-symbolic"
            };
            ai_mode_select.descriptions = {
                _("Only reads and suggests"), _("Asks before lasting changes"),
                _("Asks only before what cannot be undone"), _("Finishes the task on its own")
            };
            ai_mode_select.icon_only = true;
            ai_mode_select.add_css_class("flat");
            ai_mode_select.add_css_class("circular");
            ai_mode_select.notify["selected"].connect(() => {
                ai_mode_select.tooltip_text = _("Mode: %s").printf(choice_text(ai_mode_select));
            });
            ai_mode_select.tooltip_text = _("Mode: %s").printf(choice_text(ai_mode_select));
            ai_mode_select.visible = false;
            ai_mode_select.notify["selected"].connect(() => {
                if (!ai_mode_syncing) set_agent_mode(ai_mode_select.selected);
            });
            ai_controls.append(ai_mode_select);
            ai_provider_select = new Singularity.Widgets.ChoiceButton.from_strings({
                _("This Computer"), _("Claude Code"), _("Claude API"), _("Codex"), _("Ollama Cloud")
            });
            ai_provider_select.icon_names = {
                "sinty-ai-computer-symbolic", "sinty-ai-claude-symbolic", "sinty-ai-anthropic-symbolic",
                "sinty-ai-openai-symbolic", "sinty-ai-ollama-symbolic"
            };
            ai_provider_select.icon_only = true;
            ai_provider_select.add_css_class("flat");
            ai_provider_select.add_css_class("circular");
            ai_provider_select.notify["selected"].connect(() => {
                ai_provider_select.tooltip_text = _("Answers: %s").printf(choice_text(ai_provider_select));
            });
            ai_provider_select.tooltip_text = _("Answers: %s").printf(choice_text(ai_provider_select));
            ai_provider_select.visible = false;
            ai_provider_select.notify["selected"].connect(() => {
                if (ai_mode_syncing) return;
                uint i = ai_provider_select.selected;
                if (i < AI_PROVIDERS.length) ai_provider = AI_PROVIDERS[i];
            });
            ai_controls.append(ai_provider_select);
            ai_spinner = new Spinner();
            ai_spinner.visible = false;
            ai_controls.append(ai_spinner);
            ai_undo = new Button.from_icon_name("edit-undo-symbolic");
            ai_undo.add_css_class("flat");
            ai_undo.add_css_class("circular");
            ai_undo.tooltip_text = _("Undo the last change made by Sinty AI (Ctrl+Z)");
            ai_undo.visible = false;
            ai_undo.clicked.connect(() => undo_agent_change.begin());
            ai_controls.append(ai_undo);
            ai_close = new Button.from_icon_name("window-close-symbolic");
            ai_close.add_css_class("flat");
            ai_close.add_css_class("circular");
            ai_close.tooltip_text = _("Close");
            ai_close.visible = false;
            ai_close.clicked.connect(close_dialog);
            ai_controls.append(ai_close);
            for (var child = ai_controls.get_first_child(); child != null; child = child.get_next_sibling()) {
                child.notify["visible"].connect(reserve_ai_space);
            }
            entry_overlay.add_overlay(ai_controls);
            content_box.append(entry_overlay);

            ai_question = new Label("");
            ai_question.xalign = 0;
            ai_question.ellipsize = Pango.EllipsizeMode.END;
            ai_question.wrap_mode = Pango.WrapMode.WORD_CHAR;
            ai_question.max_width_chars = 60;
            ai_question.set_cursor_from_name("pointer");
            var question_click = new GestureClick();
            question_click.released.connect(() => {
                bool expand = ai_question.ellipsize != Pango.EllipsizeMode.NONE;
                ai_question.ellipsize = expand ? Pango.EllipsizeMode.NONE : Pango.EllipsizeMode.END;
                ai_question.wrap = expand;
                queue_resize();
            });
            ai_question.add_controller(question_click);
            ai_status = new Label("");
            ai_status.xalign = 0;
            ai_status.ellipsize = Pango.EllipsizeMode.END;
            ai_status.max_width_chars = 60;
            ai_status.add_css_class("dim-label");
            ai_status.add_css_class("caption");
            ai_working = new Box(Orientation.VERTICAL, 2);
            ai_working.margin_start = 10;
            ai_working.margin_end = 10;
            ai_working.margin_bottom = 6;
            ai_working.append(ai_question);
            ai_working.append(ai_status);
            ai_working.visible = false;
            content_box.append(ai_working);

            error_label = new Label("");
            error_label.add_css_class("run-error");
            error_label.halign = Align.START;
            error_label.visible = false;
            error_label.wrap = true;
            error_label.xalign = 0;
            error_label.margin_start = 10;
            error_label.margin_end = 10;
            error_label.margin_bottom = 6;
            content_box.append(error_label);

            ai_answer = new Label("");
            ai_answer.wrap = true;
            ai_answer.wrap_mode = Pango.WrapMode.WORD_CHAR;
            ai_answer.selectable = true;
            ai_answer.xalign = 0;
            ai_answer.max_width_chars = 60;
            ai_answer.margin_start = 10;
            ai_answer.margin_end = 10;
            ai_answer.margin_top = 6;
            ai_answer.margin_bottom = 8;
            ai_scroll = new ScrolledWindow();
            ai_scroll.hscrollbar_policy = PolicyType.NEVER;
            ai_scroll.propagate_natural_height = true;
            ai_scroll.max_content_height = 560;
            ai_scroll.width_request = 450;
            ai_cards = new Box(Orientation.VERTICAL, 8);
            ai_cards.margin_start = 6;
            ai_cards.margin_end = 6;
            ai_cards.margin_top = 6;
            ai_cards.visible = false;
            var ai_body = new Box(Orientation.VERTICAL, 0);
            ai_body.append(ai_cards);
            ai_body.append(ai_answer);
            ai_scroll.child = ai_body;
            watch_agent_cards();
            ai_scroll.visible = false;
            content_box.append(ai_scroll);

            suggestions_revealer = new Revealer();
            suggestions_revealer.transition_type = RevealerTransitionType.SLIDE_DOWN;
            suggestions_revealer.transition_duration = 120;
            suggestions_list = new ListBox();
            suggestions_list.add_css_class("run-suggestions");
            suggestions_list.selection_mode = SelectionMode.SINGLE;
            suggestions_list.row_activated.connect(on_suggestion_activated);

            var suggestions_scroll = new ScrolledWindow();
            suggestions_scroll.hscrollbar_policy = PolicyType.NEVER;
            suggestions_scroll.vscrollbar_policy = PolicyType.AUTOMATIC;
            suggestions_scroll.propagate_natural_height = true;
            suggestions_scroll.max_content_height = 300;
            suggestions_scroll.width_request = 450;
            suggestions_scroll.set_child(suggestions_list);
            suggestions_revealer.child = suggestions_scroll;

            preview_revealer = new Revealer();
            preview_revealer.transition_type = RevealerTransitionType.SLIDE_LEFT;
            preview_revealer.transition_duration = 160;
            preview_box = new Box(Orientation.VERTICAL, 8);
            preview_box.add_css_class("run-preview");
            preview_box.width_request = 300;
            preview_box.visible = false;
            preview_revealer.set_child(preview_box);

            var result_area = new Box(Orientation.HORIZONTAL, 0);
            result_area.append(suggestions_revealer);
            result_area.append(preview_revealer);
            content_box.append(result_area);

            suggestions_list.row_selected.connect(update_preview);

            var entry_keys = new EventControllerKey();
            entry_keys.key_pressed.connect(on_entry_key_pressed);
            entry.add_controller(entry_keys);

            entry.add_controller(undo_controller());
            ai_text.add_controller(undo_controller());

            var list_keys = new EventControllerKey();
            list_keys.key_pressed.connect(on_list_key_pressed);
            suggestions_list.add_controller(list_keys);

            var card_keys = new EventControllerKey();
            card_keys.key_pressed.connect((keyval, keycode, state) => {
                if (keyval == Gdk.Key.z && (state & Gdk.ModifierType.CONTROL_MASK) != 0 && ai_last_change != 0) {
                    undo_agent_change.begin();
                    return true;
                }
                if (keyval != Gdk.Key.Escape) return false;
                close_dialog();
                return true;
            });
            ai_body.add_controller(card_keys);

            hide();
        }

        private bool dev_mode() {
            return _desktop_settings.get_boolean("developer-mode");
        }

        private void load_history() {
            string path = GLib.Path.build_filename(
                GLib.Environment.get_user_data_dir(), "singularity", "run_history");
            try {
                string contents;
                GLib.FileUtils.get_contents(path, out contents);
                _history = contents.strip().split("\n");
            } catch {
                _history = {};
            }
        }

        private void save_to_history(string command) {
            if (command.strip() == "") return;
            string[] history = { command.strip() };
            foreach (string item in _history) {
                if (item.strip() != "" && item.strip() != command.strip()) {
                    history += item.strip();
                }
                if (history.length >= 50) break;
            }
            _history = history;
            string path = GLib.Path.build_filename(
                GLib.Environment.get_user_data_dir(), "singularity", "run_history");
            try {
                GLib.DirUtils.create_with_parents(GLib.Path.get_dirname(path), 0755);
                GLib.FileUtils.set_contents(path, string.joinv("\n", _history));
            } catch { }
        }

        private void clear_suggestions() {
            while (suggestions_list.get_first_child() != null) {
                suggestions_list.remove(suggestions_list.get_first_child());
            }
        }

        private void set_results_visible(bool visible) {
            suggestions_revealer.reveal_child = visible;
            if (visible) content_box.add_css_class("has-results");
            else content_box.remove_css_class("has-results");
        }

        private void on_text_changed() {
            if (updating_text) return;
            string query = input_text().strip();
            error_label.visible = false;

            if (ai_mode) {
                if (ai_process == null && !voice.listening) {
                    ai_orb.state = query == "" ? AgentOrbState.IDLE : AgentOrbState.LISTEN;
                    ai_orb.kick(0.15);
                }
                return;
            }

            if (!action_mode && query.has_prefix("@") && AgentConfig.configured()) {
                enter_ai_mode(query.substring(1));
                return;
            }

            if (!action_mode && query.has_prefix("!")) {
                enter_action_mode(query.substring(1));
                return;
            }

            if (action_mode) {
                schedule_action_results();
                return;
            }
            clear_suggestions();
            hide_preview();
            set_results_visible(false);

            entry.primary_icon_name = query == ""
                ? "system-search-symbolic" : "system-run-symbolic";
            schedule_search(query);
        }

        private void enter_action_mode(string query) {
            action_mode = true;
            action_prefix.visible = true;
            entry.primary_icon_name = null;
            entry.add_css_class("action-mode");
            entry.placeholder_text = _("Search actions and settings");
            updating_text = true;
            entry.text = query;
            entry.set_position(-1);
            updating_text = false;
            clear_suggestions();
            show_action_results(query);
            warm_settings_index();
        }

        private void leave_action_mode() {
            if (action_debounce != 0) {
                GLib.Source.remove(action_debounce);
                action_debounce = 0;
            }
            action_mode = false;
            action_prefix.visible = false;
            entry.remove_css_class("action-mode");
            entry.placeholder_text = _("Search apps or run a command...");
            entry.primary_icon_name = "system-search-symbolic";
            updating_text = true;
            entry.text = "";
            updating_text = false;
            clear_suggestions();
            hide_preview();
            set_results_visible(false);
            entry.grab_focus();
        }

        private void enter_ai_mode(string query) {
            if (search_session != null) search_session.cancel();
            search_session = null;
            active_query = "";
            ai_mode = true;
            action_prefix.label = "@";
            action_prefix.visible = false;
            set_orb(AgentOrbState.IDLE);
            ai_orb.visible = true;
            entry.primary_icon_name = null;
            entry.add_css_class("action-mode");
            entry.placeholder_text = _("Ask Sinty AI");
            updating_text = true;
            set_input_text(query);
            updating_text = false;
            show_ai_input(true);
            clear_suggestions();
            hide_preview();
            set_results_visible(false);
            sync_agent_mode();
        }

        private void sync_agent_mode() {
            ai_mode_select.visible = ai_mode;
            if (ai_provider == "") {
                string provider, model, endpoint;
                AgentConfig.load(out provider, out model, out endpoint);
                ai_provider = provider;
            }
            ai_mode_syncing = true;
            for (uint i = 0; i < AI_PROVIDERS.length; i++) {
                if (AI_PROVIDERS[i] == ai_provider) ai_provider_select.selected = i;
            }
            ai_mode_syncing = false;
            ai_provider_select.visible = ai_mode;
            ai_voice.visible = ai_mode;
            ai_undo.visible = ai_mode && ai_last_change != 0;
            reserve_ai_space();
            fetch_agent_mode.begin(2);
        }

        private async void fetch_agent_mode(int attempts) {
            try {
                var bus = yield Bus.get(BusType.SESSION);
                var reply = yield bus.call("dev.sinty.Agent", "/dev/sinty/Agent",
                    "dev.sinty.Agent1", "GetStatus", null, new VariantType("(s)"),
                    DBusCallFlags.NONE, 10000, null);
                string json;
                reply.get("(s)", out json);
                var parser = new Json.Parser();
                parser.load_from_data(json);
                var current = parser.get_root().get_object().get_string_member_with_default("mode", "ask");
                for (uint i = 0; i < AGENT_MODES.length; i++) {
                    if (AGENT_MODES[i] != current) continue;
                    ai_mode_syncing = true;
                    ai_mode_select.selected = i;
                    ai_mode_syncing = false;
                }
                ai_mode_select.visible = ai_mode;
            } catch (Error e) {
                if (attempts > 1 && ai_mode) {
                    Timeout.add(500, () => {
                        fetch_agent_mode.begin(attempts - 1);
                        return Source.REMOVE;
                    });
                    return;
                }
                warning("Sinty AI status: %s", e.message);
                ai_mode_select.visible = false;
            }
            reserve_ai_space();
        }

        private void set_agent_mode(uint index) {
            if (index >= AGENT_MODES.length) return;
            store_agent_mode.begin(AGENT_MODES[index]);
        }

        private async void store_agent_mode(string mode) {
            try {
                var bus = yield Bus.get(BusType.SESSION);
                yield bus.call("dev.sinty.Agent", "/dev/sinty/Agent", "dev.sinty.Agent1",
                    "SetMode", new Variant("(s)", mode), null, DBusCallFlags.NONE, 10000, null);
            } catch (Error e) {
                warning("Sinty AI mode: %s", e.message);
                sync_agent_mode();
            }
        }

        private void leave_ai_mode() {
            voice.end();
            ai_voice.visible = false;
            ai_undo.visible = false;
            stop_ai();
            set_ai_compact(false);
            ai_mode_select.visible = false;
            ai_provider_select.visible = false;
            ai_provider = "";
            ai_mode = false;
            reserve_ai_space();
            ai_direct = false;
            action_prefix.label = "!";
            action_prefix.visible = false;
            set_orb(AgentOrbState.IDLE);
            ai_orb.visible = false;
            ai_answer.label = "";
            clear_agent_cards();
            ai_scroll.visible = false;
            ai_working.visible = false;
            set_input_sensitive(true);
            entry.remove_css_class("action-mode");
            entry.placeholder_text = _("Search apps or run a command...");
            entry.primary_icon_name = "system-search-symbolic";
            updating_text = true;
            entry.text = "";
            ai_text.buffer.text = "";
            updating_text = false;
            show_ai_input(false);
        }

        private void reserve_ai_space() {
            int min, nat, bmin, bnat;
            ai_controls.measure(Orientation.HORIZONTAL, -1, out min, out nat, out bmin, out bnat);
            var text = entry.get_delegate() as Widget;
            if (text == null) return;
            text.margin_end = ai_mode_select.visible || ai_close.visible ? nat + ai_controls.margin_end + 6 : 0;
            ai_text.right_margin = ai_mode ? nat + ai_controls.margin_end + 6 : 8;
            sync_ai_height();
        }

        private void on_voice_clicked() {
            if (voice.active) {
                if (voice.mode == AgentVoiceMode.MESSAGE && voice.listening) voice.finish_turn();
                else voice.end();
                return;
            }
            show_voice_menu();
        }

        private void show_voice_menu() {
            var menu = new Singularity.Widgets.ContextMenu(ai_voice);
            menu.add_item(_("Voice Message"), null, () => start_voice(AgentVoiceMode.MESSAGE));
            menu.add_item(_("Continuous Conversation"), null, () => start_voice(AgentVoiceMode.CALL));
            menu.closed.connect(() => Idle.add(() => {
                menu.unparent();
                return Source.REMOVE;
            }));
            menu.popup();
        }

        private void start_voice(AgentVoiceMode mode) {
            if (ai_process != null) return;
            error_label.visible = false;
            voice.start(mode);
        }

        private void sync_voice() {
            if (voice.listening || voice.speaking) ai_voice.add_css_class("live");
            else ai_voice.remove_css_class("live");
            if (!voice.active) {
                ai_voice.tooltip_text = _("Talk to Sinty AI");
            } else if (voice.mode == AgentVoiceMode.CALL) {
                ai_voice.tooltip_text = _("End Conversation");
            } else {
                ai_voice.tooltip_text = _("Send Voice Message");
            }
            sync_input_editable();
            if (voice.listening) set_orb(AgentOrbState.LISTEN);
            else if (voice.speaking) set_orb(AgentOrbState.SPEAK);
            else if (ai_process == null && ai_mode) set_orb(AgentOrbState.IDLE);
            if (voice.listening) ai_placeholder.label = _("Listening");
            else if (voice.speaking) ai_placeholder.label = _("Speaking");
            else ai_placeholder.label = _("Ask Sinty AI");
            if (voice.listening && voice.preview == "") {
                updating_text = true;
                set_input_text("");
                updating_text = false;
            }
        }

        private void set_orb(AgentOrbState state, AgentOrbState then = AgentOrbState.IDLE, uint after = 0) {
            if (ai_orb_rest != 0) GLib.Source.remove(ai_orb_rest);
            ai_orb_rest = 0;
            ai_orb.state = state;
            if (after == 0) return;
            ai_orb_rest = Timeout.add(after, () => {
                ai_orb_rest = 0;
                ai_orb.state = then;
                if (then == AgentOrbState.DONE) ai_orb.kick(1);
                return GLib.Source.REMOVE;
            });
        }

        private string input_text() {
            return ai_mode ? ai_text.buffer.text : entry.text;
        }

        private void set_input_text(string text) {
            if (!ai_mode) {
                entry.text = text;
                entry.set_position(-1);
                return;
            }
            ai_text.buffer.text = text;
            TextIter end;
            ai_text.buffer.get_end_iter(out end);
            ai_text.buffer.place_cursor(end);
        }

        private void focus_input() {
            if (ai_mode) ai_text.grab_focus();
            else entry.grab_focus();
        }

        private void set_input_sensitive(bool sensitive) {
            input_locked = !sensitive;
            sync_input_editable();
        }

        private void sync_input_editable() {
            bool editable = !input_locked && !voice.listening;
            entry.editable = editable;
            ai_text.editable = editable;
            ai_text.cursor_visible = editable;
        }

        private void show_ai_input(bool show) {
            if (show == ai_text_scroll.visible) return;
            if (show) ai_text_scroll.width_request = int.max(450, entry.get_width());
            entry.visible = !show;
            ai_text_scroll.visible = show;
            reserve_ai_space();
            sync_ai_placeholder();
            sync_ai_height();
            if (show && visible) ai_text.grab_focus();
            else if (!show && visible) entry.grab_focus();
        }

        private void sync_ai_height() {
            if (!ai_text_scroll.visible) {
                align_ai_row(null);
                return;
            }
            int width = int.max(ai_text_scroll.get_width(), ai_text_scroll.width_request)
                - ai_text.left_margin - ai_text.right_margin;
            if (width <= 0) return;
            var layout = ai_text.create_pango_layout(ai_text.buffer.text == "" ? " " : ai_text.buffer.text);
            layout.set_width(width * Pango.SCALE);
            layout.set_wrap(Pango.WrapMode.WORD_CHAR);
            int lw, lh;
            layout.get_pixel_size(out lw, out lh);
            int wanted = lh + ai_text.top_margin + ai_text.bottom_margin;
            int cap = (int) ai_text_scroll.max_content_height;
            ai_text_scroll.vscrollbar_policy = wanted > cap ? PolicyType.AUTOMATIC : PolicyType.NEVER;
            ai_text_scroll.min_content_height = int.min(wanted, cap);
            align_ai_row(layout);
        }

        private void align_ai_row(Pango.Layout? layout) {
            if (layout == null || layout.get_line_count() <= 1) {
                ai_orb.valign = Align.CENTER;
                ai_orb.margin_top = 0;
                ai_controls.valign = Align.CENTER;
                ai_controls.margin_bottom = 0;
                return;
            }
            Pango.Rectangle ink, logical;
            layout.get_line_readonly(0).get_pixel_extents(out ink, out logical);
            int row = ai_text.top_margin + logical.height + ai_text.bottom_margin;
            int min, nat, bmin, bnat;
            ai_orb.measure(Orientation.VERTICAL, -1, out min, out nat, out bmin, out bnat);
            ai_orb.valign = Align.START;
            ai_orb.margin_top = int.max((row - nat) / 2, 0);
            ai_controls.measure(Orientation.VERTICAL, -1, out min, out nat, out bmin, out bnat);
            ai_controls.valign = Align.END;
            ai_controls.margin_bottom = int.max((row - nat) / 2, 0);
        }

        private void pin_ai_scroll() {
            var adj = ai_text_scroll.vadjustment;
            if (ai_text_scroll.vscrollbar_policy == PolicyType.NEVER && adj.value != 0) adj.value = 0;
        }

        private void sync_ai_placeholder() {
            ai_placeholder.visible = ai_mode && ai_text.buffer.text == "" && ai_status_tick == 0;
        }

        private EventControllerKey undo_controller() {
            var keys = new EventControllerKey();
            keys.propagation_phase = PropagationPhase.CAPTURE;
            keys.key_pressed.connect((keyval, keycode, state) => {
                if (!ai_mode || input_text() != "" || ai_last_change == 0) return false;
                if (keyval != Gdk.Key.z || (state & Gdk.ModifierType.CONTROL_MASK) == 0
                        || (state & Gdk.ModifierType.SHIFT_MASK) != 0) return false;
                undo_agent_change.begin();
                return true;
            });
            return keys;
        }

        private void stop_ai() {
            if (ai_process != null) ai_process.force_exit();
            ai_process = null;
            ai_spinner.stop();
            ai_spinner.visible = false;
            end_ai_status();
        }

        private void begin_ai_status(string question) {
            ai_question.label = question.replace("\n", " ");
            ai_question.ellipsize = Pango.EllipsizeMode.END;
            ai_question.wrap = false;
            ai_status.visible = true;
            ai_working.visible = true;
            set_ai_status(_("Thinking"));
            if (ai_status_tick == 0) ai_status_tick = Timeout.add_seconds(1, () => {
                show_ai_status();
                return GLib.Source.CONTINUE;
            });
            sync_ai_placeholder();
        }

        private void end_ai_status() {
            if (ai_status_tick != 0) Source.remove(ai_status_tick);
            ai_status_tick = 0;
            ai_status.visible = false;
            sync_ai_placeholder();
        }

        private void set_ai_status(string text) {
            ai_status_text = text;
            ai_status_since = GLib.get_monotonic_time();
            show_ai_status();
        }

        private void show_ai_status() {
            int seconds = (int) ((GLib.get_monotonic_time() - ai_status_since) / 1000000);
            ai_status.label = seconds < 4 ? ai_status_text : _("%s, %d s").printf(ai_status_text, seconds);
        }

        private static string app_title(string id) {
            GLib.DesktopAppInfo? info = new GLib.DesktopAppInfo(id.has_suffix(".desktop") ? id : id + ".desktop");
            return info != null ? info.get_name() : id;
        }

        private static string step_text(string tool, string subject) {
            bool named = subject != "";
            switch (tool) {
            case "files_search":
                return named ? _("Searching files for “%s”").printf(subject) : _("Searching files");
            case "web_search":
                return named ? _("Searching the web for “%s”").printf(subject) : _("Searching the web");
            case "web_read":
                return named ? _("Reading %s").printf(subject) : _("Reading a web page");
            case "web_images":
                return named ? _("Looking for images of “%s”").printf(subject) : _("Looking for images");
            case "web_download":
                return named ? _("Downloading %s").printf(subject) : _("Downloading a file");
            case "app_open":
                return named ? _("Opening %s").printf(app_title(subject)) : _("Opening an app");
            case "app_invoke":
            case "app_action":
                return named ? _("Working in %s").printf(app_title(subject)) : _("Working in an app");
            case "app_intents":
            case "app_context":
            case "app_settings":
                return named ? _("Looking at %s").printf(app_title(subject)) : _("Looking at an app");
            case "apps_list":
                return _("Looking through the apps");
            case "mail_compose":
                return _("Writing an email");
            case "open_uri":
                return named ? _("Opening %s").printf(subject) : _("Opening a link");
            case "notify":
                return _("Sending a notification");
            case "screen_capture":
                return _("Looking at the screen");
            case "windows_list":
            case "ui_tree":
            case "outputs_list":
                return _("Looking at the windows");
            case "window_set":
            case "window_close":
                return _("Arranging windows");
            case "pointer":
            case "ui_act":
                return _("Clicking in a window");
            case "keyboard":
                return _("Typing");
            case "settings_get":
            case "settings_pages":
            case "settings_row":
            case "settings_schemas":
                return _("Checking the settings");
            case "settings_set":
            case "settings_row_set":
            case "settings_switch":
            case "settings_open":
                return _("Changing the settings");
            case "wallpaper_set":
                return _("Changing the wallpaper");
            case "clipboard_get":
                return _("Reading the clipboard");
            case "clipboard_set":
                return _("Copying to the clipboard");
            case "docs_search":
            case "docs_read":
                return _("Reading the Sinty documentation");
            case "shell_run":
            case "host_run":
            case "dbus_call":
                return _("Running a command");
            case "devices":
                return _("Talking to your devices");
            case "system_info":
            case "services_list":
            case "agent_status":
                return _("Checking the system");
            case "conversations":
                return _("Reading earlier conversations");
            case "change_undo":
                return _("Undoing a change");
            case "tasks_list":
            case "task_save":
            case "task_delete":
            case "plans_list":
            case "plan_save":
            case "plan_step":
            case "goal_start":
            case "goal_note":
            case "goal_done":
            case "goals_list":
                return _("Planning the next steps");
            default:
                return _("Working");
            }
        }

        private void set_ai_compact(bool compact) {
            if (ai_compact == compact) return;
            ai_compact = compact;
            ai_close.visible = compact;
            reserve_ai_space();
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.BOTTOM, !compact);
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.LEFT, !compact);
            Sit.LayerShell.set_anchor(this, Sit.LayerShell.Edge.RIGHT, !compact);
            Sit.LayerShell.set_margin(this, Sit.LayerShell.Edge.TOP, compact ? 12 : 0);
            content_box.margin_top = compact ? 36 : 0;
            content_box.margin_bottom = compact ? 60 : 0;
            content_box.margin_start = compact ? 48 : 0;
            content_box.margin_end = compact ? 48 : 0;
            if (compact) add_css_class("run-compact");
            else remove_css_class("run-compact");
            if (compact) set_default_size(-1, -1);
            queue_resize();
        }

        private void watch_agent_cards() {
            Bus.get.begin(BusType.SESSION, null, (obj, res) => {
                try {
                    var bus = Bus.get.end(res);
                    bus.signal_subscribe("dev.sinty.Agent", "dev.sinty.Agent1", "IntentDone", "/dev/sinty/Agent",
                        null, DBusSignalFlags.NONE, (conn, sender, path, iface, name, parameters) => {
                            string app, intent, args, result;
                            parameters.get("(ssss)", out app, out intent, out args, out result);
                            show_agent_card(app, intent, args, result);
                        });
                    bus.signal_subscribe("dev.sinty.Agent", "dev.sinty.Agent1", "Step", "/dev/sinty/Agent",
                        null, DBusSignalFlags.NONE, (conn, sender, path, iface, name, parameters) => {
                            string who, tool, subject;
                            parameters.get("(sss)", out who, out tool, out subject);
                            if (ai_process != null && ai_status_tick != 0) set_ai_status(step_text(tool, subject));
                        });
                    bus.signal_subscribe("dev.sinty.Agent", "dev.sinty.Agent1", "ActionDone", "/dev/sinty/Agent",
                        null, DBusSignalFlags.NONE, (conn, sender, path, iface, name, parameters) => {
                            string tool, outcome;
                            parameters.get("(ss)", out tool, out outcome);
                            if (ai_process == null || ai_status_tick == 0) return;
                            if (outcome == "denied" || outcome == "refuse") set_ai_status(_("That was not allowed, finding another way"));
                            else set_ai_status(_("Thinking about the result"));
                        });
                    bus.signal_subscribe("dev.sinty.Agent", "dev.sinty.Agent1", "ChangeRecorded", "/dev/sinty/Agent",
                        null, DBusSignalFlags.NONE, (conn, sender, path, iface, name, parameters) => {
                            uint id;
                            string app, summary;
                            parameters.get("(uss)", out id, out app, out summary);
                            ai_last_change = id;
                            ai_undo.visible = ai_mode && visible;
                            reserve_ai_space();
                        });
                } catch (Error e) {
                    warning("Sinty AI cards: %s", e.message);
                }
            });
        }

        private void show_agent_card(string app, string intent, string args, string result) {
            if (!visible || !ai_mode) return;
            var card = AgentCards.get_default().build(app, intent, args, result);
            if (card == null) return;
            var key = agent_card_key(app, intent, args, result);
            var previous = ai_card_keys.lookup(key);
            if (previous != null && previous.get_parent() == ai_cards) {
                ai_cards.insert_child_after(card, previous);
                ai_cards.remove(previous);
            } else {
                ai_cards.append(card);
            }
            ai_card_keys.replace(key, card);
            if (ai_process != null) set_orb(AgentOrbState.ACT);
            ai_orb.kick(0.5);
            ai_cards.visible = true;
            ai_scroll.visible = true;
            queue_resize();
        }

        private async void undo_agent_change() {
            if (ai_last_change == 0 || ai_process != null) return;
            ai_undo.sensitive = false;
            string json = "";
            try {
                var bus = yield Bus.get(BusType.SESSION);
                var reply = yield bus.call("dev.sinty.Agent", "/dev/sinty/Agent", "dev.sinty.Agent1",
                    "Undo", new Variant("(u)", 0), new VariantType("(s)"), DBusCallFlags.NONE, 130000, null);
                reply.get("(s)", out json);
            } catch (Error e) {
                error_label.label = e.message;
                error_label.visible = true;
            }
            ai_undo.sensitive = true;
            if (json == "") return;
            try {
                var parser = new Json.Parser();
                parser.load_from_data(json);
                var obj = parser.get_root().get_object();
                var instruction = obj.has_member("instruction") && obj.get_member("instruction").get_node_type() != Json.NodeType.NULL
                    ? obj.get_string_member("instruction") : null;
                if (instruction != null) {
                    updating_text = true;
                    set_input_text(instruction);
                    updating_text = false;
                    ask_ai();
                } else if (obj.get_boolean_member_with_default("failed", false)) {
                    error_label.label = obj.get_string_member_with_default("text", _("Nothing to undo"));
                    error_label.visible = true;
                } else {
                    error_label.visible = false;
                    ai_answer.label = _("Undone.");
                    ai_answer.visible = true;
                    ai_scroll.visible = true;
                }
            } catch (Error e) {
                warning("Sinty AI undo: %s", e.message);
            }
            queue_resize();
        }

        private void clear_agent_cards() {
            Widget? child;
            while ((child = ai_cards.get_first_child()) != null) ai_cards.remove(child);
            ai_card_keys.remove_all();
            ai_cards.visible = false;
        }

        private static string agent_card_key(string app, string intent, string args, string result) {
            try {
                var parser = new Json.Parser();
                parser.load_from_data(result);
                var root = parser.get_root();
                if (root != null && root.get_node_type() == Json.NodeType.OBJECT) {
                    var obj = root.get_object();
                    if (obj.has_member("id") && obj.get_member("id").get_value_type() == typeof(string))
                        return app + "\n" + obj.get_string_member("id");
                }
            } catch (Error e) {
            }
            return app + "\n" + intent + "\n" + args;
        }

        private void ask_ai() {
            var text = input_text().strip();
            if (text == "" || ai_process != null) return;
            if (text.has_prefix("--")) text = " " + text;
            error_label.visible = false;
            ai_answer.label = "";
            clear_agent_cards();
            ai_scroll.visible = false;
            set_orb(AgentOrbState.THINK);
            begin_ai_status(text.strip());
            updating_text = true;
            set_input_text("");
            updating_text = false;
            set_input_sensitive(false);
            set_ai_compact(true);
            run_ai.begin(text);
        }

        private async void run_ai(string text) {
            string? out_text = null;
            string? err_text = null;
            Subprocess? process = null;
            bool ok = false;
            string failure = "";
            try {
                var launcher = new SubprocessLauncher(SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
                var token = yield AgentConfig.grant_session();
                if (token != null) launcher.setenv("SINTY_AGENT_TOKEN", token, true);
                string[] argv = { AgentConfig.BINARY, "ask", "--conversation", ai_conversation };
                if (ai_provider != "") {
                    argv += "--provider";
                    argv += ai_provider;
                }
                argv += text;
                process = launcher.spawnv(argv);
                ai_process = process;
                yield process.communicate_utf8_async(null, null, out out_text, out err_text);
                ok = process.get_successful();
                failure = ((out_text ?? "") + "\n" + (err_text ?? "")).strip();
            } catch (Error e) {
                failure = e.message;
            }
            if (ai_process != process) return;
            ai_process = null;
            end_ai_status();
            ai_spinner.stop();
            ai_spinner.visible = false;
            set_input_sensitive(true);
            focus_input();
            if (!ok) voice.end();
            if (ok) set_orb(AgentOrbState.SPEAK, AgentOrbState.DONE, 1400);
            else set_orb(AgentOrbState.IDLE);
            if (ok) {
                string answer = (out_text ?? "").strip();
                string markup = AnswerMarkup.to_pango(answer);
                try {
                    Pango.parse_markup(markup, -1, 0, null, null, null);
                    ai_answer.set_markup(markup);
                } catch (Error e) {
                    ai_answer.label = answer;
                }
                ai_answer.visible = answer != "";
                ai_scroll.visible = answer != "" || ai_cards.visible;
                if (voice.active) voice.reply.begin(answer);
            } else {
                ai_working.visible = false;
                updating_text = true;
                set_input_text(text.strip());
                updating_text = false;
                if (failure.contains("no key for this provider"))
                    error_label.label = _("No API key saved. Add one in Settings, Sinty AI.");
                else
                    error_label.label = failure.strip() != "" ? failure.strip() : _("The request failed");
                error_label.visible = true;
            }
            queue_resize();
        }

        private void schedule_search(string query) {
            if (search_session != null) search_session.cancel();
            search_session = null;
            active_query = query;
            if (query == "") {
                set_results_visible(false);
                return;
            }
            search_session = search_manager.start(query);
            search_session.results_updated.connect(on_search_results);
        }

        private void on_search_results(List<SearchResult> results) {
            if (!visible || action_mode || entry.text.strip() != active_query) return;
            clear_suggestions();
            int count = 0;
            foreach (var result in results) {
                var row = new ListBoxRow();
                var row_box = new Box(Orientation.HORIZONTAL, 8);
                row_box.margin_start = 8;
                row_box.margin_end = 8;
                row_box.margin_top = 6;
                row_box.margin_bottom = 6;
                var image = new Image();
                image.pixel_size = 20;
                if (result.gicon != null) image.set_from_gicon(result.gicon);
                else image.icon_name = result.icon_name ?? "system-search-symbolic";
                row_box.append(image);

                var labels = new Box(Orientation.VERTICAL, 1);
                labels.hexpand = true;
                var title = new Label(result.title);
                title.halign = Align.START;
                title.ellipsize = Pango.EllipsizeMode.END;
                labels.append(title);
                if (result.provider.id != "apps"
                        && result.description != null && result.description != "") {
                    var description = new Label(result.description);
                    description.halign = Align.START;
                    description.ellipsize = Pango.EllipsizeMode.MIDDLE;
                    description.add_css_class("dim-label");
                    description.add_css_class("caption");
                    labels.append(description);
                }
                row_box.append(labels);
                var preview = SearchResultRow.build_result_preview(result.preview, 24);
                if (preview != null) row_box.append(preview);
                var actions = SearchResultRow.build_result_actions(result, () => close_dialog());
                if (actions != null) row_box.append(actions);
                row.set_child(row_box);
                row.set_data<SearchResult>("search-result", result);
                suggestions_list.append(row);
                if (++count >= 10) break;
            }
            suggestions_list.set_header_func(search_group_header);
            set_results_visible(count > 0);
            var first = suggestions_list.get_row_at_index(0);
            if (first != null) suggestions_list.select_row(first);
        }

        private void search_group_header(ListBoxRow row, ListBoxRow? before) {
            SearchResult? result = row.get_data<SearchResult>("search-result");
            SearchResult? previous = before != null ? before.get_data<SearchResult>("search-result") : null;
            if (result == null || (previous != null && previous.provider.id == result.provider.id)
                    || (previous == null && before == null && result.provider.id == "apps")) {
                row.set_header(null);
                return;
            }
            var label = new Label(result.provider.name);
            label.add_css_class("dim-label");
            label.add_css_class("caption");
            label.halign = Align.START;
            label.margin_start = 8;
            label.margin_top = 6;
            row.set_header(label);
        }

        private void show_action_results(string query) {
            string needle = query.strip().down();
            int count = 0;
            foreach (var action in _actions) {
                if (action.developer_only && !dev_mode()) continue;
                string title = action.title;
                if (action.id == "tiling") {
                    title = _desktop_settings.get_boolean("tiling-enabled")
                        ? _("Disable Tiling") : _("Enable Tiling");
                }
                if (needle != ""
                        && !action.key.has_prefix(needle)
                        && !title.down().contains(needle)
                        && !action.subtitle.down().contains(needle)) {
                    continue;
                }

                var row = new ListBoxRow();
                var row_box = new Box(Orientation.HORIZONTAL, 8);
                row_box.margin_start = 8;
                row_box.margin_end = 8;
                row_box.margin_top = 6;
                row_box.margin_bottom = 6;
                var image = new Image.from_icon_name(action.icon_name);
                image.pixel_size = 20;
                row_box.append(image);
                var label = new Label(title);
                label.halign = Align.START;
                label.hexpand = true;
                row_box.append(label);
                var key = new Label("!" + action.key);
                key.add_css_class("dim-label");
                key.add_css_class("caption");
                row_box.append(key);
                row.set_child(row_box);
                row.set_data<string>("action-id", action.id);
                suggestions_list.append(row);
                count++;
            }
            if (needle.char_count() >= 2 && settings_index_ready) count += append_setting_results(needle);
            set_results_visible(count > 0);
            if (count > 0) suggestions_list.select_row(suggestions_list.get_row_at_index(0));
        }

        private Gee.List<SettingsEntry>? setting_entries = null;
        private bool settings_index_ready = false;
        private bool settings_index_warming = false;
        private uint action_debounce = 0;

        private void warm_settings_index() {
            if (settings_index_ready || settings_index_warming) return;
            var app = GLib.Application.get_default() as SingularityApp;
            if (app == null) return;
            settings_index_warming = true;
            app.warm_settings_index.begin((obj, res) => {
                app.warm_settings_index.end(res);
                settings_index_warming = false;
                settings_index_ready = true;
                if (visible && action_mode) refresh_action_results();
            });
        }

        private void schedule_action_results() {
            if (action_debounce != 0) GLib.Source.remove(action_debounce);
            action_debounce = GLib.Timeout.add(60, () => {
                action_debounce = 0;
                refresh_action_results();
                return GLib.Source.REMOVE;
            });
        }

        private void refresh_action_results() {
            if (!action_mode) return;
            clear_suggestions();
            show_action_results(entry.text.strip());
        }

        private int append_setting_results(string needle) {
            if (setting_entries == null) {
                var app = GLib.Application.get_default() as SingularityApp;
                if (app == null) return 0;
                setting_entries = new Gee.ArrayList<SettingsEntry>();
                setting_entries.add_all(app.settings_entries());
            }
            int count = 0;
            foreach (var entry in setting_entries) {
                string haystack = "%s %s %s %s".printf(entry.title, entry.subtitle, entry.group,
                    entry.page_title).down();
                if (!haystack.contains(needle)) continue;

                var row = new ListBoxRow();
                var row_box = new Box(Orientation.HORIZONTAL, 8);
                row_box.margin_start = 8;
                row_box.margin_end = 8;
                row_box.margin_top = 6;
                row_box.margin_bottom = 6;
                var image = new Image.from_icon_name(entry.icon_name);
                image.pixel_size = 20;
                row_box.append(image);
                var labels = new Box(Orientation.VERTICAL, 0);
                labels.hexpand = true;
                var title = new Label(entry.title);
                title.halign = Align.START;
                title.ellipsize = Pango.EllipsizeMode.END;
                labels.append(title);
                var path = new Label(entry.group != "" ? "%s / %s".printf(entry.page_title, entry.group)
                    : entry.page_title);
                path.add_css_class("dim-label");
                path.add_css_class("caption");
                path.halign = Align.START;
                path.ellipsize = Pango.EllipsizeMode.END;
                labels.append(path);
                row_box.append(labels);
                var state = new Label("");
                state.add_css_class("dim-label");
                state.add_css_class("caption");
                row_box.append(state);
                update_setting_state(entry, state);
                row.set_child(row_box);
                row.set_data<SettingsEntry>("setting-entry", entry);
                row.set_data<Label>("setting-state", state);
                suggestions_list.append(row);
                if (++count >= 40) break;
            }
            return count;
        }

        private void update_setting_state(SettingsEntry entry, Label state) {
            var toggle = entry.toggle();
            if (toggle != null) {
                state.label = toggle.active ? _("On") : _("Off");
            } else if (entry.kind == SettingsEntryKind.LAUNCH) {
                state.label = _("Open");
            } else {
                state.label = _("Show");
            }
        }

        private void on_suggestion_activated(ListBoxRow row) {
            SettingsEntry? entry = row.get_data<SettingsEntry>("setting-entry");
            if (entry != null) {
                var toggle = entry.toggle();
                if (toggle != null) {
                    toggle.active = !toggle.active;
                    update_setting_state(entry, row.get_data<Label>("setting-state"));
                    return;
                }
                close_dialog();
                var app = GLib.Application.get_default() as SingularityApp;
                app?.reveal_setting(entry, entry.kind == SettingsEntryKind.LAUNCH);
                return;
            }
            string? action_id = row.get_data<string>("action-id");
            if (action_id != null) {
                execute_palette_action(action_id);
                return;
            }

            SearchResult? result = row.get_data<SearchResult>("search-result");
            if (result == null) return;
            result.activate();
            if (!result.keeps_open) close_dialog();
        }

        private void update_preview(ListBoxRow? row) {
            hide_preview();
            if (row == null || action_mode) return;
            SearchResult? result = row.get_data<SearchResult>("search-result");
            if (result == null || result.provider.id != "files"
                    || result.action_id == null || result.mime_type == null) {
                return;
            }

            string mime_type = result.mime_type;
            if (Singularity.FileSystem.ImageTypes.can_preview(mime_type)) {
                show_image_preview(result);
            } else if (mime_type.has_prefix("text/")
                    || mime_type == "application/json"
                    || mime_type == "application/javascript"
                    || mime_type == "application/xml") {
                show_text_preview(result);
            }
        }

        private void hide_preview() {
            preview_revealer.reveal_child = false;
            preview_box.visible = false;
            while (preview_box.get_first_child() != null) {
                preview_box.remove(preview_box.get_first_child());
            }
        }

        private void append_preview_header(SearchResult result) {
            var title = new Label(result.title);
            title.add_css_class("run-preview-title");
            title.halign = Align.START;
            title.ellipsize = Pango.EllipsizeMode.END;
            preview_box.append(title);
            if (result.description != null && result.description != "") {
                var path = new Label(result.description);
                path.halign = Align.START;
                path.ellipsize = Pango.EllipsizeMode.MIDDLE;
                path.add_css_class("dim-label");
                path.add_css_class("caption");
                preview_box.append(path);
            }
        }

        private void show_image_preview(SearchResult result) {
            var file = GLib.File.new_for_uri(result.action_id);
            string? path = file.get_path();
            if (path == null) return;
            try {
                var pixbuf = Singularity.Compute.load_scaled(path, 300, 240, true);
                var texture = Gdk.Texture.for_pixbuf(pixbuf);
                var picture = new Picture();
                picture.set_paintable(texture);
                picture.content_fit = ContentFit.CONTAIN;
                picture.height_request = 240;
                picture.hexpand = true;
                append_preview_header(result);
                preview_box.append(picture);
                preview_box.visible = true;
                preview_revealer.reveal_child = true;
            } catch (Error e) { }
        }

        private void show_text_preview(SearchResult result) {
            var file = GLib.File.new_for_uri(result.action_id);
            try {
                var stream = file.read();
                uint8[] buffer = new uint8[4096];
                size_t bytes_read;
                stream.read_all(buffer, out bytes_read);
                if (bytes_read == 0) return;
                buffer.length = (int)bytes_read;
                string text = ((string)buffer).substring(0, (long)bytes_read);
                if (!text.validate()) return;

                var text_view = new TextView();
                text_view.editable = false;
                text_view.cursor_visible = false;
                text_view.monospace = true;
                text_view.wrap_mode = WrapMode.WORD_CHAR;
                text_view.buffer.text = text;
                text_view.add_css_class("run-preview-text");

                var scroll = new ScrolledWindow();
                scroll.hscrollbar_policy = PolicyType.NEVER;
                scroll.vscrollbar_policy = PolicyType.AUTOMATIC;
                scroll.height_request = 240;
                scroll.set_child(text_view);
                append_preview_header(result);
                preview_box.append(scroll);
                preview_box.visible = true;
                preview_revealer.reveal_child = true;
            } catch (Error e) { }
        }

        private bool focus_suggestion(bool last) {
            if (!suggestions_revealer.reveal_child) return false;
            int index = last ? int.max(0, row_count() - 1) : 0;
            var row = suggestions_list.get_row_at_index(index);
            if (row == null) return false;
            suggestions_list.select_row(row);
            row.grab_focus();
            return true;
        }

        private int row_count() {
            int count = 0;
            while (suggestions_list.get_row_at_index(count) != null) count++;
            return count;
        }

        private bool on_entry_key_pressed(uint keyval, uint keycode, Gdk.ModifierType state) {
            if (keyval == Gdk.Key.Escape) {
                if (ai_mode) {
                    if (ai_direct || ai_compact) close_dialog();
                    else leave_ai_mode();
                } else if (action_mode) leave_action_mode();
                else close_dialog();
                return true;
            }
            if (ai_mode) return false;
            if (keyval == Gdk.Key.Down) {
                if (focus_suggestion(false)) return true;
                if (_history_pos <= 0) {
                    _history_pos = -1;
                    entry.text = "";
                } else {
                    _history_pos--;
                    entry.text = _history[_history_pos];
                    entry.set_position(-1);
                }
                return true;
            }
            if (keyval == Gdk.Key.Up) {
                if (focus_suggestion(true)) return true;
                if (_history.length == 0) return true;
                _history_pos = int.min(_history_pos + 1, (int)_history.length - 1);
                entry.text = _history[_history_pos];
                entry.set_position(-1);
                return true;
            }
            if (keyval == Gdk.Key.Page_Down) return focus_suggestion(true);
            if (keyval == Gdk.Key.Page_Up) return focus_suggestion(false);
            return false;
        }

        private bool on_list_key_pressed(uint keyval, uint keycode, Gdk.ModifierType state) {
            if (keyval == Gdk.Key.Escape) {
                if (action_mode) leave_action_mode();
                else close_dialog();
                return true;
            }
            return false;
        }

        private void on_activate() {
            if (ai_mode) {
                ask_ai();
                return;
            }
            if (action_mode) {
                var selected = suggestions_list.get_selected_row();
                if (selected != null) on_suggestion_activated(selected);
                return;
            }

            var selected = suggestions_list.get_selected_row();
            if (selected != null
                    && selected.get_data<SearchResult>("search-result") != null) {
                on_suggestion_activated(selected);
                return;
            }

            string command = entry.text.strip();
            if (command == "") return;
            error_label.visible = false;
            if (!ParentalEnforcer.get_default().allows_command(command)) {
                show_error(_("This app is blocked by parental controls."));
                return;
            }

            string inner = command + "; exec \"${SHELL:-bash}\"";
            string wrapped = "sh -lc " + GLib.Shell.quote(inner);
            try {
                var info = AppInfo.create_from_commandline(
                    wrapped, null, AppInfoCreateFlags.NEEDS_TERMINAL);
                info.launch(null, null);
                save_to_history(command);
                close_dialog();
            } catch (Error e) {
                try {
                    SystemMonitor.get_default().shortcuts.spawn_terminal_with_command(wrapped);
                    save_to_history(command);
                    close_dialog();
                } catch (Error fallback_error) {
                    show_error(fallback_error.message);
                }
            }
        }

        private void execute_palette_action(string id) {
            switch (id) {
                case "customize":
                    close_dialog();
                    _desktop_settings.set_boolean("bar-layout-edit-mode", true);
                    break;
                case "settings":
                    close_dialog();
                    var app = GLib.Application.get_default() as SingularityApp;
                    app?.open_settings_page("home");
                    break;
                case "lock":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("lock_screen");
                    break;
                case "workspaces":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("toggle_workspace_overview");
                    break;
                case "launcher":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("toggle_launcher");
                    break;
                case "terminal":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("spawn_terminal");
                    break;
                case "emoji":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("toggle_emoji_picker");
                    break;
                case "screenshot":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("screenshot_tool");
                    break;
                case "tiling":
                    close_dialog();
                    _desktop_settings.set_boolean("tiling-enabled",
                        !_desktop_settings.get_boolean("tiling-enabled"));
                    break;
                case "retile":
                    close_dialog();
                    SystemMonitor.get_default().shortcuts.execute_action("retile_windows");
                    break;
                case "restart":
                    close_dialog();
                    Posix.kill(Posix.getpid(), Posix.Signal.USR1);
                    break;
                case "reload":
                    close_dialog();
                    Singularity.Compositor.LabwcBackend.get_default().reconfigure();
                    GLib.Timeout.add(300, () => {
                        Posix.kill(Posix.getpid(), Posix.Signal.USR1);
                        return GLib.Source.REMOVE;
                    });
                    break;
                case "nested":
                    close_dialog();
                    launch_nested_session();
                    break;
            }
        }

        private void show_error(string message) {
            error_label.label = _("Error: %s").printf(message);
            error_label.visible = true;
        }

        private void launch_nested_session() {
            string prefix = "/opt/local";
            try {
                string executable = GLib.FileUtils.read_link("/proc/self/exe");
                prefix = GLib.Path.get_dirname(GLib.Path.get_dirname(executable));
            } catch (Error e) { }
            string script = ("""
set -e
export LD_LIBRARY_PATH=%s/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export GSETTINGS_SCHEMA_DIR=%s/share/glib-2.0/schemas
export PATH=%s/bin:$PATH
export GDK_BACKEND=wayland
export GSK_RENDERER=gl
export XDG_CURRENT_DESKTOP=Singularity
S=$(mktemp /tmp/sing-nested.XXXXXX.sh)
cat > "$S" <<'INNER'
#!/bin/bash
%s/bin/singularity-desktop &
sleep 1
( command -v gtk4-demo >/dev/null && gtk4-demo ) &
( command -v gnome-text-editor >/dev/null && gnome-text-editor ) &
INNER
chmod +x "$S"
exec dbus-run-session -- %s/bin/labwc -s "$S"
""").printf(prefix, prefix, prefix, prefix, prefix);
            try {
                Process.spawn_async(null,
                    { "/bin/bash", "-c", script, null },
                    null, SpawnFlags.SEARCH_PATH, null, null);
            } catch (Error e) {
                show_error(_("Nested launch failed: %s").printf(e.message));
            }
        }

        public override void open_dialog() {
            setting_entries = null;
            ai_conversation = "palette-" + GLib.get_real_time().to_string() + "-" + GLib.Random.next_int().to_string();
            load_history();
            _history_pos = -1;
            leave_ai_mode();
            leave_action_mode();
            cancel_close();
            opacity = 0;
            if (dialog_animation != null) dialog_animation.skip();
            dialog_animation = new Singularity.Animation.TimedAnimation(
                this, 0, 1, 180,
                Singularity.Animation.TimedAnimation.Easing.EASE_OUT_CUBIC
            );
            dialog_animation.tick.connect(() => { opacity = dialog_animation.value; });
            dialog_animation.play();
            present();
        }

        public override void close_dialog() {
            voice.end();
            stop_ai();
            if (search_session != null) search_session.cancel();
            search_session = null;
            set_results_visible(false);
            hide_preview();
            error_label.visible = false;
            if (dialog_animation != null) dialog_animation.skip();
            dialog_animation = new Singularity.Animation.TimedAnimation(
                this, 1, 0, 130,
                Singularity.Animation.TimedAnimation.Easing.EASE_IN_CUBIC
            );
            dialog_animation.tick.connect(() => { opacity = dialog_animation.value; });
            dialog_animation.done.connect(finish_close);
            closing = true;
            if (close_guard != 0) GLib.Source.remove(close_guard);
            close_guard = GLib.Timeout.add(300, () => {
                close_guard = 0;
                finish_close();
                return GLib.Source.REMOVE;
            });
            dialog_animation.play();
        }

        private void cancel_close() {
            closing = false;
            if (close_guard != 0) {
                GLib.Source.remove(close_guard);
                close_guard = 0;
            }
        }

        private void finish_close() {
            if (!closing) return;
            cancel_close();
            hide();
        }

        private bool shown() {
            return visible && !closing;
        }

        public void toggle_ai() {
            if (!AgentConfig.configured()) return;
            if (shown() && ai_mode) {
                close_dialog();
                return;
            }
            if (!shown()) open_dialog();
            else leave_action_mode();
            enter_ai_mode("");
            ai_direct = true;
            focus_input();
        }

        public void voice_ai() {
            if (!AgentConfig.configured()) return;
            if (!shown()) open_dialog();
            else if (!ai_mode) leave_action_mode();
            if (!ai_mode) enter_ai_mode("");
            ai_direct = true;
            if (voice.active) {
                on_voice_clicked();
                return;
            }
            Idle.add(() => {
                show_voice_menu();
                return Source.REMOVE;
            });
        }

        public void toggle() {
            if (shown()) {
                close_dialog();
            } else {
                open_dialog();
                entry.grab_focus();
            }
        }
    }
}
