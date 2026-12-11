#define _POSIX_C_SOURCE 200809L

#include <sit/sit.h>
#include <string.h>
#include <wayland-client.h>

#ifdef SIT_WINDOWING_WAYLAND
#include <sit/display/wayland/sitwayland.h>
#endif

#include "motion_hints.h"
#include "singularity-motion-unstable-v1-client-protocol.h"

#ifdef SIT_WINDOWING_WAYLAND

static struct zsingularity_motion_manager_v1 *cached_manager;
static struct wl_display *cached_display;

static void
registry_global(void *data, struct wl_registry *registry, uint32_t name,
		const char *interface, uint32_t version)
{
	struct zsingularity_motion_manager_v1 **manager = data;
	if (strcmp(interface, zsingularity_motion_manager_v1_interface.name) != 0) {
		return;
	}
	*manager = wl_registry_bind(registry, name,
		&zsingularity_motion_manager_v1_interface, version < 3 ? version : 3);
}

static void
registry_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
	(void)data;
	(void)registry;
	(void)name;
}

static const struct wl_registry_listener registry_listener = {
	.global = registry_global,
	.global_remove = registry_global_remove,
};

static struct zsingularity_motion_manager_v1 *
get_manager(struct wl_display *display)
{
	if (display == cached_display) {
		return cached_manager;
	}
	struct zsingularity_motion_manager_v1 *manager = NULL;
	struct wl_event_queue *queue = wl_display_create_queue(display);
	if (!queue) {
		return NULL;
	}
	struct wl_registry *registry = wl_display_get_registry(display);
	wl_proxy_set_queue((struct wl_proxy *)registry, queue);
	wl_registry_add_listener(registry, &registry_listener, &manager);
	wl_display_roundtrip_queue(display, queue);
	if (manager) {
		wl_proxy_set_queue((struct wl_proxy *)manager, NULL);
	}
	wl_registry_destroy(registry);
	wl_event_queue_destroy(queue);
	cached_display = display;
	cached_manager = manager;
	return cached_manager;
}

static gboolean
resolve(SitWidget *window, struct zsingularity_motion_manager_v1 **manager,
		struct wl_surface **surface)
{
	SitDisplay *sit_display = sit_widget_get_display(window);
	if (!SIT_IS_WAYLAND_DISPLAY(sit_display)) {
		return FALSE;
	}
	*manager = get_manager(sit_wayland_display_get_wl_display(
		SIT_WAYLAND_DISPLAY(sit_display)));
	if (!*manager) {
		return FALSE;
	}
	if (!surface) {
		return TRUE;
	}
	SitNative *native = sit_widget_get_native(window);
	SitSurface *native_surface = native ? sit_native_get_surface(native) : NULL;
	if (!native_surface || !SIT_IS_WAYLAND_SURFACE(native_surface)) {
		return FALSE;
	}
	*surface = sit_wayland_surface_get_wl_surface(SIT_WAYLAND_SURFACE(native_surface));
	return *surface != NULL;
}

#endif

void
singularity_motion_hints_set_icon_rect(SitWidget *window, const char *app_id,
		int x, int y, int width, int height)
{
#ifdef SIT_WINDOWING_WAYLAND
	struct zsingularity_motion_manager_v1 *manager;
	struct wl_surface *surface;
	if (!app_id || !resolve(window, &manager, &surface)) {
		return;
	}
	zsingularity_motion_manager_v1_set_icon_rect(manager, surface, app_id,
		x, y, width, height);
#else
	(void)window;
	(void)app_id;
	(void)x;
	(void)y;
	(void)width;
	(void)height;
#endif
}

void
singularity_motion_hints_clear(SitWidget *window)
{
#ifdef SIT_WINDOWING_WAYLAND
	struct zsingularity_motion_manager_v1 *manager;
	struct wl_surface *surface;
	if (!resolve(window, &manager, &surface)) {
		return;
	}
	zsingularity_motion_manager_v1_clear_icon_rects(manager, surface);
#else
	(void)window;
#endif
}

gboolean
singularity_motion_hints_fade_windows(SitWidget *window, gboolean faded, guint duration_ms)
{
#ifdef SIT_WINDOWING_WAYLAND
	struct zsingularity_motion_manager_v1 *manager;
	if (!resolve(window, &manager, NULL)
			|| zsingularity_motion_manager_v1_get_version(manager)
				< ZSINGULARITY_MOTION_MANAGER_V1_FADE_WINDOWS_SINCE_VERSION) {
		return FALSE;
	}
	zsingularity_motion_manager_v1_fade_windows(manager, faded ? 1 : 0, duration_ms);
	SitDisplay *sit_display = sit_widget_get_display(window);
	wl_display_flush(sit_wayland_display_get_wl_display(
		SIT_WAYLAND_DISPLAY(sit_display)));
	return TRUE;
#else
	(void)window;
	(void)faded;
	(void)duration_ms;
	return FALSE;
#endif
}

void
singularity_motion_hints_launch(SitWidget *window, const char *app_id)
{
#ifdef SIT_WINDOWING_WAYLAND
	struct zsingularity_motion_manager_v1 *manager;
	if (!app_id || !resolve(window, &manager, NULL)) {
		return;
	}
	zsingularity_motion_manager_v1_launch(manager, app_id);
	SitDisplay *sit_display = sit_widget_get_display(window);
	wl_display_flush(sit_wayland_display_get_wl_display(
		SIT_WAYLAND_DISPLAY(sit_display)));
#else
	(void)window;
	(void)app_id;
#endif
}

gboolean
singularity_motion_hints_available(SitWidget *window)
{
#ifdef SIT_WINDOWING_WAYLAND
	struct zsingularity_motion_manager_v1 *manager;
	return resolve(window, &manager, NULL);
#else
	(void)window;
	return FALSE;
#endif
}
