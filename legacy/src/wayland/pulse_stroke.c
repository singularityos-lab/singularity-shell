#define _POSIX_C_SOURCE 200809L

#include <string.h>
#include <sit/sit.h>
#include <wayland-client.h>

#ifdef SIT_WINDOWING_WAYLAND
#include <sit/display/wayland/sitwayland.h>
#endif

#include "singularity-pulse-unstable-v1-client-protocol.h"
#include "pulse_stroke.h"

static struct {
	struct wl_display *display;
	struct wl_registry *registry;
	struct zsingularity_pulse_manager_v1 *manager;
	SingularityPulseBeginCallback begin;
	SingularityPulseMotionCallback motion;
	SingularityPulseEndCallback end;
	void *data;
	int enabled;
	uint32_t trigger;
	uint32_t sources;
} pulse;

static void
handle_begin(void *data, struct zsingularity_pulse_manager_v1 *manager,
		uint32_t source, uint32_t lift_reported)
{
	(void)data;
	(void)manager;
	(void)lift_reported;
	if (pulse.begin) {
		pulse.begin(source, pulse.data);
	}
}

static void
handle_motion(void *data, struct zsingularity_pulse_manager_v1 *manager,
		wl_fixed_t dx, wl_fixed_t dy)
{
	(void)data;
	(void)manager;
	if (pulse.motion) {
		pulse.motion(wl_fixed_to_double(dx), wl_fixed_to_double(dy),
			pulse.data);
	}
}

static void
handle_end(void *data, struct zsingularity_pulse_manager_v1 *manager,
		uint32_t reason)
{
	(void)data;
	(void)manager;
	if (pulse.end) {
		pulse.end(reason, pulse.data);
	}
}

static const struct zsingularity_pulse_manager_v1_listener manager_listener = {
	.begin = handle_begin,
	.motion = handle_motion,
	.end = handle_end,
};

static void
push_config(void)
{
	if (!pulse.manager) {
		return;
	}
	zsingularity_pulse_manager_v1_set_trigger(pulse.manager, pulse.trigger);
	zsingularity_pulse_manager_v1_set_sources(pulse.manager, pulse.sources);
	zsingularity_pulse_manager_v1_set_enabled(pulse.manager,
		pulse.enabled ? 1 : 0);
	wl_display_flush(pulse.display);
}

static void
registry_global(void *data, struct wl_registry *registry, uint32_t name,
		const char *interface, uint32_t version)
{
	(void)data;
	(void)version;
	if (strcmp(interface, zsingularity_pulse_manager_v1_interface.name) == 0
			&& !pulse.manager) {
		pulse.manager = wl_registry_bind(registry, name,
			&zsingularity_pulse_manager_v1_interface, 1);
		zsingularity_pulse_manager_v1_add_listener(pulse.manager,
			&manager_listener, NULL);
		push_config();
	}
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

int
singularity_pulse_stroke_init(SingularityPulseBeginCallback begin,
		SingularityPulseMotionCallback motion,
		SingularityPulseEndCallback end, void *data)
{
	pulse.begin = begin;
	pulse.motion = motion;
	pulse.end = end;
	pulse.data = data;
	if (pulse.registry) {
		return pulse.manager != NULL;
	}
#ifdef SIT_WINDOWING_WAYLAND
	SitDisplay *sit_display = sit_display_get_default();
	if (!sit_display || !SIT_IS_WAYLAND_DISPLAY(sit_display)) {
		return 0;
	}
	pulse.display = sit_wayland_display_get_wl_display(
		SIT_WAYLAND_DISPLAY(sit_display));
	pulse.registry = wl_display_get_registry(pulse.display);
	wl_registry_add_listener(pulse.registry, &registry_listener, NULL);
	wl_display_roundtrip(pulse.display);
	return pulse.manager != NULL;
#else
	return 0;
#endif
}

int
singularity_pulse_stroke_supported(void)
{
	return pulse.manager != NULL;
}

void
singularity_pulse_stroke_configure(int enabled, uint32_t trigger,
		uint32_t sources)
{
	pulse.enabled = enabled;
	pulse.trigger = trigger;
	pulse.sources = sources;
	push_config();
}
