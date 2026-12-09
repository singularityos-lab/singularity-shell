using Sit;

namespace Singularity {

    public class PrivacyIndicator : Sit.Button {
        private static bool _styled = false;
        private ulong _changed_id = 0;
        private Image camera;
        private Image microphone;
        private Image location;

        public PrivacyIndicator() {
            Object();
            ensure_style();
            has_frame = false;
            valign = Align.CENTER;
            visible = false;
            add_css_class("system-pill-button");
            add_css_class("privacy-indicator");
            var box = new Box(Orientation.HORIZONTAL, 4);
            camera = icon("camera-web-symbolic");
            microphone = icon("audio-input-microphone-symbolic");
            location = icon("find-location-symbolic");
            box.append(camera);
            box.append(microphone);
            box.append(location);
            set_child(box);
            clicked.connect(() => {
                var app = GLib.Application.get_default() as SingularityApp;
                if (app != null) app.open_settings_page(Singularity.SidebarPages.PrivacyLogPage.PAGE);
            });
            var guard = Privacy.Guard.get_default();
            _changed_id = guard.changed.connect(() => sync(guard));
            sync(guard);
        }

        private static Image icon(string name) {
            var image = new Image.from_icon_name(name);
            image.pixel_size = 16;
            image.visible = false;
            return image;
        }

        public override void dispose() {
            if (_changed_id != 0) {
                Privacy.Guard.get_default().disconnect(_changed_id);
                _changed_id = 0;
            }
            base.dispose();
        }

        private void sync(Privacy.Guard guard) {
            string[] cam = guard.live("camera");
            string[] mic = guard.live("microphone");
            string[] loc = guard.live("location");
            camera.visible = cam.length > 0;
            microphone.visible = mic.length > 0;
            location.visible = loc.length > 0;
            visible = camera.visible || microphone.visible || location.visible;
            string[] lines = {};
            if (cam.length > 0) lines += _("Camera: %s").printf(string.joinv(", ", cam));
            if (mic.length > 0) lines += _("Microphone: %s").printf(string.joinv(", ", mic));
            if (loc.length > 0) lines += _("Location: %s").printf(string.joinv(", ", loc));
            tooltip_text = string.joinv("\n", lines);
            update_property(Sit.AccessibleProperty.LABEL, tooltip_text, -1);
        }

        private static void ensure_style() {
            if (_styled) return;
            var display = Sit.Display.get_default();
            if (display == null) return;
            _styled = true;
            var provider = new Sit.CssProvider();
            provider.load_from_data(CSS.data);
            Sit.StyleContext.add_provider_for_display(display, provider, Sit.STYLE_PROVIDER_PRIORITY_USER);
        }

        private const string CSS = """
.system-pill-button.privacy-indicator {
    background-color: alpha(@success_color, 0.9);
}
.system-pill-button.privacy-indicator image {
    color: #1c1c1c;
}
""";
    }
}
