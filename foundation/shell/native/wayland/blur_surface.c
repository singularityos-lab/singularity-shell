#define _POSIX_C_SOURCE 200809L

#include <sit/sit.h>
#include <wayland-client.h>

#ifdef SIT_WINDOWING_WAYLAND
#include <sit/display/wayland/sitwayland.h>
#endif

#include "blur_surface.h"

void
singularity_surface_set_input_passthrough(SitWidget *widget)
{
#ifdef SIT_WINDOWING_WAYLAND
	SitDisplay *sit_display = sit_widget_get_display(widget);
	if (!SIT_IS_WAYLAND_DISPLAY(sit_display)) {
		return;
	}

	SitSurface *native_surface = sit_native_get_surface(SIT_NATIVE(widget));
	if (!native_surface || !SIT_IS_WAYLAND_SURFACE(native_surface)) {
		return;
	}

	struct wl_compositor *compositor =
		sit_wayland_display_get_wl_compositor(SIT_WAYLAND_DISPLAY(sit_display));
	struct wl_surface *wl_surface =
		sit_wayland_surface_get_wl_surface(SIT_WAYLAND_SURFACE(native_surface));
	if (!compositor || !wl_surface) {
		return;
	}

	struct wl_region *empty = wl_compositor_create_region(compositor);
	wl_surface_set_input_region(wl_surface, empty);
	wl_region_destroy(empty);
	wl_surface_commit(wl_surface);
#else
	(void)widget;
#endif
}
