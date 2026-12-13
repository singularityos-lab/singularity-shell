#ifndef LOCK_SURFACE_H
#define LOCK_SURFACE_H

#include <sit/sit.h>

typedef void (*LockLockedCallback)(void *user_data);
typedef void (*LockFinishedCallback)(void *user_data);

int  singularity_lock_screen(SitWidget *widget, LockLockedCallback on_locked,
                             LockFinishedCallback on_finished, void *user_data);
void *singularity_lock_get_lock_surface(SitWidget *widget);
void  singularity_unlock_and_destroy(void);

#endif