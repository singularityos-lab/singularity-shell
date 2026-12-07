using Sit;
using Gee;

namespace Singularity {

    public class SettingsView : Box {
        private Stack main_stack; // Toggles between sidebar and content in narrow mode
        private Stack settings_stack; // Holds the settings pages
        private Box split_box;
        private Box nav_box;
        private ScrolledWindow nav_scroller;
        private SearchEntry search_entry;
        private Box search_results_box;
        private SingularityApp app;
        private bool split_mode;
        private bool folded = false;
        private Singularity.SidebarPages.AppDetailsPage app_details_page;
        private Gee.HashMap<string, Widget> _page_cache;
        private Gee.ArrayList<SettingsEntry> _search_items = new Gee.ArrayList<SettingsEntry>();
        private Gee.ArrayList<SettingsEntry> _cached_items = new Gee.ArrayList<SettingsEntry>();
        private int _cached_index_pages = -1;
        private GLib.Settings _desktop_settings;
        private Grid quick_grid;
        private Box nav_list;
        public signal void back_to_system();
        public signal void page_shown(string name);
        public bool hide_back_buttons { get; set; default = false; }
        private Gee.ArrayList<string> history = new Gee.ArrayList<string>();
        private int history_index = -1;
        private bool restoring_history = false;


        public SettingsView(SingularityApp app, bool split_mode = false) {
            Object(orientation: Orientation.VERTICAL, spacing: 0);
            this.app = app;
            this.split_mode = split_mode;
            _page_cache = new Gee.HashMap<string, Widget>();
            _desktop_settings = new GLib.Settings("dev.sinty.desktop");

            main_stack = new Stack();
            main_stack.transition_type = StackTransitionType.SLIDE_LEFT_RIGHT;
            main_stack.vexpand = true;
            main_stack.hexpand = true;

            settings_stack = new Stack();
            settings_stack.transition_type = StackTransitionType.SLIDE_LEFT_RIGHT;
            settings_stack.hexpand = true;
            settings_stack.vhomogeneous = false; // Each page takes its own natural height
            settings_stack.hhomogeneous = true; // All pages share one fixed width
            settings_stack.notify["visible-child-name"].connect(() => {
                string? name = settings_stack.visible_child_name;
                if (hide_back_buttons) {
                    var shown = settings_stack.visible_child as SettingsPage;
                    if (shown != null) {
                        shown.back_btn.visible = false;
                        shown.adaptive_back_btn.visible = false;
                    }
                }
                if (name != null && name != "") page_shown(name);
                if (restoring_history || name == null || name == ""
                        || (history_index >= 0 && history[history_index] == name)) return;
                while (history.size > history_index + 1) history.remove_at(history.size - 1);
                history.add(name);
                history_index = history.size - 1;
            });
            var navigation = new GestureClick();
            navigation.button = 0;
            navigation.propagation_phase = PropagationPhase.CAPTURE;
            navigation.pressed.connect(() => {
                uint button = navigation.get_current_button();
                if (button != 8 && button != 9) return;
                navigation.set_state(EventSequenceState.CLAIMED);
                int next = history_index + (button == 8 ? -1 : 1);
                if (next < 0 || next >= history.size) return;
                if (settings_stack.get_child_by_name(history[next]) == null) return;
                history_index = next;
                restoring_history = true;
                show_page_name(history[next]);
                restoring_history = false;
            });
            add_controller(navigation);

            nav_box = new Box(Orientation.VERTICAL, 8);
            nav_box.add_css_class("navigation-sidebar");
            nav_box.vexpand = true; // Ensure it expands

            if (AppSystem.get_default().is_container) {
                var container_box = new Box(Orientation.HORIZONTAL, 12);
                container_box.add_css_class("warning-box");
                container_box.margin_bottom = 12;
                var icon = new Image.from_icon_name("dialog-warning-symbolic");
                container_box.append(icon);
                var lbl = new Label(_("Container Mode\nSome features may be limited."));
                lbl.wrap = true;
                lbl.xalign = 0;
                container_box.append(lbl);
                nav_box.append(container_box);
            }

            setup_settings_search();

            quick_grid = new Grid();
            quick_grid.column_homogeneous = true;
            quick_grid.row_spacing = 8;
            quick_grid.column_spacing = 8;
            quick_grid.margin_bottom = 8;
            quick_grid.add_css_class("quick-settings-grid");
            nav_box.append(quick_grid);
            nav_list = new Box(Orientation.VERTICAL, 8);
            nav_box.append(nav_list);
            rebuild_nav();
            _desktop_settings.changed["developer-mode"].connect(rebuild_nav);
            _desktop_settings.changed["settings-page-usage"].connect(rebuild_quick);

            if (split_mode) {
                            nav_scroller = new ScrolledWindow();
                            nav_scroller.hscrollbar_policy = PolicyType.NEVER;
                            nav_scroller.vexpand = true;
                            nav_scroller.set_size_request(240, -1);
                            nav_scroller.set_child(nav_box);
                split_box = new Box(Orientation.HORIZONTAL, 0);
                split_box.vexpand = true;

                main_stack.add_named(nav_scroller, "sidebar");
                main_stack.add_named(settings_stack, "content");

                append(split_box);

                this.realize.connect(() => {
                    var win = get_root() as Sit.Window;
                    if (win != null) {
                        win.notify["default-width"].connect(update_adaptive_layout);
                        update_adaptive_layout();
                    }
                });

                navigate_to("desktop");
            } else {
                settings_stack.hhomogeneous = false;
                append(settings_stack);
                var home_page = new SettingsPage(_("Settings"));
                home_page.back_btn.visible = true;
                home_page.back_clicked.connect(() => { back_to_system(); });

                home_page.add_widget(nav_box);

                settings_stack.add_named(home_page, "home");
                settings_stack.visible_child_name = "home";
            }
        }

        private void update_adaptive_layout() {
            var win = get_root() as Sit.Window;
            if (win == null) return;

            bool should_fold = win.get_width() < 720;
            if (should_fold == folded && (split_box.parent != null || main_stack.parent != null)) return;

            folded = should_fold;

            if (folded) {
                if (split_box.parent == this) remove(split_box);
                if (main_stack.parent != this) append(main_stack);

                if (nav_scroller.parent == split_box) split_box.remove(nav_scroller);
                if (settings_stack.parent == split_box) split_box.remove(settings_stack);

                if (nav_scroller.parent != main_stack) main_stack.add_named(nav_scroller, "sidebar");
                if (settings_stack.parent != main_stack) main_stack.add_named(settings_stack, "content");

                if (settings_stack.visible_child_name == null || settings_stack.visible_child_name == "" || settings_stack.visible_child_name == "home") {
                    main_stack.visible_child_name = "sidebar";
                } else {
                    main_stack.visible_child_name = "content";
                }
            } else {
                if (main_stack.parent == this) remove(main_stack);
                if (split_box.parent != this) append(split_box);

                if (nav_scroller.parent == main_stack) main_stack.remove(nav_scroller);
                if (settings_stack.parent == main_stack) main_stack.remove(settings_stack);

                if (nav_scroller.parent != split_box) split_box.append(nav_scroller);
                if (settings_stack.parent != split_box) split_box.append(settings_stack);
            }

            update_back_buttons();
        }

        private void update_back_buttons() {
            Widget? child = settings_stack.get_first_child();
            while (child != null) {
                var page = child as SettingsPage;
                if (page != null) {
                    page.adaptive_back_btn.visible = (folded && settings_stack.visible_child_name != "home");
                    page.adaptive_back_btn.clicked.connect(() => {
                        main_stack.visible_child_name = "sidebar";
                    });
                }
                child = child.get_next_sibling();
            }
        }

        public void open_app_details(AppInfo info, string back_page = "apps") {
            if (app_details_page != null) {
                settings_stack.remove(app_details_page);
            }
            app_details_page = new Singularity.SidebarPages.AppDetailsPage(app, info, this, back_page);
            app_details_page.back_btn.visible = true;
            app_details_page.adaptive_back_btn.visible = folded;
            app_details_page.adaptive_back_btn.clicked.connect(() => {
                if (folded) main_stack.visible_child_name = "sidebar";
            });
            settings_stack.add_named(app_details_page, "app-details");
            settings_stack.visible_child_name = "app-details";
            if (folded) main_stack.visible_child_name = "content";
        }

        private Singularity.SidebarPages.PluginDetailsPage plugin_details_page;

        public void open_plugin_details(Peas.PluginInfo info) {
             if (plugin_details_page != null) {
                 settings_stack.remove(plugin_details_page);
             }
             plugin_details_page = new Singularity.SidebarPages.PluginDetailsPage(app, info);
             plugin_details_page.back_btn.visible = true;
             plugin_details_page.adaptive_back_btn.visible = folded;
             plugin_details_page.adaptive_back_btn.clicked.connect(() => {
                if (folded) main_stack.visible_child_name = "sidebar";
             });
             settings_stack.add_named(plugin_details_page, "plugin-details");
             settings_stack.visible_child_name = "plugin-details";
             if (folded) main_stack.visible_child_name = "content";
        }

        private bool is_top_level_page(string page_name) {
            switch (page_name) {
                case "network": case "apps": case "users": case "accounts":
                case "displays": case "region": case "datetime": case "desktop":
                case "sound": case "bluetooth": case "printers": case "keyboard": case "tablet": case "developer": case "connected-devices":
                case "accessibility": case "plugins": case "performance": case "agent": case "system": case "power":
                case "autostart": case "notifications": case "hub": case "updates": case "privacy": case "sharing":
                case "wellbeing": case "sinty-key": case "profiles": case "storage": case "safety": case "smart-home": case "car":
                case "network-mobile": case "network-esim": case "dev-modem":
                    return true;
            }
            return false;
        }

        private string page_artwork(string page_name, SettingsPage page) {
            var system = page as Singularity.SidebarPages.SystemPage;
            if (system != null) return system.get_distro_icon_name();
            if (page_name.has_prefix("privacy-")) {
                var category = Singularity.SidebarPages.PrivacyCategory.find(page_name.substring(8));
                if (category != null) return category.large_icon;
            }
            return SettingsArtwork.find(page_name, get_page_icon(page_name)) ?? SettingsArtwork.GENERIC;
        }

        private string get_page_icon(string page_name) {
            switch (page_name) {
                case "network": return "network-wireless-symbolic";
                case NetworkPage.WIFI: case NetworkPage.WIRED: case NetworkPage.VPN:
                case NetworkPage.DYNAMIC: case NetworkPage.HOTSPOT:
                    return NetworkPage.section_icon(page_name);
                case "network-mobile": case "dev-modem": return "network-cellular-symbolic";
                case "network-esim": return "media-flash-symbolic";
                case "sharing": return "folder-remote-symbolic";
                case "apps": return "view-app-grid-symbolic";
                case "users": return "system-users-symbolic";
                case "accounts": return "avatar-default-symbolic";
                case "displays": return "video-display-symbolic";
                case "region": return "preferences-desktop-locale-symbolic";
                case "datetime": return "preferences-system-time-symbolic";
                case "desktop": return "preferences-desktop-wallpaper-symbolic";
                case "sound": return "audio-volume-high-symbolic";
                case "notifications": return "preferences-system-notifications-symbolic";
                case "hub": return "mail-inbox-symbolic";
                case "wellbeing": return "preferences-system-time-symbolic";
                case "safety": return "aegis-security-symbolic";
                case "profiles": return "focus-custom-symbolic";
                case "bluetooth": return "bluetooth-active-symbolic";
                case "connected-devices": return "phone-symbolic";
                case "printers": return "printer-symbolic";
                case "smart-home": return "go-home-symbolic";
                case "car": return "sinty-car-symbolic";
                case "keyboard": return "input-keyboard-symbolic";
                case Singularity.SidebarPages.PulsePage.PAGE: return "input-touchpad-symbolic";
                case "tablet": return "input-tablet-symbolic";
                case "developer": return "applications-engineering-symbolic";
                case "autostart": return "system-run-symbolic";
                case "privacy": return "preferences-system-privacy-symbolic";
                case "accessibility": return "preferences-desktop-accessibility-symbolic";
                case "plugins": return "emblem-system-symbolic";
                case "power": return "battery-full-charged-symbolic";
                case "performance": return "power-profile-performance-symbolic";
                case "agent": return "dialog-question-symbolic";
                case "updates": return "software-update-available-symbolic";
                case "system": return "computer-symbolic";
                case "sinty-key": return "drive-removable-media-symbolic";
                case "storage": return "drive-harddisk-symbolic";
                case "sinty-core": return "video-display-symbolic";
            }
            return "preferences-system-symbolic";
        }

        private string[] get_searchable_pages() {
            string[] pages = { "network", NetworkPage.WIFI, NetworkPage.WIRED, NetworkPage.VPN, NetworkPage.DYNAMIC,
                     NetworkPage.HOTSPOT, "sharing", "apps", "autostart", "privacy", "users", "accounts", "displays", "region", "datetime",
                     "desktop", "sound", "notifications", "hub", "profiles", "wellbeing", "safety", "bluetooth", "connected-devices", "printers", "smart-home", "car", "keyboard", Singularity.SidebarPages.PulsePage.PAGE, "tablet", "developer", "accessibility",
                     "plugins", "power", "performance", "agent", "updates", "system", "sinty-key", "sinty-core", "storage" };
            if (MobileNetwork.get_default().supported) pages += Singularity.SidebarPages.MobilePage.PAGE;
            return pages;
        }

        private void setup_settings_search() {
            search_entry = new SearchEntry();
            search_entry.placeholder_text = _("Search Settings");
            search_entry.margin_bottom = 8;
            search_entry.search_changed.connect(update_search_results);
            search_entry.changed.connect(() => {
                if (search_entry.text != "" && (search_entry.get_state_flags() & StateFlags.FOCUS_WITHIN) == 0) {
                    search_entry.grab_focus();
                    search_entry.set_position(-1);
                }
            });
            nav_box.append(search_entry);

            search_results_box = new Box(Orientation.VERTICAL, 4);
            search_results_box.visible = false;
            nav_box.append(search_results_box);

            // Type-ahead: start typing anywhere in the window to focus search.
            realize.connect(() => {
                var root = get_root();
                if (root is Sit.Widget)
                    search_entry.set_key_capture_widget((Sit.Widget) root);
            });
        }

        public async void warm_search_index() {
            foreach (string page_name in get_searchable_pages()) {
                if (_page_cache.has_key(page_name)) continue;
                build_page(page_name, false);
                GLib.Idle.add(warm_search_index.callback, GLib.Priority.LOW);
                yield;
            }
        }

        public Gee.List<SettingsEntry> settings_entries() {
            ensure_search_index();
            return _search_items.read_only_view;
        }

        public Gee.List<SettingsEntry> cached_settings_entries() {
            if (_page_cache.size != _cached_index_pages) {
                _search_items.clear();
                foreach (string page_name in get_searchable_pages()) {
                    var page = _page_cache[page_name] as SettingsPage;
                    if (page != null) collect_page_search_items(page_name, page);
                }
                _cached_items = new Gee.ArrayList<SettingsEntry>();
                _cached_items.add_all(_search_items);
                _cached_index_pages = _page_cache.size;
            }
            return _cached_items.read_only_view;
        }

        public void reveal_title(string page_name, string title) {
            string wanted = title.strip().down();
            foreach (var entry in settings_entries()) {
                if (entry.page_name == page_name && entry.widget != null && entry.title.down() == wanted) {
                    navigate_to(page_name);
                    highlight(entry, false);
                    return;
                }
            }
            navigate_to(page_name);
        }

        public void reveal(SettingsEntry entry, bool activate) {
            navigate_to(entry.page_name);
            if (entry.action != null) {
                entry.action.callback();
                return;
            }
            highlight(entry, activate);
        }

        public void reveal_widget(SettingsPage page, Widget target) {
            highlight_in(() => page, target, false);
        }

        private void highlight(SettingsEntry entry, bool activate) {
            if (entry.widget == null) return;
            highlight_in(() => _page_cache[entry.page_name] as SettingsPage, entry.widget, activate);
        }

        private delegate SettingsPage? PageLookup();

        private void highlight_in(owned PageLookup lookup, Widget target, bool activate) {
            int attempts = 0;
            Timeout.add(100, () => {
                var page = lookup();
                if (page == null) return Source.REMOVE;
                Graphene.Point point = Graphene.Point() { x = 0, y = 0 };
                bool placed = target.get_mapped()
                    && target.compute_point(page.content_box, Graphene.Point() { x = 0, y = 0 }, out point);
                var adjustment = page.scroller.vadjustment;
                bool ready = placed && adjustment.page_size > 0 && adjustment.upper >= point.y;
                if (!ready && ++attempts < 20) return Source.CONTINUE;
                if (placed) {
                    adjustment.value = double.min(double.max(point.y - 24, adjustment.lower),
                        adjustment.upper - adjustment.page_size);
                }
                target.add_css_class("settings-highlight");
                Timeout.add(1600, () => {
                    target.remove_css_class("settings-highlight");
                    return Source.REMOVE;
                });
                if (activate && target is Singularity.Widgets.ActionRow) {
                    ((Singularity.Widgets.ActionRow) target).activated();
                }
                return Source.REMOVE;
            });
        }

        private void ensure_search_index() {
            _search_items.clear();
            foreach (string page_name in get_searchable_pages()) {
                ensure_page_cached(page_name);
                if (!_page_cache.has_key(page_name)) continue;
                var page = _page_cache[page_name] as SettingsPage;
                if (page == null) continue;
                collect_page_search_items(page_name, page);
            }
        }

        private void ensure_page_cached(string page_name) {
            if (_page_cache.has_key(page_name)) return;
            build_page(page_name, false);
        }

        private void collect_page_search_items(string page_name, SettingsPage page) {
            string icon_name = get_page_icon(page_name);
            bool has_same_title_child = false;
            var row_entries = new Gee.HashMap<string, SettingsEntry>();

            foreach (Widget group_widget in page.get_groups()) {
                var group = group_widget as Singularity.Widgets.PreferencesGroup;
                if (group == null) continue;
                string group_title = group.title;
                if (group_title.down() == page.page_title.down()) has_same_title_child = true;
                if (group_title != "" && group_title.down() != page.page_title.down()) {
                    _search_items.add(new SettingsEntry(page_name, page.page_title, icon_name,
                        group_title, group.description, "", group));
                }
                foreach (Widget row_widget in group.get_rows()) {
                    var row = row_widget as Singularity.Widgets.ActionRow;
                    if (row == null) {
                        string? custom_title = row_widget.get_data<string>("settings-title");
                        if (custom_title != null) {
                            _search_items.add(new SettingsEntry(page_name, page.page_title, icon_name,
                                custom_title, row_widget.get_data<string>("settings-subtitle") ?? "",
                                group_title, row_widget));
                        }
                        continue;
                    }
                    if (row.get_data<bool>("settings-search-skip")) continue;
                    string row_title = row.title;
                    if (row_title == "") continue;
                    if (row_title.down() == page.page_title.down()) has_same_title_child = true;
                    var row_entry = new SettingsEntry(page_name, page.page_title, icon_name,
                        row_title, row.subtitle, group_title, row);
                    row_entries[row_title.down()] = row_entry;
                    _search_items.add(row_entry);
                }
            }

            for (Widget? child = page.content_box.get_first_child(); child != null; child = child.get_next_sibling()) {
                var welcome = child as Singularity.Widgets.WelcomePage;
                if (welcome == null) continue;
                for (int i = 0; i < welcome.action_count; i++) {
                    _search_items.add(welcome_action_entry(page_name, page, icon_name, welcome, i));
                }
            }
            foreach (var action in page.get_search_actions()) {
                var same_row = row_entries[action.title.down()];
                if (same_row != null) {
                    if (same_row.kind != SettingsEntryKind.TOGGLE) same_row.set_action(action);
                    continue;
                }
                var entry = new SettingsEntry(page_name, page.page_title, icon_name,
                    action.title, action.subtitle, "");
                entry.set_action(action);
                _search_items.add(entry);
            }

            if (!has_same_title_child) {
                _search_items.add(new SettingsEntry(page_name, page.page_title, icon_name,
                    page.page_title, "", ""));
            }
        }

        private SettingsEntry welcome_action_entry(string page_name, SettingsPage page, string icon_name,
                                                   Singularity.Widgets.WelcomePage welcome, int index) {
            var action = new SettingsSearchAction(welcome.get_action_label(index),
                welcome.get_action_description(index), () => welcome.trigger_action(index));
            var entry = new SettingsEntry(page_name, page.page_title, icon_name,
                action.title, action.subtitle, welcome.title, welcome);
            entry.set_action(action);
            return entry;
        }

        private int search_rank(SettingsEntry item, string query) {
            string title = item.title.down();
            if (title.has_prefix(query)) return 0;
            if (title.contains(query)) return 1;
            if (item.page_title.down().contains(query)) return 2;
            return 3;
        }

        private bool search_matches(SettingsEntry item, string query) {
            string haystack = "%s %s %s %s".printf(item.title, item.subtitle, item.group, item.page_title).down();
            return haystack.contains(query);
        }

        private void clear_search_results() {
            Widget? child = search_results_box.get_first_child();
            while (child != null) {
                Widget next = child.get_next_sibling();
                search_results_box.remove(child);
                child = next;
            }
        }

        private static bool hidden_entry(SettingsEntry item) {
            for (Widget? w = item.widget; w != null && !(w is SettingsPage); w = w.get_parent()) {
                if (!w.visible) return true;
            }
            return false;
        }

        private void update_search_results() {
            string query = search_entry.text.strip().down();
            clear_search_results();
            search_results_box.visible = query != "";
            quick_grid.visible = query == "";
            if (query == "") return;

            ensure_search_index();
            int count = 0;
            var seen = new Gee.HashSet<string>();
            var matches = new Gee.ArrayList<SettingsEntry>();
            foreach (var item in _search_items) {
                if (!hidden_entry(item) && search_matches(item, query)) matches.add(item);
            }
            var ranked = new Gee.ArrayList<SettingsEntry>();
            for (int rank = 0; rank < 4; rank++) {
                foreach (var item in matches) {
                    if (search_rank(item, query) == rank) ranked.add(item);
                }
            }
            foreach (var item in ranked) {
                string key = "%s|%s|%s|%s".printf(item.page_name, item.title.down(), item.subtitle.down(), item.group.down());
                if (seen.contains(key)) continue;
                seen.add(key);
                search_results_box.append(create_search_result_row(item));
                count++;
                if (count >= 12) break;
            }

            if (count == 0) {
                var empty = new Singularity.Widgets.StatusPage();
                empty.compact = true;
                empty.icon_name = "edit-find-symbolic";
                empty.title = _("No Results");
                empty.description = _("Try other words, or look through the list of settings.");
                var clear = new Button.with_label(_("Clear Search"));
                clear.add_css_class("pill");
                clear.clicked.connect(() => {
                    search_entry.text = "";
                    search_entry.grab_focus();
                });
                empty.child = clear;
                search_results_box.append(empty);
            }
        }

        private Widget create_search_result_row(SettingsEntry item) {
            var row = new Box(Orientation.HORIZONTAL, 10);
            row.add_css_class("sidebar-row");
            row.add_css_class("settings-search-result");

            var icon = new Image.from_icon_name(item.icon_name);
            icon.pixel_size = 18;
            row.append(icon);

            var labels = new Box(Orientation.VERTICAL, 2);
            labels.hexpand = true;
            var title = new Label(item.title);
            title.halign = Align.START;
            title.ellipsize = Pango.EllipsizeMode.END;
            labels.append(title);

            string path = item.group != "" ? "%s / %s".printf(item.page_title, item.group) : item.page_title;
            var sub = new Label(path);
            sub.add_css_class("dim-label");
            sub.halign = Align.START;
            sub.ellipsize = Pango.EllipsizeMode.END;
            labels.append(sub);
            row.append(labels);

            var gesture = new GestureClick();
            gesture.released.connect(() => {
                search_entry.text = "";
                reveal(item, item.kind == SettingsEntryKind.LAUNCH);
            });
            row.add_controller(gesture);
            return row;
        }

        private void notify_wallpaper_imported() {
            if (_page_cache.has_key("desktop")) {
                var desktop_page = _page_cache["desktop"] as DesktopPage;
                if (desktop_page != null) desktop_page.refresh_after_import();
            }
        }

        private Widget? build_page(string page_name, bool connect_navigation) {
            Widget? page = null;
            switch (page_name) {
                case "network": page = new NetworkPage(this); break;
                case "sinty-key": page = new Singularity.SidebarPages.SintyKeyPage(this); break;
                case "storage": page = new Singularity.SidebarPages.StoragePage(this); break;
                case "sinty-core": page = new Singularity.SidebarPages.SintyCorePage(this); break;
                case "network-mobile": page = new Singularity.SidebarPages.MobilePage(this); break;
                case "network-esim": page = new Singularity.SidebarPages.EsimPage(this); break;
                case "dev-modem": page = new Singularity.SidebarPages.ModemPage(this); break;
                case "sharing": page = new Singularity.SidebarPages.SharingPage(this); break;
                case "sharing-files": page = new Singularity.SidebarPages.FileSharingPage(this); break;
                case "sharing-media": page = new Singularity.SidebarPages.MediaSharingPage(this); break;
                case "sharing-remote": page = new Singularity.SidebarPages.RemoteDesktopPage(this); break;
                case "sharing-collab": page = new Singularity.SidebarPages.CollaborationPage(this); break;
                case "firewall": page = new Singularity.SidebarPages.FirewallPage(this); break;
                case "organization": page = new Singularity.SidebarPages.OrganizationPage(this); break;
                case "quick-unlock": page = new Singularity.SidebarPages.QuickUnlockPage(this, "users"); break;
                case "apps": page = new Singularity.SidebarPages.AppsPage(app, this); break;
                case "users": page = new Singularity.SidebarPages.UsersPage(this); break;
                case "accounts": page = new Singularity.SidebarPages.AccountsPage(this); break;
                case "displays": page = new Singularity.SidebarPages.DisplaysPage(this); break;
                case "region": page = new Singularity.SidebarPages.RegionPage(this); break;
                case "datetime": page = new Singularity.SidebarPages.DateTimePage(this); break;
                case "desktop": page = new DesktopPage(this); break;
                case "sound": page = new SoundPage(this); break;
                case "notifications": page = new Singularity.SidebarPages.NotificationSettingsPage(this); break;
                case "hub":
                    var hub_page = new Singularity.SidebarPages.HubPage(this);
                    hub_page.back_btn.visible = true;
                    hub_page.back_clicked.connect(() => navigate_to("notifications"));
                    page = hub_page;
                    break;
                case "wellbeing": page = new Singularity.SidebarPages.WellbeingPage(this); break;
                case "safety": page = new Singularity.SidebarPages.SafetyPage(this); break;
                case "profiles": page = new Singularity.SidebarPages.ProfilesPage(this); break;
                case "bluetooth": page = new Singularity.SidebarPages.BluetoothPage(this); break;
                case "connected-devices": page = new Singularity.SidebarPages.ConnectedDevicesPage(this); break;
                case "printers": page = new Singularity.SidebarPages.PrintersPage(this); break;
                case "smart-home": page = new Singularity.SidebarPages.HomePage(this); break;
                case "car": page = new Singularity.SidebarPages.CarPage(this); break;
                case "keyboard": page = new KeyboardPage(this); break;
                case Singularity.SidebarPages.PulsePage.PAGE: page = new Singularity.SidebarPages.PulsePage(this); break;
                case "tablet": page = new Singularity.SidebarPages.TabletPage(this); break;
                case "developer": page = new DeveloperPage(this); break;
                case "autostart": page = new Singularity.SidebarPages.AutostartPage(this); break;
                case "privacy": page = new Singularity.SidebarPages.PrivacyPage(this); break;
                case "accessibility": page = new Singularity.SidebarPages.AccessibilityPage(this); break;
                case "plugins": page = new Singularity.PluginsPage(this); break;
                case "power": page = new Singularity.SidebarPages.PowerPage(this); break;
                case "performance": page = new Singularity.SidebarPages.PerformancePage(this); break;
                case "agent": page = new Singularity.SidebarPages.AgentPage(this); break;
                case "updates": page = new Singularity.SidebarPages.UpdatesPage(this); break;
                case "system": page = new Singularity.SidebarPages.SystemPage(this); break;
                default:
                    if (page_name in NetworkPage.sections()) {
                        page = new NetworkPage(this, page_name);
                        break;
                    }
                    if (page_name == Singularity.SidebarPages.PrivacyLogPage.PAGE) {
                        page = new Singularity.SidebarPages.PrivacyLogPage(this);
                        break;
                    }
                    if (page_name.has_prefix("privacy-")) {
                        var category = Singularity.SidebarPages.PrivacyCategory.find(page_name.substring(8));
                        if (category != null) page = new Singularity.SidebarPages.PrivacyCategoryPage(this, category);
                    }
                    break;
                case "wallpaper-browser":
                    page = new Singularity.Shell.WallpaperProviderBrowserPage(this);
                    var browser = page as Singularity.Shell.WallpaperProviderBrowserPage;
                    if (browser != null)
                        browser.imported.connect(notify_wallpaper_imported);
                    break;
            }

            if (page == null) return null;

            var sp = page as SettingsPage;
            if (sp != null) {
                sp.show_top_spacer(split_mode && !folded);
                if (split_mode && is_top_level_page(page_name)) {
                    sp.back_btn.visible = false;
                } else {
                    sp.back_btn.visible = true;
                    // This drill-down page returns to Desktop, not Settings home.
                    if (page_name != "wallpaper-browser" && !page_name.has_prefix("privacy-")
                            && !page_name.has_prefix("sharing-") && !page_name.has_prefix("network-")
                            && page_name != "firewall" && page_name != "quick-unlock" && page_name != "organization"
                            && page_name != Singularity.SidebarPages.PulsePage.PAGE) {
                        sp.back_clicked.connect(() => { go_home(); });
                    }
                }
                sp.adaptive_back_btn.clicked.connect(() => {
                    main_stack.visible_child_name = "sidebar";
                });
            }

            var settings_page = page as SettingsPage;
            if (settings_page != null) {
                settings_page.show_artwork(page_artwork(page_name, settings_page));
            }
            settings_stack.add_named(page, page_name);
            _page_cache[page_name] = page;
            return page;
        }

        public void navigate_to(string page_name) {
            Widget? page = null;

            // Reuse cached pages - they self-update via GSettings listeners.
            if (_page_cache.has_key(page_name)) {
                page = _page_cache[page_name];
                // Re-add to stack if it was removed (e.g. by go_home cleanup).
                if (settings_stack.get_child_by_name(page_name) == null) {
                    settings_stack.add_named(page, page_name);
                }
            } else {
                page = build_page(page_name, true);
            }

            if (page != null) {
                // Update adaptive back button visibility - folded state may have changed.
                var sp = page as SettingsPage;
                if (sp != null) sp.adaptive_back_btn.visible = folded;
            }

            settings_stack.visible_child_name = page_name;
            if (folded) main_stack.visible_child_name = "content";
        }

        public void open_subpage(Widget page, string name) {
            if (settings_stack.get_child_by_name(name) != null) {
                settings_stack.remove(settings_stack.get_child_by_name(name));
            }
            var sp = page as SettingsPage;
            if (sp != null) {
                sp.adaptive_back_btn.visible = folded;
                sp.adaptive_back_btn.clicked.connect(() => {
                    main_stack.visible_child_name = "sidebar";
                });
            }
            settings_stack.add_named(page, name);
            settings_stack.visible_child_name = name;
            if (folded) main_stack.visible_child_name = "content";
        }

        public string current_page_name {
            owned get { return settings_stack.visible_child_name ?? ""; }
        }

        public void show_page_name(string name) {
            if (name == "" || settings_stack.get_child_by_name(name) == null) return;
            settings_stack.visible_child_name = name;
            if (folded) main_stack.visible_child_name = "content";
        }

        public void focus_search() {
            if (search_entry != null) search_entry.grab_focus();
        }

        public void go_home() {
            if (search_entry != null) search_entry.text = "";
            if (split_mode) {
                if (folded) main_stack.visible_child_name = "sidebar";
                else navigate_to("desktop");
            } else {
                // For non-split mode: just go back to the home list.
                // Cached pages stay in the stack (hidden) - no need to remove them.
                settings_stack.visible_child_name = "home";
            }
        }

        public string[] all_pages() {
            return nav_pages();
        }

        public bool history_back() {
            int previous = history_index - 1;
            if (previous < 0 || settings_stack.get_child_by_name(history[previous]) == null) return false;
            history_index = previous;
            restoring_history = true;
            show_page_name(history[previous]);
            restoring_history = false;
            return true;
        }

        public void forget_history() {
            history.clear();
            history_index = -1;
        }

        public string page_title(string page) {
            return nav_title(page);
        }

        public string page_icon(string page) {
            return get_page_icon(page);
        }

        // Show or hide the Developer nav row to match the developer-mode toggle.
        private string[] nav_pages() {
            string[] pages = { "network", "sharing", "apps", "autostart", "privacy", "users", "accounts", "displays",
                               "region", "datetime", "desktop", "sound", "notifications", "profiles", "wellbeing", "safety", "bluetooth",
                               "connected-devices", "printers", "smart-home", "car", "keyboard", "tablet", "accessibility", "plugins",
                               "power", "performance", "updates", "storage", "system" };
            if (_desktop_settings.get_boolean("developer-mode")) pages += "developer";
            if (AgentConfig.available()) pages += "agent";
            if (Singularity.SintyKey.Client.installed()) pages += "sinty-key";
            return pages;
        }

        private string nav_title(string page) {
            switch (page) {
                case "network": return _("Network");
                case "sharing": return _("Sharing");
                case "apps": return _("Apps");
                case "autostart": return _("Autostart");
                case "privacy": return _("Privacy");
                case "users": return _("Users");
                case "accounts": return _("Online Accounts");
                case "displays": return _("Displays");
                case "region": return _("Region & Language");
                case "datetime": return _("Date & Time");
                case "desktop": return _("Desktop");
                case "sound": return _("Sound");
                case "notifications": return _("Notifications");
                case "hub": return _("Hub");
                case "wellbeing": return _("Wellbeing");
                case "safety": return _("Safety");
                case "profiles": return _("Profiles");
                case "bluetooth": return _("Bluetooth");
                case "connected-devices": return _("Connected Devices");
                case "printers": return _("Printers");
                case "smart-home": return _("Home");
                case "car": return _("Car");
                case "keyboard": return _("Keyboard");
                case Singularity.SidebarPages.PulsePage.PAGE: return _("Pulse Gestures");
                case "tablet": return _("Graphics Tablet");
                case "developer": return _("Developer");
                case "accessibility": return _("Accessibility");
                case "plugins": return _("Plugins");
                case "power": return _("Power");
                case "performance": return _("Performance");
                case "agent": return _("Sinty AI");
                case "updates": return _("Updates");
                case "system": return _("System");
                case "sinty-key": return _("Sinty Key");
                case "storage": return _("Storage");
            }
            return page;
        }

        private void rebuild_nav() {
            var pages = new Gee.ArrayList<string>.wrap(nav_pages());
            pages.sort((a, b) => strcmp(nav_title(a).collate_key(), nav_title(b).collate_key()));
            for (Widget? c = nav_list.get_first_child(); c != null; c = nav_list.get_first_child()) nav_list.remove(c);
            foreach (string page in pages) nav_list.append(create_settings_row(nav_title(page), get_page_icon(page), page));
            rebuild_quick();
        }

        private void rebuild_quick() {
            for (Widget? c = quick_grid.get_first_child(); c != null; c = quick_grid.get_first_child()) quick_grid.remove(c);
            var usage = SettingsGuard.value(_desktop_settings, "settings-page-usage", "a{si}");
            var counts = new Gee.HashMap<string, int>();
            var available = new Gee.HashSet<string>();
            foreach (string page in nav_pages()) available.add(page);
            var iter = usage.iterator();
            string name;
            int count;
            while (iter.next("{si}", out name, out count)) {
                if (available.contains(name)) counts[name] = count;
            }
            var ranked = new Gee.ArrayList<string>();
            ranked.add_all(counts.keys);
            ranked.sort((a, b) => counts[b] != counts[a] ? counts[b] - counts[a] : strcmp(a, b));
            foreach (string page in new string[] { "network", "sound", "displays", "power" }) {
                if (!ranked.contains(page) && available.contains(page)) ranked.add(page);
            }
            for (int i = 0; i < 4 && i < ranked.size; i++) {
                string page = ranked[i];
                var tile = new Singularity.Widgets.QuickSettingTile(nav_title(page), get_page_icon(page));
                tile.auto_toggle = false;
                tile.hexpand = true;
                tile.clicked.connect(() => {
                    navigate_to(page);
                    count_use(page);
                });
                quick_grid.attach(tile, i % 2, i / 2);
            }
        }

        private void count_use(string page) {
            if (!is_top_level_page(page)) return;
            var builder = new VariantBuilder(new VariantType("a{si}"));
            var iter = SettingsGuard.value(_desktop_settings, "settings-page-usage", "a{si}").iterator();
            string name;
            int count;
            bool found = false;
            while (iter.next("{si}", out name, out count)) {
                if (name == page) {
                    count++;
                    found = true;
                }
                builder.add("{si}", name, count);
            }
            if (!found) builder.add("{si}", page, 1);
            SettingsGuard.store(_desktop_settings, "settings-page-usage", builder.end());
        }

        private Widget create_settings_row(string label, string icon_name, string target_page) {
            var row = new Box(Orientation.HORIZONTAL, 12);
            row.add_css_class("sidebar-row");
            var icon = new Image.from_icon_name(icon_name);
            icon.pixel_size = 20;
            row.append(icon);
            var lbl = new Label(label);
            lbl.hexpand = true;
            lbl.halign = Align.START;
            row.append(lbl);
            var arrow = new Image.from_icon_name("go-next-symbolic");
            arrow.add_css_class("dim-label");
            arrow.pixel_size = 16;
            row.append(arrow);
            var gesture = new GestureClick();
            gesture.released.connect(() => {
                navigate_to(target_page);
                count_use(target_page);
            });
            row.add_controller(gesture);
            return row;
        }
    }

    public enum SettingsEntryKind {
        TOGGLE,
        LAUNCH,
        REVEAL
    }

    public class SettingsEntry : Object {
        public string page_name;
        public string page_title;
        public string icon_name;
        public string title;
        public string subtitle;
        public string group;
        public weak Widget? widget;
        public SettingsEntryKind kind;
        public SettingsSearchAction? action;

        public SettingsEntry(string page_name, string page_title, string icon_name,
                             string title, string subtitle, string group, Widget? widget = null) {
            this.page_name = page_name;
            this.page_title = page_title;
            this.icon_name = icon_name;
            this.title = title;
            this.subtitle = subtitle;
            this.group = group;
            this.widget = widget;
            kind = kind_of(widget);
        }

        private static SettingsEntryKind kind_of(Widget? widget) {
            if (widget is Singularity.Widgets.SwitchRow) return SettingsEntryKind.TOGGLE;
            if (widget is Singularity.Widgets.ExpanderRow || widget is Singularity.Widgets.SpinRow
                    || widget is Singularity.Widgets.EntryRow || !(widget is Singularity.Widgets.ActionRow)) {
                return SettingsEntryKind.REVEAL;
            }
            uint signal_id = Signal.lookup("activated", typeof(Singularity.Widgets.ActionRow));
            ulong handler = SignalHandler.find(widget, SignalMatchType.ID, signal_id, 0, null, null, null);
            return handler != 0 ? SettingsEntryKind.LAUNCH : SettingsEntryKind.REVEAL;
        }

        public void set_action(SettingsSearchAction action) {
            this.action = action;
            kind = SettingsEntryKind.LAUNCH;
        }

        public Switch? toggle() {
            var row = widget as Singularity.Widgets.SwitchRow;
            return row != null ? row.switch_btn : null;
        }
    }
}

