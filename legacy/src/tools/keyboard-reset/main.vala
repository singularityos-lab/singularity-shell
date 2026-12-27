// singularity-keyboard-reset: fixes zombie EXCLUSIVE layer surfaces in labwc.
//
// When a Wayland client (e.g. slurp) exits abruptly without unmapping its
// EXCLUSIVE layer-shell surfaces, labwc's seat->focused_layer stays pointing
// at the dead surfaces and blocks all keybinds.
//
// This tool creates a new EXCLUSIVE surface, then closes it properly via GTK
// (which sends a real wl_surface unmap before disconnect). That triggers
// labwc's handle_unmap, try_to_focus_next_layer_or_toplevel(), which finds
// no remaining EXCLUSIVE surfaces and restores keyboard focus.
using Sit;
using Sit.LayerShell;

void main() {
    Sit.init();
    var win = new Sit.Window();
    Sit.LayerShell.init_for_window(win);
    Sit.LayerShell.set_layer(win, Sit.LayerShell.Layer.OVERLAY);
    Sit.LayerShell.set_keyboard_mode(win, Sit.LayerShell.KeyboardMode.EXCLUSIVE);
    Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.TOP, true);
    Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.BOTTOM, true);
    Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.LEFT, true);
    Sit.LayerShell.set_anchor(win, Sit.LayerShell.Edge.RIGHT, true);
    Sit.LayerShell.set_exclusive_zone(win, -1);
    win.present();

    var loop = new GLib.MainLoop();
    // Wait two frames so the surface is committed/mapped in labwc,
    // then destroy it properly so handle_unmap fires in the compositor.
    GLib.Timeout.add(200, () => {
        win.destroy();
        loop.quit();
        return GLib.Source.REMOVE;
    });
    loop.run();
}
