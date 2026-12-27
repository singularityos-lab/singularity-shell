#ifndef MOTION_HINTS_H
#define MOTION_HINTS_H

#include <sit/sit.h>

void singularity_motion_hints_set_icon_rect(SitWidget *window, const char *app_id,
	int x, int y, int width, int height);
void singularity_motion_hints_clear(SitWidget *window);
void singularity_motion_hints_launch(SitWidget *window, const char *app_id);
gboolean singularity_motion_hints_fade_windows(SitWidget *window, gboolean faded, guint duration_ms);
gboolean singularity_motion_hints_available(SitWidget *window);

#endif
