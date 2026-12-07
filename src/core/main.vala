using Gtk;

// glibc allocator tuning: the shell runs many threads (Mesa + GLib pools), so
// cap malloc arenas to keep heap fragmentation from being pinned in the process.
[CCode (cname = "mallopt", cheader_filename = "malloc.h")]
extern int c_mallopt (int param, int value);
[CCode (cname = "malloc_trim", cheader_filename = "malloc.h")]
extern int c_malloc_trim (size_t pad);

namespace Singularity {
    // M_ARENA_MAX = -8 (malloc.h); cap at 2 arenas.
    public void cap_malloc_arenas () {
        c_mallopt (-8, 2);
    }
    // Return freed heap pages to the OS after large, bursty operations.
    public void trim_heap () {
        c_malloc_trim (0);
    }
}

public class SingularityApp : Singularity.ShellApplication, Singularity.Shell.ShellService {
    public const string VERSION = "0.1.6";

    public SingularityApp() {
        base("dev.sinty.desktop", ApplicationFlags.FLAGS_NONE);
    }

    protected override void startup() {
        base.startup();
        Singularity.ShellSealedLog.watch(this);
        Singularity.InputMethodService.keep_local_input();
        new GLib.Settings("dev.sinty.desktop").set_boolean("bar-layout-edit-mode", false);
    }

    private GLib.Settings settings;
    private GLib.Settings? interface_settings = null;
    private List<Singularity.Background> backgrounds = new List<Singularity.Background>();
    private Singularity.Overview? overview = null;
    private Singularity.AppMenu? app_menu = null;
    private Singularity.WorkspaceOverview? workspace_overview = null;
    private Gee.HashMap<Gdk.Monitor, Singularity.WorkspaceOverview> monitor_workspace_overviews =
        new Gee.HashMap<Gdk.Monitor, Singularity.WorkspaceOverview>();
    private Gee.ArrayList<Singularity.WorkspaceOverview> gesture_workspace_overviews =
        new Gee.ArrayList<Singularity.WorkspaceOverview>();
    private bool workspace_overviews_closing = false;
    private Singularity.Overview? gesture_launcher_overview = null;
    private bool gesture_launcher_menu = false;
    private Singularity.ShellSurfaceProvider? gesture_launcher_claim = null;
    private Singularity.ShellSurfaceProvider? gesture_workspace_claim = null;
    private Gee.HashSet<GLib.Object> tiling_layout_holds =
        new Gee.HashSet<GLib.Object>();
    private Singularity.Panel panel;
    private Singularity.Dock dock;
    private Singularity.SessionRecovery? session_recovery = null;
    private List<Singularity.Panel> secondary_panels = new List<Singularity.Panel>();
    private List<Singularity.Dock> secondary_docks = new List<Singularity.Dock>();
    private HashTable<unowned Singularity.Panel, Singularity.Overview> secondary_overviews =
        new HashTable<unowned Singularity.Panel, Singularity.Overview>(direct_hash, direct_equal);
    // Tracks which panel is "active" (last focused window on its monitor)
    private unowned Singularity.Panel? last_active_panel = null;
    private bool secondary_monitor_connected = false;
    private bool secondary_update_pending = false;
    private uint _last_monitor_count = 0;
    public Singularity.Sidebar? sidebar = null;
    private Singularity.NotificationDisplay? notification_display = null;
    private Singularity.MediaPlaybackGuard? media_guard = null;
    private Singularity.EventReminders? event_reminders = null;
    private Singularity.AccountAlerts? account_alerts = null;
    private Singularity.SintyKey.Alerts? key_alerts = null;
    private Singularity.DriveHealthAlerts? drive_alerts = null;
    private Singularity.RunDialog? run_dialog = null;
    private Singularity.EmojiPicker? emoji_picker = null;
    private Singularity.AegisDialog? aegis_dialog = null;
    private Singularity.ClipboardPopup? clipboard_popup = null;
    private Singularity.OnScreenKeyboard? screen_keyboard = null;
    private Singularity.ScreenKeyboardService? screen_keyboard_service = null;
    private Singularity.SettingsWindow? settings_window = null;
    private Singularity.BarLayoutEditOverlay? bar_layout_edit_overlay = null;
    private Singularity.AppSwitcher? app_switcher = null;
    private Gee.HashMap<Gdk.Monitor, Singularity.WorkspaceSwitchFeedback> workspace_switch_feedbacks =
        new Gee.HashMap<Gdk.Monitor, Singularity.WorkspaceSwitchFeedback>();
    private bool icon_theme_probe_done = false;
    public Singularity.DesktopIcons? desktop_icons = null;
    public Singularity.PreviewManager preview_manager;
    public Singularity.TilingManager tiling_manager;
    private Singularity.AppMenuRegistrar menu_registrar;
    private bool _push_ws_pending = false;
    public Singularity.HotCornerManager? hot_corner_manager = null;
    private Singularity.DebugHudWindow? _debug_hud = null;
    private Singularity.DevtoolsOverlay? _devtools_overlay = null;

    protected override void activate() {
        // SIGUSR1 = restart: exit cleanly so the wrapper script restarts us
        GLib.Unix.signal_add(Posix.Signal.USR1, () => {
            Singularity.SystemMonitor.get_default().notifications.save_now();
            Process.exit(0);
            return GLib.Source.REMOVE;
        });

        // The brand GTK and icon themes are pinned by ShellApplication.startup
        // (shared with regular apps via StyleManager.pin_brand_themes), so the
        // shell only needs to load its style here.
        Singularity.Style.StyleManager.get_default().load_theme();
        settings = new GLib.Settings("dev.sinty.desktop");
        Singularity.HandControlManager.get_default();
        settings.changed["bar-layout-edit-mode"].connect(sync_bar_layout_edit_mode);
        var settings_source = GLib.SettingsSchemaSource.get_default();
        if (settings_source != null
                && settings_source.lookup("org.gnome.desktop.interface", true) != null) {
            interface_settings = new GLib.Settings("org.gnome.desktop.interface");
            interface_settings.changed.connect((key) => {
                if (key == "cursor-size") {
                    apply_cursor_theme();
                    apply_x_font_settings();
                } else if (key == "font-antialiasing" || key == "font-hinting"
                        || key == "font-rgba-order" || key == "font-name"
                        || key == "text-scaling-factor") {
                    apply_x_font_settings();
                }
            });
        }

        // Qt exports its global menu through the X11 registrar path.
        if (settings.get_boolean("global-menu-enabled")) {
            Environment.set_variable("QT_QPA_PLATFORM", "xcb;wayland", true);
        } else {
            Environment.set_variable("QT_QPA_PLATFORM", "wayland", false);
        }

        settings.changed["accent-color"].connect(() => {
            update_accent_color();
        });
        settings.changed["custom-accent-color"].connect(() => {
            if (settings.get_string("accent-color") == "custom") {
                update_accent_color();
            }
        });
        settings.changed["window-border-width"].connect(() => {
            apply_labwc_theme(Singularity.Style.ThemeMode.get_default().app_dark());
        });
        settings.changed["background-picture-uri"].connect(() => {
            if (settings.get_string("accent-color") == "wallpaper") {
                update_accent_color();
            } else {
                persist_user_appearance();
            }
        });
        Singularity.Style.ThemeMode.get_default().changed.connect(() => {
            update_theme_mode();
        });
        settings.changed["singularity-theme"].connect(() => {
            Singularity.Style.StyleManager.get_default().load_user_theme(
                settings.get_string("singularity-theme"));
        });
        Idle.add(() => {
            update_accent_color();
            update_theme_mode();
            Singularity.Style.StyleManager.get_default().load_user_theme(
                settings.get_string("singularity-theme"));
            return Source.REMOVE;
        });

#if DEBUG
        // Optional debug: probe icon rendering by switching to Adwaita for 1s
        if (GLib.Environment.get_variable("SINGULARITY_ICON_THEME_PROBE") == "1" && !icon_theme_probe_done) {
            icon_theme_probe_done = true;
            var gtk_settings = Gtk.Settings.get_default();
            if (gtk_settings != null) {
                string original_icon_theme = gtk_settings.gtk_icon_theme_name;
                message("DEBUG: Icon theme probe: switching to Adwaita for 1s (was '%s')", original_icon_theme);
                gtk_settings.gtk_icon_theme_name = "Adwaita";
                GLib.Timeout.add(1000, () => {
                    gtk_settings.gtk_icon_theme_name = original_icon_theme;
                    message("DEBUG: Icon theme probe: restored '%s'", original_icon_theme);
                    return GLib.Source.REMOVE;
                });
            }
        }
#endif

        var display = Gdk.Display.get_default();
        if (display != null) {
            var icon_theme = Gtk.IconTheme.get_for_display(display);
            var build_icons_path = GLib.Environment.get_current_dir() + "/build/share/icons";
            if (FileUtils.test(build_icons_path, FileTest.IS_DIR)) {
                icon_theme.add_search_path(build_icons_path);
            }
        }

        apply_icon_theme();
        settings.changed["icon-theme"].connect(apply_icon_theme);
        apply_x_font_settings();
        apply_cursor_theme();
        settings.changed["cursor-theme"].connect(() => {
            apply_cursor_theme();
            apply_x_font_settings();
        });
        if (settings.settings_schema.has_key(Singularity.Runtime.FILE_HISTORY_KEY)) {
            settings.changed[Singularity.Runtime.FILE_HISTORY_KEY].connect(sync_file_history);
            sync_file_history();
        }
        Singularity.AppSystem.get_default();
        Singularity.wayland_set_desktop_gesture_callback(
            on_desktop_gesture, this);
        // Launch the user's autostart entries once the session has settled
        // (bus, portals); nothing else in the shell did this before (#170).
        if (Singularity.SafeMode.get_default().allows(
                Singularity.SafeFeature.AUTOSTART)) {
            Timeout.add_seconds(1, () => {
                launch_autostart_apps();
                launch_first_run_tour();
                return Source.REMOVE;
            });
        }
        var cal_manager = Singularity.Calendar.CalendarManager.get_default();
        Singularity.Calendar.LocalProvider.register_all(cal_manager);
        Singularity.Calendar.WebCalendarProvider.register_all(cal_manager);
        Singularity.LidManager.get_default();
        Singularity.FoldManager.get_default();
        Singularity.OrientationManager.get_default();
        Singularity.IdleInhibitors.get_default().start();
        Singularity.IdleManager.get_default().start();
        Singularity.LogindLock.start();
        Singularity.ScreenTimeTracker.get_default().start();
        Singularity.SystemMonitor.get_default().night_light.refresh();
        Singularity.ParentalEnforcer.get_default().start();
        Singularity.KioskMode.get_default().start();
        Singularity.PowerKeyManager.get_default();
        Singularity.AccessibilityFeedback.get_default();
        var osd_audio = Singularity.SystemMonitor.get_default().audio;
        Singularity.AppAudio.get_default().follow_calls(Singularity.SystemMonitor.get_default().call_monitor);
        Singularity.Privacy.Guard.get_default().revoked.connect((app_id, category, reason) => {
            if (reason != "unused") return;
            var guard = Singularity.Privacy.Guard.get_default();
            var hints = new HashTable<string, Variant>(str_hash, str_equal);
            Singularity.SystemMonitor.get_default().notifications.notify(_("Privacy"), 0, "preferences-system-privacy-symbolic",
                _("Permission Removed from %s").printf(guard.label(app_id)),
                _("%s was not used for 30 days. The app will ask again next time.").printf(
                    Singularity.SidebarPages.PermissionRows.category_title(category)),
                {}, hints, -1);
        });
        Singularity.Privacy.Guard.get_default().start();
        osd_audio.external_volume_changed.connect(() => {
            Singularity.VolumeOsd.show(osd_audio);
        });
        event_reminders = new Singularity.EventReminders();
        Singularity.Crash.Reporter.get_default().start();
        Timeout.add_seconds(3, () => {
            ensure_online_calendars();
            account_alerts = new Singularity.AccountAlerts();
            account_alerts.open_requested.connect((page) => open_settings_page(page));
            key_alerts = new Singularity.SintyKey.Alerts();
            key_alerts.open_requested.connect((page) => open_settings_page(page));
            drive_alerts = new Singularity.DriveHealthAlerts();
            drive_alerts.open_requested.connect((page) => open_settings_page(page));
            var updates_scheduler = Singularity.UpdatesScheduler.get_default();
            updates_scheduler.open_requested.connect((page) => open_settings_page(page));
            updates_scheduler.start();
            Singularity.AppPause.get_default().start();
            Singularity.AppLifecycle.get_default().start();
            Singularity.BatteryRefresh.get_default().start();
            Singularity.AppIoClasses.get_default().start();
            return Source.REMOVE;
        });
        Bus.own_name(
            BusType.SESSION,
            "org.freedesktop.Notifications",
            BusNameOwnerFlags.NONE,
            (conn) => {
                try {
                    conn.register_object<Singularity.NotificationManager>(
                        "/org/freedesktop/Notifications",
                        Singularity.SystemMonitor.get_default().notifications
                    );
                } catch (IOError e) {
                    warning("Failed to register Notification Service: %s", e.message);
                }
            },
            () => {},
            () => { warning("Lost name org.freedesktop.Notifications"); }
        );
        Singularity.FocusService.export();
        Singularity.OneTimeCodeService.get_default().export();
        Singularity.ProjectionService.get_default().export();
        if (Singularity.SoftwareBrightness.init((data) => Singularity.BrightnessManager.get_default().reset_software(), null)) {
            Singularity.BrightnessManager.get_default().set_software_backend((connector, fraction) =>
                Singularity.SoftwareBrightness.set(connector, (uint32) (fraction * 1000.0 + 0.5)));
        }
        Singularity.ProfileAreas.get_default().start();
        Singularity.NotificationLockService.export(Singularity.SystemMonitor.get_default().notifications);

        // Fan notifications out to plugins so they can react (e.g. Telegram
        // dock-bubble plugin) without each one re-implementing the daemon.
        var _nm = Singularity.SystemMonitor.get_default().notifications;
        _nm.new_notification.connect(
            (id, app_name, summary, body, icon, actions) => {
                Singularity.PluginManager.get_default().get_context()
                    .emit_notification(id, app_name, summary,
                        Singularity.OneTimeCodeService.get_default().safe_text(id, body), icon);
            });
        Singularity.PluginManager.get_default().get_context()
            .notification_dismiss_requested.connect((id) => {
                _nm.close_notification(id);
            });
        // Mirror "notification closed" events out to plugins so they can
        // keep their derived state in sync (e.g. the messaging-dock plugin
        // decrements unread counts when the user clears notifications).
        _nm.notification_closed.connect((id, reason) => {
            Singularity.PluginManager.get_default().get_context()
                .emit_notification_closed(id, reason);
        });

        // Register Global Menu Registrar. When the global menu is disabled we
        // do not own this name, so apps find no menu host and keep their own
        // in-window menu bar instead (#146). Takes effect on next login.
        if (settings.get_boolean("global-menu-enabled")) {
            menu_registrar = new Singularity.AppMenuRegistrar();
            Bus.own_name(
                BusType.SESSION,
                "com.canonical.AppMenu.Registrar",
                BusNameOwnerFlags.NONE,
                (conn) => {
                    try {
                        conn.register_object<Singularity.AppMenuRegistrar>(
                            "/com/canonical/AppMenu/Registrar",
                            menu_registrar
                        );
                    } catch (IOError e) {
                        warning("Failed to register AppMenu Registrar: %s", e.message);
                    }
                },
                () => {},
                () => { warning("Lost name com.canonical.AppMenu.Registrar"); }
            );
        }

        tiling_manager = new Singularity.TilingManager(
            Singularity.AppSystem.get_default());
        setup_backgrounds();
        hot_corner_manager = new Singularity.HotCornerManager(this);
        hot_corner_manager.overview_triggered.connect(() => toggle_overview());
        hot_corner_manager.workspaces_triggered.connect(() => toggle_workspace_overview());
        hot_corner_manager.settings_triggered.connect(() => {
            if (Singularity.KioskMode.get_default().active) return;
            ensure_sidebar();
            sidebar.toggle_system();
        });
        var surfaces = Singularity.ShellSurfaceRegistry.get_default();
        // A plugin can claim the panel / dock role and replace the built-in.
        bool want_panel = Singularity.FormShell.wants_panel();
        if (want_panel && !surfaces.is_claimed(Singularity.ShellRole.PANEL)) {
            panel = new Singularity.Panel(this);
            hot_corner_manager.attach_to_panel(panel);
        } else if (want_panel) {
            activate_shell_surface(Singularity.ShellRole.PANEL);
        }
        bool want_dock = Singularity.FormShell.wants_dock();
        if (want_dock && !surfaces.is_claimed(Singularity.ShellRole.DOCK)) {
            dock = new Singularity.Dock(this);
            hot_corner_manager.attach_to_dock(dock);
            Singularity.DebugManager.get_default().dock_inspect = dock;
        } else if (want_dock) {
            activate_shell_surface(Singularity.ShellRole.DOCK);
        }
        notification_display = new Singularity.NotificationDisplay(this);
        setup_form_shell();
        sync_workspace_switch_feedbacks();
        settings.changed["screen-keyboard-enabled"].connect(sync_screen_keyboard);
        Singularity.FormFactor.get_default().changed.connect(() => sync_screen_keyboard());
        settings.changed["mono-audio"].connect(() => {
            Singularity.SystemMonitor.get_default().audio.set_mono(settings.get_boolean("mono-audio"));
        });
        Singularity.SystemMonitor.get_default().audio.set_mono(settings.get_boolean("mono-audio"));
        Singularity.Widgets.MediaPlayerCard.stream_control = new Singularity.ShellMediaStreamControl(Singularity.SystemMonitor.get_default().audio);
        Singularity.EqualizerManager.get_default();
        media_guard = new Singularity.MediaPlaybackGuard();
        sync_screen_keyboard();
        screen_keyboard_service = new Singularity.ScreenKeyboardService(() => {
            if (screen_keyboard == null) screen_keyboard = new Singularity.OnScreenKeyboard(this);
            screen_keyboard.present();
            return screen_keyboard;
        }, () => sync_screen_keyboard());
        screen_keyboard_service.own_bus();
        Singularity.InputMethodService.get_default().start();
        Singularity.Dictation.DictationBus.export();
        Gdk.Display.get_default().get_monitors().items_changed.connect(() => {
            Idle.add(() => {
                sync_workspace_switch_feedbacks();
                return Source.REMOVE;
            });
        });
        setup_shell_monitor_listener();
        setup_secondary_surfaces();
        setup_entrance();

        // Session recovery: snapshot windows on session end; offer to reopen
        // them (via a dialog) at the next login.
        if (Singularity.SafeMode.get_default().allows(
                Singularity.SafeFeature.SESSION_RESTORE)) {
            session_recovery = new Singularity.SessionRecovery();
            Singularity.SessionManager.get_default().session_ending.connect(() => {
                session_recovery.capture();
            });
            maybe_offer_session_restore();
        }

        // Deferred non-critical module creation
        Idle.add(() => {
            update_desktop_icons();
            preview_manager = new Singularity.PreviewManager(this);
            var _resources = Singularity.SystemMonitor.get_default().resources;
            _resources.alert.connect((summary, body, icon) => {
                var mgr = Singularity.SystemMonitor.get_default().notifications;
                uint nid = mgr.next_id++;
                mgr.new_notification(nid, "Singularity", summary, body, icon, new string[0]);
            });
            _resources.start();
            // Pre-warm widget modules (dlopen) at login so the first overview
            // open isn't stalled loading them.
            if (Singularity.SafeMode.get_default().allows(
                    Singularity.SafeFeature.CUSTOM_WIDGETS))
                Singularity.OverviewWidgetRegistry.get_default().load_manifests();
            // Pre-create the search manager so the file provider's Tracker
            // connection is established at login, not on the first search.
            Singularity.SearchManager.get_default();
            Singularity.NowPlayingCache.get_default();
            // Do not change persisted wallpaper state during safe-mode recovery.
            if (Singularity.SafeMode.get_default().allows(
                    Singularity.SafeFeature.AUTOSTART))
                Singularity.WallpaperManager.get_default().start_rotation();
            // Once the startup allocation storm (GL shader compile, icon and
            // theme loading) has settled, hand the freed pages back to the OS.
            GLib.Timeout.add_seconds(10, () => {
                Singularity.trim_heap();
                return GLib.Source.REMOVE;
            });
            return Source.REMOVE;
        });
        settings.changed["show-desktop-icons"].connect(() => {
            update_desktop_icons();
        });

        // Wire DebugManager references for use from the Developer page
        var dbg = Singularity.DebugManager.get_default();
        dbg.hot_corner_manager = hot_corner_manager;
        dbg.tiling_manager = tiling_manager;

        // HUD is created lazily the first time it's toggled on
        dbg.notify["hud-visible"].connect(() => {
            if (dbg.hud_visible) {
                if (_debug_hud == null)
                    _debug_hud = new Singularity.DebugHudWindow(this);
                _debug_hud.present ();
                _debug_hud.start_updates ();
            } else if (_debug_hud != null) {
                _debug_hud.hide ();
                _debug_hud.stop_updates ();
            }
        });

        // DevTools overlay is created lazily the first time it's toggled on
        dbg.notify["devtools-visible"].connect(() => {
            if (dbg.devtools_visible) {
                if (_devtools_overlay == null)
                    _devtools_overlay = new Singularity.DevtoolsOverlay(this);
                _devtools_overlay.present ();
            } else if (_devtools_overlay != null) {
                _devtools_overlay.hide ();
            }
        });

         Singularity.AppSystem.get_default().set_registrar(menu_registrar);
        Idle.add(() => {
            ensure_global_menu_support();
            return Source.REMOVE;
        });
        apply_window_management_settings();
        Singularity.SystemMonitor.get_default().shortcuts.launcher_triggered.connect(() => {
            toggle_overview();
        });
        Singularity.SystemMonitor.get_default().shortcuts.launcher_hide_triggered.connect(() => {
            hide_overview();
        });
        Singularity.SystemMonitor.get_default().shortcuts.workspace_overview_triggered.connect(() => {
            toggle_workspace_overview();
        });
        Singularity.SystemMonitor.get_default().shortcuts.workspace_overview_hide_triggered.connect(() => {
            close_workspace_overviews();
        });
        Singularity.SystemMonitor.get_default().shortcuts.run_command_triggered.connect(() => {
            ensure_run_dialog();
            run_dialog.toggle();
        });
        Singularity.SystemMonitor.get_default().shortcuts.agent_triggered.connect(() => {
            if (!Singularity.AgentConfig.configured()) return;
            ensure_run_dialog();
            run_dialog.toggle_ai();
        });
        Singularity.SystemMonitor.get_default().shortcuts.agent_voice_triggered.connect(() => {
            if (!Singularity.AgentConfig.configured() || !Singularity.AgentConfig.flag("voice", true)) return;
            ensure_run_dialog();
            run_dialog.voice_ai();
        });
        Singularity.AgentConfirmations.start(this);
        Singularity.ClipboardHistory.get_default().start();
        Singularity.StageManager.get_default().start(this);
        Singularity.NearbyBridge.get_default().start();
        Singularity.Shell.EdgeApproach.get_default(this);
        Singularity.Shell.RemotePointer.get_default(this);
        Singularity.Shell.EdgeChooser.start(this);
        Singularity.Shell.MoveCard.start(this);
        Singularity.SnapController.get_default().start(this);
        Singularity.SystemMonitor.get_default().shortcuts.clipboard_history_triggered.connect(() => {
            if (clipboard_popup == null) clipboard_popup = new Singularity.ClipboardPopup(this);
            clipboard_popup.toggle();
        });
        Singularity.ShortcutCheatsheet.setup(this);
        Singularity.PulseService.setup(this);
        Singularity.GameOverlay.setup(this);
        Singularity.SignInConfirm.setup(this);
        Singularity.SystemMonitor.get_default().shortcuts.emoji_picker_triggered.connect(() => {
            ensure_emoji_picker();
            emoji_picker.toggle();
        });
        Singularity.AegisClient.get_default().raised.connect((alert) => {
            if (!alert.danger) return;
            Singularity.AegisClient.alarm();
            ensure_aegis_dialog();
            aegis_dialog.show_alert();
        });
        Singularity.AegisClient.get_default().open_requested.connect(() => {
            ensure_aegis_dialog();
            aegis_dialog.show_alert();
        });
        Singularity.SystemMonitor.get_default().shortcuts.retile_triggered.connect(() => {
            if (tiling_manager != null) {
                tiling_manager.apply_layout();
            } else {
                warning("TilingManager is null, cannot apply layout");
            }
        });
        Singularity.AppSystem.get_default().desktop_action_requested.connect((action) => {
            ensure_sidebar();
            switch (action) {
                case "about":    sidebar.open_page("system"); break;
                case "settings": sidebar.open_page("home");  break;
            }
        });
        connect_shell_signals();
        // Close any open overview when an app gains focus (covers dock launches).
        Singularity.AppSystem.get_default().app_focused.connect((app_id) => {
            if (app_id == null) return;
            if (overview != null && overview.showing) overview.toggle();
            if (app_menu != null && app_menu.visible) app_menu.toggle();
            secondary_overviews.foreach((p, ov) => {
                if (ov.showing) ov.toggle();
            });
        });
        var conn = get_dbus_connection();
        if (conn != null) {
            try {
                conn.register_object<Singularity.Shell.ShellService>("/dev/sinty/Shell", this);
                conn.register_object<Singularity.StageService>("/dev/sinty/Shell/Stage", new Singularity.StageService());
                conn.register_object<Singularity.Shell.ShellChoiceService>("/dev/sinty/Shell/Choice", new Singularity.Shell.ShellChoiceService(this));
                conn.register_object<Singularity.Shell.AgentClipboardService>("/dev/sinty/Shell/AgentClipboard", new Singularity.Shell.AgentClipboardService(conn));
                var pause_service = new Singularity.AppPauseService();
                Singularity.AppPause.get_default().changed.connect((app_id, paused) => pause_service.changed(app_id, paused));
                conn.register_object<Singularity.AppPauseService>("/dev/sinty/Shell/AppPause", pause_service);
                conn.register_object<Singularity.Shell.SettingsIndexService>("/dev/sinty/Shell/SettingsIndex", new Singularity.Shell.SettingsIndexService(this));
            } catch (IOError e) {
                warning("Failed to register Shell Service: %s", e.message);
            }
        }
        Bus.own_name(
            BusType.SESSION,
            "dev.sinty.ush.Portal",
            BusNameOwnerFlags.NONE,
            (c) => {
                try {
                    c.register_object<Singularity.Shell.UshPortalService>(
                        "/dev/sinty/ush/Portal",
                        new Singularity.Shell.UshPortalService());
                } catch (IOError e) {
                    warning("Failed to register ush Portal: %s", e.message);
                }
            },
            () => {},
            () => { warning("Lost name dev.sinty.ush.Portal"); }
        );
        // Initialize Plugin Manager
        var plugin_manager = Singularity.PluginManager.get_default();
        var context = plugin_manager.get_context();
        foreach (var tile in context.get_quick_tiles()) watch_tile_detail(tile);
        context.quick_tile_added.connect(watch_tile_detail);
        context.panel_widget_added.connect((widget, align) => {
            if (panel != null) panel.add_widget(widget, align);
        });
        context.panel_widget_removed.connect((widget) => {
            if (panel != null) panel.remove_widget(widget);
        });
        context.clock_suffix_widget_added.connect((widget) => {
            if (panel != null) panel.add_clock_suffix_widget(widget);
        });

        // Funnel plugin-registered overview widgets / search providers into
        // the global registries that the overview consumes.
        context.overview_widget_added.connect((p) =>
            Singularity.OverviewWidgetRegistry.get_default().add(p));
        context.overview_widget_removed.connect((p) =>
            Singularity.OverviewWidgetRegistry.get_default().remove(p));
        Singularity.OverviewWidgetRegistry.get_default().config_store =
            new Singularity.OverviewWidgetSettingsStore();
        Singularity.OverviewWidgetRegistry.get_default().close_overview_requested.connect(() => hide_overview());
        context.search_provider_added.connect((p) =>
            Singularity.SearchProviderRegistry.get_default().add(p));
        context.search_provider_removed.connect((p) =>
            Singularity.SearchProviderRegistry.get_default().remove(p));
        context.vpn_provider_added.connect((p) =>
            Singularity.VpnProviderRegistry.get_default().add(p));
        context.vpn_provider_removed.connect((p) =>
            Singularity.VpnProviderRegistry.get_default().remove(p));
        context.wallpaper_provider_added.connect((p) =>
            Singularity.WallpaperProviderRegistry.get_default().add(p));
        context.wallpaper_provider_removed.connect((p) =>
            Singularity.WallpaperProviderRegistry.get_default().remove(p));
        // The local "singularity" wallpaper provider is core, not a plugin,
        // and is the only provider active by default.
        Singularity.WallpaperProviderRegistry.get_default().add(new Singularity.SingularityWallpaperProvider());
        context.shell_surface_provider_added.connect((p) =>
            Singularity.ShellSurfaceRegistry.get_default().add(p));
        context.shell_surface_provider_removed.connect((p) =>
            Singularity.ShellSurfaceRegistry.get_default().remove(p));
        // Live re-arbitration: when a plugin claims / releases a surface
        // role at runtime, rebuild the shell surfaces so the built-in dock /
        // panel is suppressed (or restored) - no restart needed.
        Singularity.ShellSurfaceRegistry.get_default().changed.connect(() => {
            GLib.Idle.add(() => { recreate_shell_surfaces(); return GLib.Source.REMOVE; });
        });

        // Wire AppSystem workspaces, PluginContext
        var app_sys = Singularity.AppSystem.get_default();
        app_sys.workspaces_changed.connect(() => {
            if (_push_ws_pending) return;
            _push_ws_pending = true;
            GLib.Idle.add(() => {
                _push_ws_pending = false;
                var descs = new List<Singularity.WorkspaceDescriptor>();
                int idx = 0;
                foreach (var ws in app_sys.get_workspaces_for_monitor(null)) {
                    descs.append(new Singularity.WorkspaceDescriptor(ws.name, ws.active, idx++));
                }
                context.update_workspaces(descs);
                return GLib.Source.REMOVE;
            });
        });
        // Initial push
        {
            var descs = new List<Singularity.WorkspaceDescriptor>();
            int idx = 0;
            foreach (var ws in app_sys.get_workspaces_for_monitor(null)) {
                descs.append(new Singularity.WorkspaceDescriptor(ws.name, ws.active, idx++));
            }
            context.update_workspaces(descs);
        }
        context.workspace_switch_requested.connect((index) => {
            int i = 0;
            foreach (var ws in app_sys.get_workspaces_for_monitor(null)) {
                if (i++ == index) {
                    app_sys.activate_workspace(ws);
                    break;
                }
            }
        });

        // Load plugins after a short delay so shell surfaces are ready first
        Timeout.add(500, () => {
            plugin_manager.load_plugins();
            return Source.REMOVE;
        });

        if (Singularity.SafeMode.get_default().active) {
            warning("Safe mode active: %s",
                Singularity.SafeMode.get_default().reason);
            // Open the repair surface once the panel/sidebar has settled. This
            // is non-modal and remains available through the Settings entry.
            Timeout.add(800, () => {
                open_settings_page("desktop");
                return Source.REMOVE;
            });
        }

    }

    public void ensure_online_calendars() {
        Singularity.Calendar.AccountCalendars.register_all(Singularity.Calendar.CalendarManager.get_default());
    }

    private void sync_screen_keyboard() {
        if (settings.get_boolean("screen-keyboard-enabled")) {
            if (screen_keyboard == null) screen_keyboard = new Singularity.OnScreenKeyboard(this);
            screen_keyboard.follow_input_focus(false);
            screen_keyboard.present();
        } else if (Singularity.FormFactor.current().is_touch_first()) {
            if (screen_keyboard == null) screen_keyboard = new Singularity.OnScreenKeyboard(this);
            if (!screen_keyboard.remote) screen_keyboard.follow_input_focus(true);
        } else if (screen_keyboard != null && !screen_keyboard.remote) {
            screen_keyboard.destroy();
            screen_keyboard = null;
        }
    }

    private void ensure_aegis_dialog() {
        if (aegis_dialog == null) {
            aegis_dialog = new Singularity.AegisDialog(this);
        }
    }

    private void ensure_emoji_picker() {
        if (emoji_picker == null) {
            emoji_picker = new Singularity.EmojiPicker(this);
        }
    }

    private void ensure_run_dialog() {
        if (run_dialog == null) {
            run_dialog = new Singularity.RunDialog(this);
        }
    }

    private void update_desktop_icons() {
        if (settings.get_boolean("show-desktop-icons")
                && Singularity.FormShell.wants_desktop_icons(Singularity.Panel.find_primary_monitor())) {
            // Recreate so the surface re-anchors to the current primary monitor;
            // this also brings the icons back after a monitor is toggled (#56).
            if (desktop_icons != null) {
                desktop_icons.destroy();
                desktop_icons = null;
            }
            desktop_icons = new Singularity.DesktopIcons(this,
                Singularity.Panel.find_primary_monitor());
        } else if (desktop_icons != null) {
            desktop_icons.destroy();
            desktop_icons = null;
        }
    }

    // After login, if the previous session was snapshotted, offer to reopen
    // the windows via a dialog (nothing is restored without confirmation).
    private void maybe_offer_session_restore() {
        if (session_recovery == null || !session_recovery.has_session()) return;
        var entries = session_recovery.load();
        if (entries.size == 0) { session_recovery.clear(); return; }
        // Defer a moment so the shell surfaces are settled before the prompt.
        GLib.Timeout.add(700, () => {
            var dialog = new Singularity.SessionRestoreDialog(this, entries, (sel) => {
                session_recovery.restore(sel);
            });
            dialog.open_dialog();
            return GLib.Source.REMOVE;
        });
    }

    private void connect_panel_sidebar(Singularity.Panel p) {
        var pull = new Gtk.GestureDrag();
        bool pulling = false;
        pull.drag_begin.connect(() => pulling = false);
        pull.drag_update.connect((dx, dy) => {
            if (!pulling) {
                if (dy < 10 || Math.fabs(dx) > dy || !shade_pull(p.get_target_monitor())) return;
                sidebar_on(p.get_target_monitor());
                if (!sidebar.pull_begin()) return;
                pulling = true;
                pull.set_state(Gtk.EventSequenceState.CLAIMED);
            }
            sidebar.pull_update(dy);
        });
        pull.drag_end.connect((dx, dy) => {
            if (pulling) sidebar.pull_end(dy);
            pulling = false;
        });
        ((Gtk.Widget) p).add_controller(pull);
        p.clock_clicked.connect(() => {
            sidebar_on(p.get_target_monitor());
            if (phone_shade(p.get_target_monitor())) sidebar.toggle_system(); else sidebar.toggle_calendar();
        });
        p.notifications_clicked.connect(() => {
            sidebar_on(p.get_target_monitor());
            if (phone_shade(p.get_target_monitor())) sidebar.toggle_system(); else sidebar.toggle_notifications();
        });
        p.system_clicked.connect(() => {
            sidebar_on(p.get_target_monitor());
            sidebar.toggle_system();
        });
    }

    private void sidebar_on(Gdk.Monitor? monitor) {
        ensure_sidebar();
        sidebar.set_target_monitor(monitor);
    }

    private void connect_shell_signals() {
        // panel / dock may be null when a plugin has claimed that surface.
        if (panel != null) {
            panel.activities_clicked.connect(() => toggle_overview());
            connect_panel_sidebar(panel);
            panel.workspace_clicked.connect(() => toggle_workspace_overview());
        }
        if (dock != null) {
            dock.activities_clicked.connect(() => toggle_overview());
            dock.workspace_clicked.connect(() => toggle_workspace_overview());
            dock.dock_visibility_changed.connect((hidden) => {
                if (panel != null) panel.set_workspace_btn_visible(hidden);
            });
            dock.system_clicked.connect(() => { sidebar_on(dock.get_target_monitor()); sidebar.toggle_system(); });
        }
    }

    // Currently-active plugin surface hosts, keyed by role, for cleanup.
    private Gee.HashMap<int, Singularity.ShellSurfaceHost> _surface_hosts =
        new Gee.HashMap<int, Singularity.ShellSurfaceHost>();

    // Hand a claimed role over to its plugin provider.
    private void activate_shell_surface(Singularity.ShellRole role) {
        var provider = Singularity.ShellSurfaceRegistry.get_default().claimant(role);
        if (provider == null) return;
        var display = Gdk.Display.get_default();
        if (display == null) return;
        if (provider.mode == Singularity.ShellSurfaceMode.CONTENT_INJECTION) {
            // Shell-owned host window on the primary monitor (multi-monitor
            // hosts can be added the same way as secondary surfaces).
            var mon = Singularity.Panel.find_primary_monitor();
            if (mon == null && display.get_monitors().get_n_items() > 0)
                mon = display.get_monitors().get_item(0) as Gdk.Monitor;
            if (mon != null)
                _surface_hosts[(int) role] =
                    new Singularity.ShellSurfaceHost(this, provider, mon);
        } else {
            // SURFACE_OWNERSHIP: the provider runs its own surface.
            var mon = Singularity.Panel.find_primary_monitor();
            if (mon == null && display.get_monitors().get_n_items() > 0)
                mon = display.get_monitors().get_item(0) as Gdk.Monitor;
            if (mon != null) provider.surface_activate(mon);
        }
    }

    private bool _shell_monitor_update_pending = false;
    private Singularity.FormShell? form_shell = null;

    private void setup_form_shell() {
        form_shell = new Singularity.FormShell(this);
        form_shell.home_requested.connect((monitor) => toggle_overview_on_monitor(monitor));
        form_shell.wallpaper_requested.connect(() => open_settings_page("desktop"));
        Singularity.FormFactor.get_default().changed.connect(() => update_desktop_icons());
        Singularity.FormFactor.get_default().outputs_changed.connect(() => update_desktop_icons());
        form_shell.launcher_pull_begin.connect((monitor) => {
            if (overview == null || (monitor != null && !Singularity.FormFactor.is_main(monitor))) return false;
            close_workspace_overviews();
            return overview.pull_open_begin();
        });
        form_shell.shade_pull_begin.connect((monitor) => {
            sidebar_on(monitor);
            return sidebar.pull_begin();
        });
        form_shell.shade_pull_update.connect((monitor, dy) => { if (sidebar != null) sidebar.pull_update(dy); });
        form_shell.shade_pull_end.connect((monitor, dy) => { if (sidebar != null) sidebar.pull_end(dy); });
        form_shell.launcher_pull_update.connect((monitor, dy) => { if (overview != null) overview.pull_open_update(dy); });
        form_shell.launcher_pull_end.connect((monitor, dy) => { if (overview != null) overview.pull_open_end(dy); });
        form_shell.next_requested.connect(() => {
            try { switch_windows_next(); } catch (IOError e) { warning("switch next: %s", e.message); }
        });
        form_shell.previous_requested.connect(() => {
            try { switch_windows_prev(); } catch (IOError e) { warning("switch previous: %s", e.message); }
        });
        var ff = Singularity.FormFactor.get_default();
        ff.changed.connect(() => schedule_shell_recreate());
        ff.outputs_changed.connect(() => schedule_shell_recreate());
    }

    private void schedule_shell_recreate() {
        if (_shell_monitor_update_pending) return;
        _shell_monitor_update_pending = true;
        GLib.Idle.add(() => {
            _shell_monitor_update_pending = false;
            recreate_shell_surfaces();
            return GLib.Source.REMOVE;
        });
    }

    private void toggle_overview_on_monitor(Gdk.Monitor? monitor) {
        if (Singularity.KioskMode.get_default().active) return;
        if (monitor == null || Singularity.FormFactor.is_main(monitor)) {
            toggle_overview();
            return;
        }
        foreach (var sp in secondary_panels) {
            if (sp.get_target_monitor() == monitor) {
                toggle_overview_on_panel(sp);
                return;
            }
        }
        toggle_overview();
    }

    private void setup_shell_monitor_listener() {
        settings.changed.connect((key) => {
            if (key != "shell-monitor" && key != "dock-multi-monitor" && key != "panel-multi-monitor") return;
            if (_shell_monitor_update_pending) return;
            _shell_monitor_update_pending = true;
            GLib.Idle.add(() => {
                _shell_monitor_update_pending = false;
                recreate_shell_surfaces();
                return GLib.Source.REMOVE;
            });
        });
    }

    private bool _recreating = false;

    private void recreate_shell_surfaces() {
        if (_recreating) return;
        _recreating = true;

        // Mark windows insensitive before destruction to prevent at-spi2
        // from iterating children of a window already in dispose (SIGSEGV).
        if (panel != null) { panel.sensitive = false; panel.destroy(); }
        if (dock != null) { dock.sensitive = false; dock.destroy(); }
        foreach (var p in secondary_panels) { p.sensitive = false; p.destroy(); }
        foreach (var d in secondary_docks) { d.sensitive = false; d.destroy(); }
        secondary_overviews.remove_all();
        secondary_panels = new List<Singularity.Panel>();
        secondary_docks = new List<Singularity.Dock>();

        // Tear down any plugin-owned surfaces before rebuilding so we don't
        // leave a stale host / double surface around.
        teardown_shell_surface(Singularity.ShellRole.PANEL);
        teardown_shell_surface(Singularity.ShellRole.DOCK);

        var surfaces = Singularity.ShellSurfaceRegistry.get_default();
        panel = null;
        dock = null;
        bool want_panel = Singularity.FormShell.wants_panel();
        if (want_panel && surfaces.is_claimed(Singularity.ShellRole.PANEL)) {
            activate_shell_surface(Singularity.ShellRole.PANEL);
        } else if (want_panel) {
            panel = new Singularity.Panel(this);
        }
        bool want_dock = Singularity.FormShell.wants_dock();
        if (want_dock && surfaces.is_claimed(Singularity.ShellRole.DOCK)) {
            activate_shell_surface(Singularity.ShellRole.DOCK);
        } else if (want_dock) {
            dock = new Singularity.Dock(this);
        }
        if (overview != null) overview.dock = dock;
        connect_shell_signals();
        if (hot_corner_manager != null) {
            if (panel != null) hot_corner_manager.attach_to_panel(panel);
            if (dock != null) hot_corner_manager.attach_to_dock(dock);
        }
        if (_entrance_played) {
            if (panel != null) panel.play_intro();
            if (dock != null) dock.play_intro();
        }
        setup_secondary_surfaces();
        _recreating = false;
    }

    // Tear down a plugin-owned surface for a role (host window + provider).
    private void teardown_shell_surface(Singularity.ShellRole role) {
        if (_surface_hosts.has_key((int) role)) {
            _surface_hosts[(int) role].destroy();
            _surface_hosts.unset((int) role);
        }
        var provider = Singularity.ShellSurfaceRegistry.get_default().claimant(role);
        if (provider != null &&
            provider.mode == Singularity.ShellSurfaceMode.SURFACE_OWNERSHIP) {
            var display = Gdk.Display.get_default();
            if (display != null) {
                for (uint i = 0; i < display.get_monitors().get_n_items(); i++) {
                    var mon = display.get_monitors().get_item(i) as Gdk.Monitor;
                    if (mon != null) provider.surface_deactivate(mon);
                }
            }
        }
    }

    private void setup_secondary_surfaces() {
        bool dock_multi = settings.get_boolean("dock-multi-monitor");
        bool panel_multi = settings.get_boolean("panel-multi-monitor");

        var primary_mon = Singularity.Panel.find_primary_monitor();
        var display = Gdk.Display.get_default();
        if (display == null) return;
        var monitors = display.get_monitors();

        for (uint i = 0; i < monitors.get_n_items(); i++) {
            var mon = (Gdk.Monitor)monitors.get_item(i);
            if (mon == primary_mon) continue;
            var kind = Singularity.FormFactor.at(mon);
            bool own_form = kind != Singularity.FormFactorKind.DESKTOP;
            bool want_panel = Singularity.FormShell.wants_panel(mon)
                && (kind == Singularity.FormFactorKind.PHONE || kind == Singularity.FormFactorKind.TABLET || panel_multi);
            bool want_dock = Singularity.FormShell.wants_dock(mon)
                && (kind == Singularity.FormFactorKind.TABLET || dock_multi);
            if (!own_form && !panel_multi && !dock_multi) continue;
            if (want_panel) {
                var sec_panel = new Singularity.Panel(this, false, false, mon);
                secondary_panels.append(sec_panel);
                sec_panel.activities_clicked.connect(() => toggle_overview_on_panel(sec_panel));
                connect_panel_sidebar(sec_panel);
                if (hot_corner_manager != null) hot_corner_manager.attach_to_panel(sec_panel);
            }
            if (want_dock) {
                var sec_dock = new Singularity.Dock(this, false, mon);
                secondary_docks.append(sec_dock);
                sec_dock.workspace_clicked.connect(() => toggle_workspace_overview());
                sec_dock.activities_clicked.connect(() => toggle_overview_on_monitor(mon));
                if (hot_corner_manager != null) hot_corner_manager.attach_to_dock(sec_dock);
            }
        }

        // Tell primary dock which secondary monitors exist so it can filter
        if (secondary_docks.length() > 0) {
            var sec_mons = new Gee.ArrayList<Gdk.Monitor>();
            foreach (var sd in secondary_docks) {
                var sm = sd.get_target_monitor();
                if (sm != null) sec_mons.add(sm);
            }
            if (dock != null) dock.set_secondary_monitors(sec_mons);
        }

        if (!secondary_monitor_connected) {
            secondary_monitor_connected = true;
            _last_monitor_count = monitors.get_n_items();
            monitors.items_changed.connect((pos, removed, added) => {
                if (secondary_update_pending) return;
                uint new_count = monitors.get_n_items();
                if (new_count == _last_monitor_count) return;
                secondary_update_pending = true;
                Idle.add(() => {
                    secondary_update_pending = false;
                    _last_monitor_count = new_count;
                    recreate_shell_surfaces();
                    return false;
                });
            });
        }
    }

    private void watch_tile_detail(Singularity.QuickTile tile) {
        tile.detail_page_requested.connect(() => {
            if (sidebar != null) return;
            ensure_sidebar();
            Idle.add(() => {
                tile.open_detail_page();
                return Source.REMOVE;
            });
        });
    }

    private void ensure_sidebar() {
        if (sidebar == null) {
            sidebar = new Singularity.Sidebar(this);
        }
        sidebar.update_max_height(Singularity.AppSystem.get_default().shell_panel_height, Singularity.AppSystem.get_default().shell_dock_height);
    }

    private void ensure_settings_window() {
        if (settings_window == null) {
            settings_window = new Singularity.SettingsWindow(this);
        }
    }

    private void sync_bar_layout_edit_mode() {
        if (settings.get_boolean("bar-layout-edit-mode")) {
            if (sidebar != null) {
                sidebar.hide();
                // Drop the GdkSurface here too. This is the one close path that
                // lives OUTSIDE Sidebar, so the in-class resets do not cover it,
                // and re-opening via a panel or dock toggle calls present() on
                // the old surface -- the same stale-buffer fault.
                // Cast required: GtkWindow implements GtkNative, so a bare
                // unrealize() binds to gtk_native_unrealize, not the widget one.
                ((Gtk.Widget) sidebar).unrealize();
            }
            settings_window?.hide();
            if (bar_layout_edit_overlay == null) {
                bar_layout_edit_overlay = new Singularity.BarLayoutEditOverlay(this);
            }
            bar_layout_edit_overlay.present();
            return;
        }

        if (bar_layout_edit_overlay != null) {
            bar_layout_edit_overlay.destroy();
            bar_layout_edit_overlay = null;
        }
    }
    // Opens overview anchored to the given panel (for secondary monitors)

    private void set_tiling_layout_hold(GLib.Object source, bool active) {
        if (active) tiling_layout_holds.add(source);
        else tiling_layout_holds.remove(source);
        tiling_manager.set_shell_overview_active(tiling_layout_holds.size > 0);
    }

    private void ensure_app_menu() {
        if (app_menu != null) return;
        var menu = new Singularity.AppMenu(this);
        app_menu = menu;
        menu.shown.connect(() => set_tiling_layout_hold(menu, true));
        menu.hidden.connect(() => set_tiling_layout_hold(menu, false));
    }

    private void toggle_overview_on_panel(Singularity.Panel anchor_panel) {
        close_workspace_overviews();
        string mode = settings.get_string("app-launcher-mode");
        if (mode == "menu") {
            if (overview != null && overview.showing) overview.toggle();
            ensure_app_menu();
            app_menu.toggle();
        } else {
            if (app_menu != null && app_menu.visible) app_menu.toggle();
            // Close primary overview if open
            if (overview != null && overview.showing) overview.toggle();
            // Close other secondary overviews
            secondary_overviews.foreach((p, ov) => {
                if (p != anchor_panel && ov.showing) ov.toggle();
            });
            // Toggle this panel's overview (create if needed)
            var existing = secondary_overviews.lookup(anchor_panel);
            if (existing != null) {
                existing.toggle();
            } else {
                var sec_overview = new Singularity.Overview(this, anchor_panel);
                secondary_overviews.insert(anchor_panel, sec_overview);
                sec_overview.shown.connect(() => {
                    set_tiling_layout_hold(sec_overview, true);
                    anchor_panel.set_overview_mode(true);
                });
                sec_overview.hiding.connect(() => {
                    anchor_panel.set_overview_mode(false);
                });
                sec_overview.hidden.connect(() => {
                    set_tiling_layout_hold(sec_overview, false);
                });
                sec_overview.toggle();
            }
        }
    }

    private void toggle_overview() {
        if (Singularity.KioskMode.get_default().active) return;
        if (form_shell != null && form_shell.go_home()) return;
        // A plugin can claim the overview / launcher role and handle the
        // toggle itself (built-in overview is never constructed).
        var surfaces = Singularity.ShellSurfaceRegistry.get_default();
        var ov_claim = surfaces.claimant(Singularity.ShellRole.OVERVIEW)
                       ?? surfaces.claimant(Singularity.ShellRole.LAUNCHER);
        if (ov_claim != null) { ov_claim.toggle(); return; }

        close_workspace_overviews();

        // Detect which monitor the focused window is on and open overview there
        if (!secondary_panels.is_empty()) {
            var app_system = Singularity.AppSystem.get_default();
            var focused = app_system.get_focused_window_handle();
            if (focused != null) {
                var wmon = Singularity.wayland_get_window_monitor(focused);
                if (wmon != null) {
                    foreach (var sp in secondary_panels) {
                        if (sp.get_target_monitor() == wmon) {
                            toggle_overview_on_panel(sp);
                            return;
                        }
                    }
                }
            }
        }

        string mode = settings.get_string("app-launcher-mode");
        if (mode == "menu") {
            if (overview != null && overview.showing) overview.toggle();
            ensure_app_menu();
            app_menu.toggle();
        } else {
            if (app_menu != null && app_menu.visible) app_menu.toggle();
            // Close any secondary overviews before opening primary
            secondary_overviews.foreach((p, ov) => {
                if (ov.showing) ov.toggle();
            });
            ensure_overview();
            overview.toggle();
        }
    }

    private void ensure_overview() {
        if (overview != null) return;
        overview = new Singularity.Overview(this, panel);
        overview.dock = dock;
        overview.shown.connect(() => {
            set_tiling_layout_hold(overview, true);
            if (panel != null) panel.set_overview_mode(true);
            if (dock != null) dock.set_overview_mode(true);
        });
        overview.hiding.connect(() => {
            if (panel != null) panel.set_overview_mode(false);
            if (dock != null) dock.set_overview_mode(false);
        });
        overview.hidden.connect(() => {
            set_tiling_layout_hold(overview, false);
        });
    }

    private void prebuild_overview() {
        var surfaces = Singularity.ShellSurfaceRegistry.get_default();
        if (surfaces.claimant(Singularity.ShellRole.OVERVIEW) != null
                || surfaces.claimant(Singularity.ShellRole.LAUNCHER) != null)
            return;
        if (settings.get_string("app-launcher-mode") == "menu") return;
        ensure_overview();
        overview.prebuild();
    }

    private void hide_overview() {
        if (app_menu != null && app_menu.visible) app_menu.toggle();
        if (overview != null && overview.showing) overview.toggle();
        secondary_overviews.foreach((p, ov) => {
            if (ov.showing) ov.toggle();
        });
    }

    private bool ensure_workspace_overview() {
        // A plugin can claim the workspaces role.
        var ws_claim = Singularity.ShellSurfaceRegistry.get_default()
                       .claimant(Singularity.ShellRole.WORKSPACES);
        if (ws_claim != null) return false;
        if (workspace_overview == null) {
            workspace_overview = create_workspace_overview(null);
        }
        return true;
    }

    private Singularity.WorkspaceOverview create_workspace_overview(Gdk.Monitor? monitor) {
        var ws_overview = new Singularity.WorkspaceOverview(this, monitor);
        ws_overview.shown.connect(() => {
            set_tiling_layout_hold(ws_overview, true);
            if (panel != null) {
                panel.set_workspace_overview_active(true);
            }
            if (dock != null) dock.set_overview_mode(true);
            foreach (var p in secondary_panels) p.set_workspace_overview_active(true);
            foreach (var d in secondary_docks) d.set_overview_mode(true);
        });
        ws_overview.hiding.connect(() => {
            close_workspace_overviews();
            if (panel != null) panel.set_workspace_overview_active(false);
            foreach (var p in secondary_panels) p.set_workspace_overview_active(false);
        });
        ws_overview.hidden.connect(() => {
            set_tiling_layout_hold(ws_overview, false);
            if (workspace_overviews_visible()) return;
            if (dock != null) dock.set_overview_mode(false);
            if (panel != null) {
                panel.set_workspace_overview_active(false);
            }
            foreach (var p in secondary_panels) p.set_workspace_overview_active(false);
            foreach (var d in secondary_docks) d.set_overview_mode(false);
        });
        return ws_overview;
    }

    private Gee.ArrayList<Singularity.WorkspaceOverview> workspace_overviews_to_open() {
        var result = new Gee.ArrayList<Singularity.WorkspaceOverview>();
        var app_system = Singularity.AppSystem.get_default();
        var display = Gdk.Display.get_default();
        if (!app_system.workspaces_per_monitor() || display == null) {
            result.add(workspace_overview);
            return result;
        }
        var stale = new Gee.ArrayList<Gdk.Monitor>();
        foreach (var monitor in monitor_workspace_overviews.keys) {
            if (!monitor.is_valid()) stale.add(monitor);
        }
        foreach (var monitor in stale) {
            monitor_workspace_overviews[monitor].destroy();
            monitor_workspace_overviews.unset(monitor);
        }
        var active = app_system.get_active_monitor();
        var monitors = display.get_monitors();
        for (uint i = 0; i < monitors.get_n_items(); i++) {
            var monitor = (Gdk.Monitor)monitors.get_item(i);
            if (!monitor_workspace_overviews.has_key(monitor)) {
                monitor_workspace_overviews[monitor] = create_workspace_overview(monitor);
            }
            if (monitor != active) result.add(monitor_workspace_overviews[monitor]);
        }
        if (active != null && monitor_workspace_overviews.has_key(active)) {
            result.add(monitor_workspace_overviews[active]);
        }
        return result;
    }

    private Gee.ArrayList<Singularity.WorkspaceOverview> visible_workspace_overviews() {
        var result = new Gee.ArrayList<Singularity.WorkspaceOverview>();
        if (workspace_overview != null && workspace_overview.visible) result.add(workspace_overview);
        foreach (var ws_overview in monitor_workspace_overviews.values) {
            if (ws_overview.visible) result.add(ws_overview);
        }
        return result;
    }

    private bool workspace_overviews_visible() {
        return !visible_workspace_overviews().is_empty;
    }

    private void close_workspace_overviews() {
        if (workspace_overviews_closing) return;
        workspace_overviews_closing = true;
        if (form_shell != null) form_shell.hide_recents();
        foreach (var ws_overview in visible_workspace_overviews()) {
            if (!ws_overview.closing) ws_overview.toggle();
        }
        workspace_overviews_closing = false;
    }

    private void sync_workspace_switch_feedbacks() {
        var display = Gdk.Display.get_default();
        if (display == null) return;
        var stale = new Gee.ArrayList<Gdk.Monitor>();
        foreach (var monitor in workspace_switch_feedbacks.keys) {
            if (!monitor.is_valid()) stale.add(monitor);
        }
        foreach (var monitor in stale) {
            workspace_switch_feedbacks[monitor].destroy();
            workspace_switch_feedbacks.unset(monitor);
        }
        var monitors = display.get_monitors();
        for (uint i = 0; i < monitors.get_n_items(); i++) {
            var monitor = (Gdk.Monitor)monitors.get_item(i);
            if (!workspace_switch_feedbacks.has_key(monitor)) {
                workspace_switch_feedbacks[monitor] = new Singularity.WorkspaceSwitchFeedback(this, monitor);
            }
        }
    }

    private static bool shade_pull(Gdk.Monitor? monitor) {
        return Singularity.FormFactor.at(monitor ?? Singularity.FormFactor.main_monitor()).is_touch_first();
    }

    private static bool phone_shade(Gdk.Monitor? monitor) {
        var kind = Singularity.FormFactor.at(monitor ?? Singularity.FormFactor.main_monitor());
        return kind == Singularity.FormFactorKind.PHONE || kind == Singularity.FormFactorKind.WATCH;
    }

    private void toggle_workspace_overview() {
        if (Singularity.KioskMode.get_default().active) return;
        var active = Singularity.AppSystem.get_default().get_active_monitor();
        if (!Singularity.FormShell.wants_workspaces(active) && form_shell != null) {
            form_shell.show_recents(active);
            return;
        }
        var ws_claim = Singularity.ShellSurfaceRegistry.get_default()
                       .claimant(Singularity.ShellRole.WORKSPACES);
        if (ws_claim != null) { ws_claim.toggle(); return; }

        if (overview != null && overview.showing) {
            overview.toggle();
        }
        if (app_menu != null && app_menu.visible) app_menu.toggle();
        if (!ensure_workspace_overview()) return;
        if (workspace_overviews_visible()) {
            close_workspace_overviews();
            return;
        }
        foreach (var ws_overview in workspace_overviews_to_open()) ws_overview.toggle();
    }

    private static void on_desktop_gesture(uint32 phase, uint32 fingers,
            uint32 direction,
            double dx, double dy, int cancelled, int committed, void* data) {
        var self = (SingularityApp)data;
        self.handle_desktop_gesture(phase, fingers, direction, dx, dy,
            cancelled != 0, committed != 0);
    }

    private bool desktop_gesture_fingers(uint32 fingers) {
        if (!settings.get_boolean("gestures-enabled")) return false;
        string mode = settings.get_string("gesture-fingers");
        if (mode == "both") return fingers == 3 || fingers == 4;
        return fingers.to_string() == mode;
    }

    private Singularity.Overview? get_showing_launcher_overview() {
        if (overview != null && overview.showing) return overview;
        Singularity.Overview? found = null;
        secondary_overviews.foreach((p, ov) => {
            if (found == null && ov.showing) found = ov;
        });
        return found;
    }

    private void handle_desktop_gesture(uint32 phase, uint32 fingers,
            uint32 direction,
            double dx, double dy, bool cancelled, bool committed) {
        bool desktop = desktop_gesture_fingers(fingers);
        if (fingers == 3 && (direction == 1 || direction == 2)) {
            tiling_manager.handle_scrolling_gesture(phase, dx, cancelled);
            return;
        }
        if (desktop && (direction == 1 || direction == 2)) {
            foreach (var feedback in workspace_switch_feedbacks.values) {
                feedback.handle_gesture(phase, direction, dx, cancelled, committed);
            }
            return;
        }
        if (fingers == 3 && direction == 4 && !desktop) {
            if (tiling_manager.handle_close_gesture(phase, dy, cancelled,
                    committed)) return;
        }
        if (!desktop || (direction != 3 && direction != 4)) return;
        if (phase == 0) {
            gesture_workspace_claim = Singularity.ShellSurfaceRegistry.get_default()
                .claimant(Singularity.ShellRole.WORKSPACES);
            if (gesture_workspace_claim != null) return;
            gesture_launcher_menu = false;
            gesture_launcher_overview = null;

            gesture_workspace_overviews.clear();
            if (workspace_overviews_visible()) {
                gesture_workspace_overviews.add_all(visible_workspace_overviews());
                foreach (var ws_overview in gesture_workspace_overviews) ws_overview.begin_gesture(false);
                return;
            }
            if ((app_menu != null && app_menu.visible)
                    || get_showing_launcher_overview() != null) {
                if (direction == 4) {
                    gesture_launcher_menu = app_menu != null && app_menu.visible;
                    gesture_launcher_overview = get_showing_launcher_overview();
                    if (gesture_launcher_menu) app_menu.begin_gesture(false);
                    else gesture_launcher_overview?.begin_gesture(false);
                }
                return;
            }
            if (direction == 4) {
                if (!ensure_workspace_overview()) return;
                gesture_workspace_overviews.add_all(workspace_overviews_to_open());
                foreach (var ws_overview in gesture_workspace_overviews) {
                    set_tiling_layout_hold(ws_overview, true);
                    ws_overview.begin_gesture(true);
                }
            } else {
                toggle_overview();
                gesture_launcher_menu = app_menu != null && app_menu.visible;
                gesture_launcher_overview = get_showing_launcher_overview();
                if (gesture_launcher_menu) app_menu.begin_gesture(true);
                else {
                    if (gesture_launcher_overview != null)
                        set_tiling_layout_hold(gesture_launcher_overview, true);
                    gesture_launcher_overview?.begin_gesture(true);
                }
            }
        } else if (phase == 1) {
            if (gesture_launcher_menu) app_menu?.update_gesture(dy);
            else if (gesture_launcher_overview != null)
                gesture_launcher_overview.update_gesture(dy);
            else {
                foreach (var ws_overview in gesture_workspace_overviews) ws_overview.update_gesture(dy, dx);
            }
        } else if (phase == 2) {
            bool commit = !cancelled && committed;
            if (gesture_workspace_claim != null) {
                if (commit) gesture_workspace_claim.toggle();
            } else if (gesture_launcher_menu) {
                app_menu?.end_gesture(commit);
            } else if (gesture_launcher_overview != null) {
                gesture_launcher_overview.end_gesture(commit);
            } else {
                workspace_overviews_closing = true;
                foreach (var ws_overview in gesture_workspace_overviews) ws_overview.end_gesture(commit);
                workspace_overviews_closing = false;
            }
            gesture_workspace_overviews.clear();
            gesture_workspace_claim = null;
            gesture_launcher_overview = null;
            gesture_launcher_menu = false;
        }
    }

    private bool _entrance_played = false;

    private void setup_entrance() {
        foreach (var bg in backgrounds) {
            bg.first_painted.connect(trigger_entrance);
        }
        GLib.Timeout.add(8000, () => { trigger_entrance(); return GLib.Source.REMOVE; });
    }

    private void trigger_entrance() {
        if (_entrance_played) return;
        _entrance_played = true;

        var rt = GLib.Environment.get_variable("XDG_RUNTIME_DIR");
        if (rt != null && rt != "") {
            try { GLib.FileUtils.set_contents(rt + "/singularity-shell-ready", ""); }
            catch (GLib.Error e) {}
        }
        if (GLib.FileUtils.test("/run/singularity", GLib.FileTest.IS_DIR)) {
            try { GLib.FileUtils.set_contents("/run/singularity/shell-ready", ""); }
            catch (GLib.Error e) {}
        }

        if (panel != null) panel.play_intro();
        if (dock != null) dock.play_intro();
        foreach (var bg in backgrounds) bg.play_intro();
        GLib.Timeout.add_seconds(2, () => {
            prebuild_overview();
            return GLib.Source.REMOVE;
        });
    }

    private void setup_backgrounds() {
        foreach (var bg in backgrounds) {
            bg.destroy();
        }
        backgrounds = new List<Singularity.Background>();
        var display = Gdk.Display.get_default();
        var monitors = display.get_monitors();
        for (uint i = 0; i < monitors.get_n_items(); i++) {
            var monitor = (Gdk.Monitor)monitors.get_item(i);
            backgrounds.append(new Singularity.Background(this, monitor));
        }
        // Connect items_changed only once on first call (store the ListModel)
        if (!backgrounds_monitor_connected) {
            backgrounds_monitor_connected = true;
            monitors.items_changed.connect((pos, removed, added) => {
                // Debounce: wait one idle cycle so labwc finishes surface commits
                if (backgrounds_update_pending) return;
                backgrounds_update_pending = true;
                Idle.add(() => {
                    backgrounds_update_pending = false;
                    setup_backgrounds();
                    // Re-anchor the desktop icons to the primary monitor too,
                    // so they do not jump or vanish when a monitor toggles (#56/#105).
                    update_desktop_icons();
                    return false;
                });
            });
        }
    }
    private bool backgrounds_monitor_connected = false;
    private bool backgrounds_update_pending = false;

    private void update_accent_color() {
        string color_name = settings.get_string("accent-color");
        string? wallpaper_path = null;
        if (color_name == "wallpaper") {
            string uri = settings.get_string("background-picture-uri");
            if (uri != "") {
                var file = File.new_for_uri(uri);
                wallpaper_path = file.get_path();
            }
        } else if (color_name == "custom") {
            // Pass hex directly; apply_accent_color handles "#rrggbb" as-is.
            string hex = settings.get_string("custom-accent-color");
            if (hex == "" || hex == null) hex = "#3584e4";
            color_name = hex;
        }
        Singularity.Style.StyleManager.get_default().apply_accent_color(color_name, wallpaper_path);
        apply_icon_theme();
        // Sync to org.gnome.desktop.interface so GTK4/libadwaita apps pick up the accent color.
        // Wallpaper-derived and custom colors have no named equivalent; skip syncing.
        if (color_name != "wallpaper" && !color_name.has_prefix("#")) {
            try {
                var iface = new GLib.Settings("org.gnome.desktop.interface");
                if (iface.settings_schema.has_key("accent-color"))
                    iface.set_string("accent-color", color_name);
            } catch (GLib.Error e) {
                warning("Failed to sync accent-color to org.gnome.desktop.interface: %s", e.message);
            }
        }
        // Re-tint the labwc SSD titlebar to follow the new accent. The SSD frames
        // app windows, so it follows the app tone (light in Dual mode).
        apply_labwc_theme(Singularity.Style.ThemeMode.get_default().app_dark());
        persist_user_appearance();
    }

    private void persist_user_appearance() {
        string accent = Singularity.Style.StyleManager.get_default().accent_hex;
        string bg = settings.get_string("background-picture-uri");
        var acc = Singularity.Core.Users.AccountsService.get_default();
        acc.set_desktop_string.begin("Accent", accent);
        acc.set_desktop_string.begin("Background", bg);
    }

    private void update_theme_mode() {
        var tm = Singularity.Style.ThemeMode.get_default();
        // The shell chrome follows the shell tone (dark unless full Light); the
        // app-facing settings below follow the app tone (light unless full Dark)
        // so third-party apps are light in Dual mode while the shell stays dark.
        bool shell_dark = tm.shell_dark();
        bool app_dark = tm.app_dark();
        var gtk_settings = Gtk.Settings.get_default();
        if (gtk_settings != null) {
            gtk_settings.gtk_application_prefer_dark_theme = shell_dark;
        } else {
            warning("Gtk.Settings.get_default() returned null");
        }
        Singularity.Style.StyleManager.get_default().apply_color_scheme(shell_dark);
        // Re-apply accent after scheme change so derived accent colors are
        // re-generated against the correct dark/light palette.
        update_accent_color();
        // Propagate the app tone so non-Singularity apps follow it.
        try {
            var iface = new GLib.Settings("org.gnome.desktop.interface");
            iface.set_string("color-scheme", app_dark ? "prefer-dark" : "default");
            // Do NOT touch gtk-theme in GSettings - that is a system-wide setting
            // affecting all GTK apps. Our per-process gtk_theme_name override (set
            // at startup with a notify guard) is sufficient for Singularity processes.
        } catch (GLib.Error e) {
            warning("Failed to sync theme to org.gnome.desktop.interface: %s", e.message);
        }
        // GTK3 has no portal appearance backend, so write its settings.ini for
        // dark mode. GTK4 apps already follow color-scheme through the portal.
        string prefer = app_dark ? "1" : "0";
        try {
            string gtk3_dir = GLib.Path.build_filename(GLib.Environment.get_home_dir(), ".config", "gtk-3.0");
            GLib.DirUtils.create_with_parents(gtk3_dir, 0755);
            GLib.FileUtils.set_contents(
                GLib.Path.build_filename(gtk3_dir, "settings.ini"),
                "[Settings]\ngtk-application-prefer-dark-theme=%s\n".printf(prefer));
        } catch (GLib.Error e) {
            warning("Failed to write gtk-3.0/settings.ini: %s", e.message);
        }
        // labwc themerc is refreshed by update_accent_color() above (called via
        // the accent re-apply), so no separate call is needed here.
    }

    private void apply_labwc_theme(bool dark) {
        // Neutral SSD bases (dark/light), lightly tinted with the system accent
        // so the labwc titlebar follows the accent without becoming a strong
        // colour. Accent hex comes from the StyleManager (single source).
        string accent = Singularity.Style.StyleManager.get_default().accent_hex;
        string title_base    = dark ? "#2d2d2e" : "#f0efee";
        string inact_base     = dark ? "#1e1e1f" : "#f6f5f4";
        string inact_brd_base = dark ? "#2a2a2a" : "#dddddd";
        string text_active   = dark ? "#ffffff" : "#1a1a1a";
        string btn_base      = dark ? "#cccccc" : "#444444";
        string btn_hover_base = dark ? "#ffffff" : "#1a1a1a";
        string btn_inact     = dark ? "#555555" : "#bbbbbb";

        string title  = mix_hex(title_base,     accent, dark ? 0.06 : 0.05);
        string border = accent;
        string inact  = mix_hex(inact_base,     accent, 0.03);
        string inactb = mix_hex(inact_brd_base, accent, 0.55);
        string btn    = mix_hex(btn_base,       accent, 0.20);
        string btnh   = mix_hex(btn_hover_base, accent, 0.20);

        string themerc = """# Singularity labwc theme (accent-tinted)
border.width: %d
window.active.title.bg.color: %s
window.active.title.bg: flat
window.active.label.text.color: %s
window.active.border.color: %s
window.active.handle.bg.color: %s
window.active.handle.bg: flat
window.active.grip.bg.color: %s
window.active.grip.bg: flat
window.inactive.title.bg.color: %s
window.inactive.title.bg: flat
window.inactive.label.text.color: #888888
window.inactive.border.color: %s
window.inactive.handle.bg.color: %s
window.inactive.handle.bg: flat
window.inactive.grip.bg.color: %s
window.inactive.grip.bg: flat
window.active.button.unpressed.image.color: %s
window.active.button.hover.image.color: %s
window.inactive.button.unpressed.image.color: %s
window.active.shadow.size: %d
window.inactive.shadow.size: %d
window.active.shadow.color: %s
window.inactive.shadow.color: %s
""".printf(
            settings.get_int("window-border-width").clamp(0, 8),
            title, text_active, border, title, title,
            inact, inactb, inact, inact,
            btn, btnh, btn_inact,
            dark ? 40 : 24, dark ? 28 : 12,
            dark ? "#00000055" : "#00000030",
            dark ? "#00000030" : "#00000015");
        var labwc = Singularity.Compositor.LabwcBackend.get_default();
        if (labwc.write_config("themerc-override", themerc)) {
            labwc.reconfigure();
        }
    }

    // Blends two "#rrggbb" colours: t=0 returns a, t=1 returns b.
    private string mix_hex(string a, string b, double t) {
        uint8 ar, ag, ab, br, bg, bb;
        parse_hex6(a, out ar, out ag, out ab);
        parse_hex6(b, out br, out bg, out bb);
        uint8 r = (uint8)(ar * (1.0 - t) + br * t + 0.5);
        uint8 g = (uint8)(ag * (1.0 - t) + bg * t + 0.5);
        uint8 bl = (uint8)(ab * (1.0 - t) + bb * t + 0.5);
        return "#%02x%02x%02x".printf(r, g, bl);
    }

    private void parse_hex6(string hex, out uint8 r, out uint8 g, out uint8 b) {
        string h = hex.has_prefix("#") ? hex.substring(1) : hex;
        if (h.length < 6) { r = 0; g = 0; b = 0; return; }
        r = (uint8)(hex_nib(h[0]) * 16 + hex_nib(h[1]));
        g = (uint8)(hex_nib(h[2]) * 16 + hex_nib(h[3]));
        b = (uint8)(hex_nib(h[4]) * 16 + hex_nib(h[5]));
    }

    private int hex_nib(char c) {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return 0;
    }

    public void open_settings(string page) throws IOError {
        Idle.add(() => {
            open_settings_page(page);
            return false;
        });
    }

    public void open_settings_page(string page) {
        string target = page;
        string? row = null;
        int hash = page.index_of_char('#');
        if (hash > 0) {
            target = page.substring(0, hash);
            row = page.substring(hash + 1);
        }
        if (settings != null && settings.get_boolean("settings-in-window")) {
            // Ensure sidebar exists for file picker helpers used by some settings pages
            ensure_sidebar();
            ensure_settings_window();
            settings_window.open_page(target);
            if (row != null) settings_window.get_settings_view().reveal_title(target, row);
            return;
        }
        ensure_sidebar();
        if (row != null) sidebar.reveal_setting_title(target, row);
        else sidebar.open_page(target);
    }

    public async void warm_settings_index() {
        ensure_sidebar();
        if (settings.get_boolean("settings-in-window")) {
            ensure_settings_window();
            yield settings_window.get_settings_view().warm_search_index();
            return;
        }
        yield sidebar.get_settings_view().warm_search_index();
    }

    public Gee.List<Singularity.SettingsEntry> settings_entries() {
        ensure_sidebar();
        if (settings.get_boolean("settings-in-window")) {
            ensure_settings_window();
            return settings_window.get_settings_view().settings_entries();
        }
        return sidebar.get_settings_view().settings_entries();
    }

    public Gee.List<Singularity.SettingsEntry> cached_settings_entries() {
        ensure_sidebar();
        if (settings.get_boolean("settings-in-window")) {
            ensure_settings_window();
            return settings_window.get_settings_view().cached_settings_entries();
        }
        return sidebar.get_settings_view().cached_settings_entries();
    }

    public void reveal_setting(Singularity.SettingsEntry entry, bool activate) {
        ensure_sidebar();
        if (settings.get_boolean("settings-in-window")) {
            ensure_settings_window();
            settings_window.reveal_setting(entry, activate);
            return;
        }
        sidebar.reveal_setting(entry, activate);
    }

    public void open_app_details(AppInfo info) {
        if (settings != null && settings.get_boolean("settings-in-window")) {
            ensure_sidebar();
            ensure_settings_window();
            settings_window.open_app_details(info);
            return;
        }
        ensure_sidebar();
        sidebar.open_app_details(info);
    }

    public string snapshot_component(string name) throws IOError {
        Gtk.Widget? w = null;
        if (name == "panel") w = panel;
        else if (name == "dock") w = dock;
        else if (name == "background" && backgrounds.length() > 0) w = backgrounds.nth_data(0);
        if (w == null || !w.get_mapped() || w.get_width() <= 0 || w.get_height() <= 0) return "";
        var native = w.get_native();
        if (native == null || native.get_renderer() == null) return "";
        int scale = w.get_scale_factor();
        int width = w.get_width();
        int height = w.get_height();
        var paintable = new Gtk.WidgetPaintable(w);
        var snap = new Gtk.Snapshot();
        snap.scale(scale, scale);
        paintable.snapshot(snap, width, height);
        var node = snap.to_node();
        if (node == null) return "";
        var bounds = Graphene.Rect().init(0, 0, width * scale, height * scale);
        var texture = native.get_renderer().render_texture(node, bounds);
        string path = GLib.Path.build_filename(GLib.Environment.get_user_runtime_dir(),
            "singularity-%s-snapshot.png".printf(name));
        if (!texture.save_to_png(path)) return "";
        return path;
    }

    public void open_app_settings(string app_id) throws IOError {
        Idle.add(() => {
            var app_info = Singularity.AppSystem.get_default().resolve_app_for_id(app_id);
            if (app_info != null) {
                open_app_details(app_info);
            } else {
                open_settings_page("apps");
            }
            return false;
        });
    }

    private const uint PROMPT_TIMEOUT_SECONDS = 290;

    public async string show_permission(string category, string resource, string reason) throws IOError {
        string decision = "deny";
        bool done = false;
        uint guard = 0;
        SourceFunc resume = show_permission.callback;

        var dialog = new Singularity.Shell.ShellDialog.anchored(this, true, true, true, true);
        GLib.Func<string> finish = (d) => {
            if (done) return;
            decision = d;
            done = true;
            if (guard != 0) {
                Source.remove(guard);
                guard = 0;
            }
            dialog.close_dialog();
            Idle.add(() => {
                resume();
                return Source.REMOVE;
            });
        };
        dialog.add_css_class("permission-dialog");

        var card = new Gtk.Box(Gtk.Orientation.VERTICAL, 16);
        card.halign = Gtk.Align.CENTER;
        card.valign = Gtk.Align.CENTER;
        card.add_css_class("power-card");
        card.margin_top = 28;
        card.margin_bottom = 28;
        card.margin_start = 40;
        card.margin_end = 40;

        // Capability prompts use category "cap.<name>" and carry the app's
        // executable path as the resource. They render Android-style: a
        // capability icon and a human label, and the raw exe path is NOT shown
        // (the reason already reads "<app> wants to use the Camera"). The
        // decision the broker persists stays keyed on that resource (the exe
        // path), so "Always" trusts the app for that capability, not a name.
        bool is_capability = category.has_prefix("cap.");
        string icon_name = "dialog-question-symbolic";
        string cat_display = category;
        switch (category) {
            case "network": icon_name = "network-wired-symbolic"; cat_display = "Network"; break;
            case "device": icon_name = "computer-symbolic"; cat_display = "Device"; break;
            case "filesystem": icon_name = "folder-symbolic"; cat_display = "Filesystem"; break;
            case "dbus.sensitive": icon_name = "dialog-password-symbolic"; cat_display = "D-Bus"; break;
            case "cap.camera": icon_name = "camera-photo-symbolic"; cat_display = "Camera"; break;
            case "cap.microphone": icon_name = "audio-input-microphone-symbolic"; cat_display = "Microphone"; break;
            case "cap.gpu": icon_name = "video-display-symbolic"; cat_display = "Graphics acceleration"; break;
            case "cap.input": icon_name = "input-keyboard-symbolic"; cat_display = "Input devices"; break;
            case "cap.usb": icon_name = "drive-removable-media-symbolic"; cat_display = "USB devices"; break;
        }

        var icon = new Gtk.Image.from_icon_name(icon_name);
        icon.pixel_size = 56;
        card.append(icon);

        var title_lbl = new Gtk.Label(is_capability ? cat_display : _("Permission Request"));
        title_lbl.add_css_class("title-1");
        card.append(title_lbl);

        var reason_lbl = new Gtk.Label(reason);
        reason_lbl.add_css_class("dim-label");
        reason_lbl.add_css_class("body");
        reason_lbl.wrap = true;
        reason_lbl.max_width_chars = 52;
        reason_lbl.justify = Gtk.Justification.CENTER;
        card.append(reason_lbl);

        // Only the technical (network/device/...) prompts show the raw resource.
        // Capability prompts keep it clean (no exe path in the UI).
        if (!is_capability) {
            var detail_lbl = new Gtk.Label(_("%s: %s").printf(cat_display, resource));
            detail_lbl.add_css_class("dim-label");
            detail_lbl.wrap = true;
            detail_lbl.max_width_chars = 52;
            detail_lbl.justify = Gtk.Justification.CENTER;
            card.append(detail_lbl);
        }

        var group = new Singularity.Widgets.PreferencesGroup();
        var allow_row = new Singularity.Widgets.ActionRow(_("Allow"), _("Grant this time only"));
        allow_row.activated.connect(() => finish("allow"));
        group.add_row(allow_row);

        var session_row = new Singularity.Widgets.ActionRow(_("This Session"), _("Grant until you log out"));
        session_row.activated.connect(() => finish("allow_session"));
        group.add_row(session_row);

        var always_row = new Singularity.Widgets.ActionRow(_("Always"),
            is_capability ? _("Always allow this app") : _("Remember and never ask again"));
        always_row.activated.connect(() => finish("allow_always"));
        group.add_row(always_row);

        card.append(group);

        var deny_btn = new Gtk.Button.with_label(_("Deny"));
        deny_btn.add_css_class("pill");
        deny_btn.add_css_class("destructive-action");
        deny_btn.width_request = 128;
        deny_btn.halign = Gtk.Align.CENTER;
        deny_btn.margin_top = 4;
        deny_btn.clicked.connect(() => finish("deny"));
        card.append(deny_btn);

        dialog.content_box.append(card);

        dialog.close_request.connect(() => {
            finish("deny");
            return false;
        });

        dialog.open_dialog();
        guard = Timeout.add_seconds(PROMPT_TIMEOUT_SECONDS, () => {
            guard = 0;
            finish("deny");
            return Source.REMOVE;
        });
        yield;

        return decision;
    }

    public async bool show_confirm(string title, string body) throws IOError {
        return (yield run_confirm(title, body, "dialog-question-symbolic", _("Cancel"), _("Confirm"))) == 1;
    }

    public async bool show_choice(string title, string body, string allow_label, string block_label) {
        return (yield run_confirm(title, body, "dialog-warning-symbolic", allow_label, block_label)) == 0;
    }

    private async int run_confirm(string title, string body, string icon_name, string left_label, string right_label) {
        int confirmed = -1;
        bool done = false;
        uint guard = 0;
        SourceFunc resume = run_confirm.callback;

        var dialog = new Singularity.Shell.ShellDialog.anchored(this, true, true, true, true);
        GLib.Func<int> finish = (answer) => {
            if (done) return;
            confirmed = answer;
            done = true;
            if (guard != 0) {
                Source.remove(guard);
                guard = 0;
            }
            dialog.close_dialog();
            Idle.add(() => {
                resume();
                return Source.REMOVE;
            });
        };
        dialog.add_css_class("permission-dialog");

        var card = new Gtk.Box(Gtk.Orientation.VERTICAL, 16);
        card.halign = Gtk.Align.CENTER;
        card.valign = Gtk.Align.CENTER;
        card.add_css_class("power-card");
        card.margin_top = 28;
        card.margin_bottom = 28;
        card.margin_start = 40;
        card.margin_end = 40;

        var icon = new Gtk.Image.from_icon_name(icon_name);
        icon.pixel_size = 56;
        card.append(icon);

        var title_lbl = new Gtk.Label(title);
        title_lbl.add_css_class("title-1");
        title_lbl.wrap = true;
        title_lbl.max_width_chars = 52;
        title_lbl.justify = Gtk.Justification.CENTER;
        card.append(title_lbl);

        var body_lbl = new Gtk.Label(body);
        body_lbl.add_css_class("dim-label");
        body_lbl.add_css_class("body");
        body_lbl.wrap = true;
        body_lbl.max_width_chars = 52;
        body_lbl.justify = Gtk.Justification.CENTER;
        card.append(body_lbl);

        var buttons = new Gtk.Box(Gtk.Orientation.HORIZONTAL, 12);
        buttons.halign = Gtk.Align.CENTER;
        buttons.margin_top = 8;

        var cancel_btn = new Gtk.Button.with_label(left_label);
        cancel_btn.add_css_class("pill");
        cancel_btn.width_request = 128;
        cancel_btn.clicked.connect(() => finish(0));
        buttons.append(cancel_btn);

        var confirm_btn = new Gtk.Button.with_label(right_label);
        confirm_btn.add_css_class("pill");
        confirm_btn.add_css_class("suggested-action");
        confirm_btn.width_request = 128;
        confirm_btn.clicked.connect(() => finish(1));
        buttons.append(confirm_btn);

        card.append(buttons);
        dialog.content_box.append(card);

        dialog.close_request.connect(() => {
            finish(-1);
            return false;
        });

        dialog.open_dialog();
        guard = Timeout.add_seconds(PROMPT_TIMEOUT_SECONDS, () => {
            guard = 0;
            finish(-1);
            return Source.REMOVE;
        });
        yield;

        return confirmed;
    }

    public void add_favorite(string app_id) throws IOError {
        Idle.add(() => {
            Singularity.AppSystem.get_default().pin_app(app_id);
            return false;
        });
    }

    public void remove_favorite(string app_id) throws IOError {
        Idle.add(() => {
            Singularity.AppSystem.get_default().unpin_app(app_id);
            return false;
        });
    }

    public void move_favorite(string app_id, int position) throws IOError {
        Idle.add(() => {
            Singularity.AppSystem.get_default().move_pinned_app(app_id, position);
            return false;
        });
    }

    public void switch_windows_next() throws IOError {
        Idle.add(() => {
            if (app_switcher == null || !app_switcher.visible) {
                if (app_switcher != null) { app_switcher.sensitive = false; app_switcher.destroy(); }
                app_switcher = new Singularity.AppSwitcher(this);
            }
            app_switcher.show_and_cycle_next();
            return false;
        });
    }

    public void switch_windows_prev() throws IOError {
        Idle.add(() => {
            if (app_switcher == null || !app_switcher.visible) {
                if (app_switcher != null) { app_switcher.sensitive = false; app_switcher.destroy(); }
                app_switcher = new Singularity.AppSwitcher(this);
            }
            app_switcher.show_and_cycle_prev();
            return false;
        });
    }

    private void sync_file_history() {
        bool enabled = settings.get_boolean(Singularity.Runtime.FILE_HISTORY_KEY);
        var source = GLib.SettingsSchemaSource.get_default();
        var schema = source != null ? source.lookup("org.gnome.desktop.privacy", true) : null;
        if (schema != null && schema.has_key("remember-recent-files")) {
            var privacy = new GLib.Settings.full(schema, null, null);
            if (privacy.get_boolean("remember-recent-files") != enabled)
                privacy.set_boolean("remember-recent-files", enabled);
        }
        var gtk_settings = Gtk.Settings.get_default();
        if (gtk_settings != null) gtk_settings.gtk_recent_files_enabled = enabled;
    }

    private bool _autostart_done = false;

    private void launch_autostart_apps() {
        if (_autostart_done) return;
        _autostart_done = true;
        if (Environment.get_variable("SINGULARITY_SHELL_RESTARTED") != null) return;
        var manager = new Singularity.AutostartManager();
        foreach (var path in manager.launchable_entries()) {
            var info = new GLib.DesktopAppInfo.from_filename(path);
            if (info == null) continue;
            try {
                info.launch(null, null);
            } catch (GLib.Error e) {
                warning("autostart: failed to launch %s: %s", path, e.message);
            }
        }
    }

    private void launch_first_run_tour() {
        if (Environment.get_variable("SINGULARITY_SHELL_RESTARTED") != null) return;
        var schema = GLib.SettingsSchemaSource.get_default()?.lookup("dev.sinty.desktop", true);
        if (schema == null || !schema.has_key("show-tour")) return;
        var settings = new GLib.Settings("dev.sinty.desktop");
        if (!settings.get_boolean("show-tour")) return;
        var info = new GLib.DesktopAppInfo("dev.sinty.tour.desktop");
        if (info == null) return;
        settings.set_boolean("show-tour", false);
        try {
            info.launch(null, null);
        } catch (GLib.Error e) {
            warning("tour: %s", e.message);
        }
    }

    private void apply_x_font_settings() {
        string antialias = "grayscale";
        string hinting = "slight";
        string rgba_order = "rgb";
        string font_name = "Sans 10";
        double text_scale = 1.0;
        int cursor_size = 24;

        var src = GLib.SettingsSchemaSource.get_default();
        if (src != null && src.lookup("org.gnome.desktop.interface", true) != null) {
            var iface = new GLib.Settings("org.gnome.desktop.interface");
            var schema = iface.settings_schema;
            if (schema.has_key("font-antialiasing"))
                antialias = iface.get_string("font-antialiasing");
            if (schema.has_key("font-hinting"))
                hinting = iface.get_string("font-hinting");
            if (schema.has_key("font-rgba-order"))
                rgba_order = iface.get_string("font-rgba-order");
            if (schema.has_key("font-name"))
                font_name = iface.get_string("font-name");
            if (schema.has_key("text-scaling-factor"))
                text_scale = iface.get_double("text-scaling-factor");
            if (schema.has_key("cursor-size"))
                cursor_size = iface.get_int("cursor-size");
        }

        if (text_scale <= 0.0) text_scale = 1.0;
        int antialias_value = antialias == "none" ? 0 : 1;
        int hinting_value = hinting == "none" ? 0 : 1;
        string hintstyle = "hint" + hinting;
        if (rgba_order == "rgba") rgba_order = "rgb";
        string rgba = antialias == "rgba" ? rgba_order : "none";
        int dpi = (int) (96.0 * text_scale + 0.5);
        int xsettings_dpi = dpi * 1024;

        string res = "Xft.antialias:\t%d\n".printf(antialias_value)
            + "Xft.hinting:\t%d\n".printf(hinting_value)
            + "Xft.hintstyle:\t%s\n".printf(hintstyle)
            + "Xft.rgba:\t%s\n".printf(rgba)
            + "Xft.lcdfilter:\tlcddefault\n"
            + "Xft.dpi:\t%d\n".printf(dpi);

        write_xwayland_xinitrc(res, settings.get_string("cursor-theme"), cursor_size);

        if (GLib.Environment.get_variable("DISPLAY") != null) {
            try {
                var xrdb = new GLib.Subprocess(GLib.SubprocessFlags.STDIN_PIPE
                    | GLib.SubprocessFlags.STDERR_SILENCE, "xrdb", "-merge");
                xrdb.communicate_utf8_async(res, null, null);
            } catch (GLib.Error e) {
                warning("x font settings: xrdb merge failed: %s", e.message);
            }
        }

        try {
            string escaped_font = font_name.replace("\\", "\\\\").replace("\"", "\\\"");
            Singularity.XSettingsDaemon.get_default().update(
                { "Gtk/FontName", "Xft/Antialias", "Xft/Hinting", "Xft/HintStyle",
                  "Xft/RGBA", "Xft/Lcdfilter", "Xft/DPI" },
                { "Gtk/FontName \"%s\"".printf(escaped_font),
                  "Xft/Antialias %d".printf(antialias_value),
                  "Xft/Hinting %d".printf(hinting_value),
                  "Xft/HintStyle \"%s\"".printf(hintstyle),
                  "Xft/RGBA \"%s\"".printf(rgba),
                  "Xft/Lcdfilter \"lcddefault\"",
                  "Xft/DPI %d".printf(xsettings_dpi) });
        } catch (GLib.Error e) {
            warning("x font settings: failed to update xsettingsd: %s", e.message);
        }
    }

    private void write_xwayland_xinitrc(string font_resources, string cursor_theme, int cursor_size) {
        const string marker_start = "# BEGIN SINGULARITY XRESOURCES";
        const string marker_end = "# END SINGULARITY XRESOURCES";
        try {
            string dir = GLib.Path.build_filename(GLib.Environment.get_user_config_dir(), "labwc");
            GLib.DirUtils.create_with_parents(dir, 0700);
            string path = GLib.Path.build_filename(dir, "xinitrc");
            string existing = "";
            string body = "";
            bool skip = false;
            if (GLib.FileUtils.test(path, FileTest.EXISTS))
                GLib.FileUtils.get_contents(path, out existing);
            if (existing != "") {
                string[] lines = existing.split("\n");
                for (int i = 0; i < lines.length; i++) {
                    string line = lines[i];
                    if (line == marker_start) {
                        skip = true;
                        continue;
                    }
                    if (skip) {
                        if (line == marker_end) skip = false;
                        continue;
                    }
                    if (i + 1 < lines.length || line != "") body += line + "\n";
                }
            }
            if (body.strip() == "") body = "#!/bin/sh\n";
            string theme = cursor_theme.replace("\n", "").replace("\r", "");
            body += marker_start;
            body += "\n";
            body += "xrdb -merge <<'SINGULARITY_XRESOURCES'\n";
            body += font_resources;
            body += "Xcursor.theme:\t%s\n".printf(theme);
            body += "Xcursor.size:\t%d\n".printf(cursor_size);
            body += "SINGULARITY_XRESOURCES\n";
            body += marker_end;
            body += "\n";
            GLib.FileUtils.set_contents(path, body);
            Posix.chmod(path, 0700);
        } catch (GLib.Error e) {
            warning("x font settings: failed to update labwc xinitrc: %s", e.message);
        }
    }

    private static string cursor_search_path() {
        string[] dirs = {
            GLib.Path.build_filename(GLib.Environment.get_user_data_dir(), "icons"),
            GLib.Path.build_filename(GLib.Environment.get_home_dir(), ".icons")
        };
        foreach (unowned string d in GLib.Environment.get_system_data_dirs())
            dirs += GLib.Path.build_filename(d, "icons");
        dirs += "/usr/share/icons";
        dirs += "/usr/share/pixmaps";
        var seen = new GLib.GenericSet<string>(str_hash, str_equal);
        string[] unique = {};
        foreach (string d in dirs) {
            if (seen.contains(d)) continue;
            seen.add(d);
            unique += d;
        }
        return string.joinv(":", unique);
    }

    private void apply_cursor_theme() {
        string theme = settings.get_string("cursor-theme");
        if (theme == "") return;
        GLib.Environment.set_variable("XCURSOR_PATH", cursor_search_path(), true);

        var gtk_settings = Gtk.Settings.get_default();
        if (gtk_settings != null) gtk_settings.gtk_cursor_theme_name = theme;

        // Sync to the XDG interface settings (the portal proxies cursor-theme,
        // so Wayland apps follow) and export XCURSOR_THEME for newly spawned
        // apps and the compositor.
        var src = GLib.SettingsSchemaSource.get_default();
        if (src != null && src.lookup("org.gnome.desktop.interface", true) != null) {
            var iface = new GLib.Settings("org.gnome.desktop.interface");
            if (iface.get_string("cursor-theme") != theme)
                iface.set_string("cursor-theme", theme);
        }
        GLib.Environment.set_variable("XCURSOR_THEME", theme, true);

        try {
            Singularity.XSettingsDaemon.get_default().update(
                { "Gtk/CursorThemeName" }, { "Gtk/CursorThemeName \"%s\"".printf(theme) });
        } catch (GLib.Error e) {
            warning("cursor theme: failed to update xsettingsd: %s", e.message);
        }

        // The running compositor only reads XCURSOR_THEME/XCURSOR_SIZE from its
        // own environment, so exporting them here does not change the live
        // pointer. labwc re-reads ~/.config/labwc/environment and reloads the
        // cursor on SIGHUP, so persist the values there and reconfigure (#149).
        int cursor_size = 24;
        if (src != null && src.lookup("org.gnome.desktop.interface", true) != null) {
            var iface = new GLib.Settings("org.gnome.desktop.interface");
            int sz = iface.get_int("cursor-size");
            if (sz > 0) cursor_size = sz;
        }
        try {
            string env_dir = GLib.Path.build_filename(
                GLib.Environment.get_user_config_dir(), "labwc");
            GLib.DirUtils.create_with_parents(env_dir, 0700);
            string env_path = GLib.Path.build_filename(env_dir, "environment");
            string body = "";
            string existing = "";
            if (GLib.FileUtils.test(env_path, FileTest.EXISTS) &&
                GLib.FileUtils.get_contents(env_path, out existing)) {
                foreach (string line in existing.split("\n")) {
                    string s = line.strip();
                    if (s == "" || s.has_prefix("XCURSOR_THEME") ||
                        s.has_prefix("XCURSOR_SIZE") || s.has_prefix("XCURSOR_PATH")) continue;
                    body += line + "\n";
                }
            }
            body += "XCURSOR_THEME=%s\n".printf(theme);
            body += "XCURSOR_SIZE=%d\n".printf(cursor_size);
            body += "XCURSOR_PATH=%s\n".printf(cursor_search_path());
            GLib.FileUtils.set_contents(env_path, body);
            Process.spawn_command_line_async("labwc --reconfigure");
        } catch (GLib.Error e) {
            warning("cursor theme: failed to update labwc environment: %s", e.message);
        }

        // XWayland apps that use libXcursor directly (Qt, Java, games, Wine)
        // read Xcursor.theme/Xcursor.size from the X resource database, not
        // XSETTINGS, so without this they fall back to the default cursor
        // (#154). Merge them into RESOURCE_MANAGER for newly spawned X apps.
        if (GLib.Environment.get_variable("DISPLAY") != null) {
            try {
                var xrdb = new GLib.Subprocess(GLib.SubprocessFlags.STDIN_PIPE
                    | GLib.SubprocessFlags.STDERR_SILENCE, "xrdb", "-merge");
                xrdb.communicate_utf8_async(
                    "Xcursor.theme: %s\nXcursor.size: %d\n".printf(theme, cursor_size),
                    null, null);
            } catch (GLib.Error e) {
                warning("cursor theme: failed to merge Xcursor resources: %s", e.message);
            }
        }
    }

    private void apply_icon_theme() {
        string theme = settings.get_string("icon-theme");
        if (theme == "") return;
        theme = Singularity.Style.StyleManager.resolve_icon_theme(theme);

        var gtk_settings = Gtk.Settings.get_default();
        if (gtk_settings != null) gtk_settings.gtk_icon_theme_name = theme;

        var src = GLib.SettingsSchemaSource.get_default();
        if (src != null && src.lookup("org.gnome.desktop.interface", true) != null) {
            var iface = new GLib.Settings("org.gnome.desktop.interface");
            if (iface.get_string("icon-theme") != theme)
                iface.set_string("icon-theme", theme);
        }

        try {
            Singularity.XSettingsDaemon.get_default().update(
                { "Net/IconThemeName" }, { "Net/IconThemeName \"%s\"".printf(theme) });
        } catch (GLib.Error e) {
            warning("icon theme: failed to update xsettingsd: %s", e.message);
        }
    }

    private void apply_window_management_settings() {
        bool force_ssd = settings.get_boolean("force-ssd");
        if (force_ssd) {
            GLib.Environment.set_variable("GTK_CSD", "0", true);
            GLib.Environment.set_variable("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1", true);
            GLib.Environment.unset_variable("QT_WAYLAND_FORCE_LIBDECOR");
        } else {
            GLib.Environment.unset_variable("GTK_CSD");
            GLib.Environment.unset_variable("QT_WAYLAND_DISABLE_WINDOWDECORATION");
            GLib.Environment.unset_variable("QT_WAYLAND_FORCE_LIBDECOR");
        }
    }

    private static bool appmenu_module_in_dir(string dir) {
        string module = "libappmenu-gtk-module.so";
        return FileUtils.test(GLib.Path.build_filename(dir, module), FileTest.EXISTS)
            || FileUtils.test(GLib.Path.build_filename(dir, "modules", module), FileTest.EXISTS)
            || FileUtils.test(GLib.Path.build_filename(dir, "gtk-3.0", "modules", module), FileTest.EXISTS);
    }

    private static bool appmenu_gtk_module_available() {
        string gtk_path = GLib.Environment.get_variable("GTK_PATH") ?? "";
        foreach (string dir in gtk_path.split(":")) {
            if (dir != "" && appmenu_module_in_dir(dir)) return true;
        }

        string[] roots = {
            "/usr/lib", "/usr/lib64", "/usr/local/lib", "/usr/local/lib64",
            "/opt/local/lib", "/opt/local/lib64", "/app/lib", "/app/lib64",
            "/run/host/usr/lib", "/run/host/usr/lib64"
        };
        foreach (string root in roots) {
            if (appmenu_module_in_dir(root)) return true;
            try {
                var dir = GLib.Dir.open(root);
                string? name;
                while ((name = dir.read_name()) != null) {
                    if (appmenu_module_in_dir(GLib.Path.build_filename(root, name))) return true;
                }
            } catch (GLib.FileError e) { }
        }
        return false;
    }

    private void ensure_global_menu_support() {
        bool gtk_menu_enabled = settings.get_boolean("global-menu-enabled")
            && appmenu_gtk_module_available();

        // 1. GSettings: Tell GTK that the shell shows the menubar
        try {
            var gtk_settings = new GLib.Settings("org.gnome.desktop.interface");
            var keys = gtk_settings.settings_schema.list_keys();
            bool has_key = false;
            foreach (var key in keys) {
                if (key == "gtk-shell-shows-menubar") { has_key = true; break; }
            }
            if (has_key) {
                gtk_settings.set_boolean("gtk-shell-shows-menubar", gtk_menu_enabled);
            }
        } catch (GLib.Error e) {
            warning("Could not set GSettings for global menu: %s", e.message);
        }

        // 2. XSettings: Support for XWayland and older apps
        try {
            Singularity.XSettingsDaemon.get_default().update(
                { "Gtk/ShellShowsMenubar" },
                { "Gtk/ShellShowsMenubar %d".printf(gtk_menu_enabled ? 1 : 0) });
        } catch (GLib.Error e) {
            warning("Could not configure xsettingsd: %s", e.message);
        }

        // 3. Environment variables: Force apps to use the menu proxy
        if (gtk_menu_enabled) GLib.Environment.set_variable("UBUNTU_MENUPROXY", "1", true);
        else GLib.Environment.unset_variable("UBUNTU_MENUPROXY");

        string current_modules = GLib.Environment.get_variable("GTK_MODULES") ?? "";
        string new_modules = "";
        foreach (string module in current_modules.split(":")) {
            string name = module.strip();
            if (name == "" || name == "appmenu-gtk-module") continue;
            new_modules += (new_modules == "" ? "" : ":") + name;
        }
        if (gtk_menu_enabled)
            new_modules += (new_modules == "" ? "" : ":") + "appmenu-gtk-module";
        if (new_modules == "") GLib.Environment.unset_variable("GTK_MODULES");
        else GLib.Environment.set_variable("GTK_MODULES", new_modules, true);
    }

    public static int main(string[] args) {
        Singularity.InputMethodService.prepare_environment();
        // Isolated AT-SPI helper modes: run the scan/activate in a throwaway
        // process so a fatal libatspi abort can never take down the shell.
        if (args.length >= 3 && args[1] == "--atspi-menu") {
            return Singularity.AtSpiMenuProvider.run_scan(args[2]);
        }
        if (args.length >= 4 && args[1] == "--atspi-activate") {
            return Singularity.AtSpiMenuProvider.run_activate(args[2], args[3]);
        }
        // Internationalization: resolve the locale dir from the install prefix
        // (next to our binary) so translations work whatever the prefix.
        Intl.setlocale(LocaleCategory.ALL, "");
        string locale_dir = "/usr/share/locale";
        try {
            string exe = GLib.FileUtils.read_link("/proc/self/exe");
            locale_dir = GLib.Path.build_filename(
                GLib.Path.get_dirname(GLib.Path.get_dirname(exe)), "share", "locale");
        } catch (GLib.Error e) { }
        Intl.bindtextdomain("singularity-desktop", locale_dir);
        Intl.bind_textdomain_codeset("singularity-desktop", "UTF-8");
        Intl.textdomain("singularity-desktop");
        if (args.length >= 2 && args[1] == "--keyboard") {
            return Singularity.KeyboardMode.launch(args);
        }

        // Must run before GTK/Mesa spin up their worker threads so the cap
        // applies to every arena they would otherwise each create.
        Singularity.cap_malloc_arenas();
        // Don't keep a large herd of idle worker threads alive.
        GLib.ThreadPool.set_max_unused_threads(2);
        Environment.set_variable("GDK_BACKEND", "wayland", true);
        if (Environment.get_variable("GSK_RENDERER") == null) {
            var rs = GLib.SettingsSchemaSource.get_default();
            if (rs != null && rs.lookup("dev.sinty.desktop", true) != null) {
                string mode = new GLib.Settings("dev.sinty.desktop").get_string("rendering-mode");
                if (mode == "hardware") Environment.set_variable("GSK_RENDERER", "gl", true);
                else if (mode == "software") Environment.set_variable("GSK_RENDERER", "cairo", true);
            }
        }
        string? wayland_display = Environment.get_variable("WAYLAND_DISPLAY");
        if (wayland_display == null) {
            printerr("WARNING: WAYLAND_DISPLAY is not set!\n");
        }
        // Log under the user-owned XDG state dir, not a predictable name in
        // world-writable /tmp (which a symlink there could hijack).
        string log_dir = GLib.Path.build_filename(GLib.Environment.get_user_state_dir(), "singularity");
        GLib.DirUtils.create_with_parents(log_dir, 0700);
        string log_path = GLib.Path.build_filename(log_dir, "singularity-desktop.log");
        // Keep five bounded session logs so a crash survives later restarts.
        for (int i = 5; i > 1; i--) {
            string previous = "%s.%d".printf(log_path, i - 1);
            if (FileUtils.test(previous, FileTest.EXISTS))
                FileUtils.rename(previous, "%s.%d".printf(log_path, i));
        }
        if (FileUtils.test(log_path, FileTest.EXISTS)) {
            FileUtils.rename(log_path, log_path + ".1");
        }
        try {
            int log_fd = Posix.open(log_path, Posix.O_WRONLY | Posix.O_CREAT | Posix.O_TRUNC, 0644);
            if (log_fd >= 0) {
                Posix.dup2(log_fd, Posix.STDOUT_FILENO);
                Posix.dup2(log_fd, Posix.STDERR_FILENO);
            }
        } catch (GLib.Error e) {
            printerr("Failed to setup logging: %s\n", e.message);
        }
        string host_bus_socket = "/run/host/run/dbus/system_bus_socket";
        string? system_bus_override = Environment.get_variable("SINGULARITY_SYSTEM_BUS");
        if (system_bus_override != null && system_bus_override != "") {
            Environment.set_variable("DBUS_SYSTEM_BUS_ADDRESS", system_bus_override, true);
        } else if (FileUtils.test(host_bus_socket, FileTest.EXISTS)) {
            Environment.set_variable("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=" + host_bus_socket, true);
        }
        if (Environment.get_variable("GSETTINGS_SCHEMA_DIR") == null) {
            try {
                string exe_path = FileUtils.read_link("/proc/self/exe");
                var exe_dir = File.new_for_path(exe_path).get_parent();
                var schema_dir = exe_dir.get_child("data");
                if (schema_dir.get_child("gschemas.compiled").query_exists()) {
                    Environment.set_variable("GSETTINGS_SCHEMA_DIR", schema_dir.get_path(), true);
                }
            } catch (GLib.Error e) { }
        }
        var app = new SingularityApp();
        return app.run(args);
    }
}
