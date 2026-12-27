using Sit;

namespace Singularity {

    /**
     * Hide a layer-shell window and drop its GdkSurface.
     *
     * GTK keeps one wl_surface alive across hide/show, while gtk4-layer-shell
     * destroys the zwlr_layer_surface_v1 at unmap and creates a NEW one over
     * that same wl_surface on the next open. wl_surface state is persistent, so
     * a frame that lands after the unmap leaves a buffer attached, and creating
     * a layer surface over a surface that still holds a buffer is a client
     * error the compositor answers by killing the connection:
     *
     *     Gdk-Message: Error 71 (Protocol error) dispatching to Wayland display
     *     zwlr_layer_surface_v1 has never been configured
     *
     * Whether the stray frame lands is a race on wl_buffer.release, which is
     * why a window would survive a variable number of open/close cycles before
     * dying. Dropping the GdkSurface means the next open allocates a fresh
     * wl_surface that cannot carry a stale buffer.
     *
     * This is the same sequence gtk4-layer-shell performs internally in
     * gtk_layer_surface_remap(), so it is a supported, exercised path.
     * unrealize() on a never-realized widget is a documented no-op, which makes
     * this safe to call from a constructor-time hide.
     *
     * The cast matters: GtkWindow implements GtkNative, so a bare unrealize()
     * binds to gtk_native_unrealize -- an internal vfunc -- rather than
     * gtk_widget_unrealize. Verified by inspecting the C that valac emits for
     * each spelling.
     */
    /**
     * Whether destroy() has already been called on a window.
     *
     * GTK4's gtk_window_destroy() only hides the window and drops it from the
     * toplevel list. dispose() does not run until the last reference goes, and
     * shell surfaces are kept alive by the signal closures that capture them,
     * so a destroyed surface keeps receiving signals and can be shown again.
     * Membership of the toplevel list is the one reliable marker.
     */
    public bool window_was_destroyed (Sit.Window window) {
        var toplevels = Sit.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            if (toplevels.get_item (i) == window) return false;
        }
        return true;
    }

    /**
     * Signal handlers a shell surface connected on objects that outlive it.
     *
     * A lambda that uses `this` holds a strong reference to its surface, so
     * every one of them has to be disconnected before the surface can be
     * released. Collect them here as they are connected and drop them all in
     * the surface's teardown.
     */
    public class SignalBag {
        private struct Entry {
            public Object emitter;
            public ulong id;
        }

        private Entry[] entries = {};

        public void add (Object emitter, ulong id) {
            if (id == 0) return;
            entries += Entry () { emitter = emitter, id = id };
        }

        public void clear () {
            foreach (var entry in entries) {
                if (SignalHandler.is_connected (entry.emitter, entry.id))
                    SignalHandler.disconnect (entry.emitter, entry.id);
            }
            entries = {};
        }
    }

    private void _collect_tree (Sit.Widget widget, GenericArray<Sit.Widget> widgets,
                                GenericArray<Object> controllers) {
        var list = widget.observe_controllers ();
        for (uint i = 0; i < list.get_n_items (); i++) controllers.add (list.get_item (i));
        // A scrolled window keeps pointers to its own scrollbars and reads
        // them when it is disposed, so only its content is ours to take apart.
        var scrolled = widget as Sit.ScrolledWindow;
        if (scrolled != null) {
            if (scrolled.child != null) {
                widgets.add (scrolled.child);
                _collect_tree (scrolled.child, widgets, controllers);
            }
            return;
        }
        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            widgets.add (child);
            _collect_tree (child, widgets, controllers);
        }
    }

    /**
     * Dispose a destroyed shell surface and everything inside it.
     *
     * destroy() leaves the window alive (see window_was_destroyed). Its own
     * widgets and event controllers carry lambdas that reference the window,
     * and the window references them through its fields, so the loop never
     * breaks on its own. Disposing each object drops its handlers, which
     * releases the window once nothing outside still holds it.
     *
     * Parents go before their children, and a child a custom parent left
     * attached is detached first: GTK requires a widget to have no parent by
     * the time it is disposed.
     */
    public void release_window_tree (Sit.Window window) {
        var widgets = new GenericArray<Sit.Widget> ();
        var controllers = new GenericArray<Object> ();
        _collect_tree (window, widgets, controllers);
        window.dispose ();
        for (int i = 0; i < widgets.length; i++) {
            // A scrolled window cannot be disposed twice, and it is disposed
            // again when the last reference goes. Emptying it is enough here.
            var scrolled = widgets[i] as Sit.ScrolledWindow;
            if (scrolled != null) {
                scrolled.child = null;
                continue;
            }
            if (widgets[i].get_parent () != null) widgets[i].unparent ();
            widgets[i].dispose ();
        }
        for (int i = 0; i < controllers.length; i++) controllers[i].dispose ();
    }

    public void close_layer_window (Sit.Window window) {
        ((Sit.Widget) window).hide ();
        ((Sit.Widget) window).unrealize ();
    }
}
