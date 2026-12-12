#include <glib.h>

static GMutex thumbnail_lock;
static GCond thumbnail_ready;
static unsigned active_thumbnails;

void shell_wallpaper_thumbnail_acquire(void)
{
    g_mutex_lock(&thumbnail_lock);
    while (active_thumbnails >= 3)
        g_cond_wait(&thumbnail_ready, &thumbnail_lock);
    active_thumbnails++;
    g_mutex_unlock(&thumbnail_lock);
}

void shell_wallpaper_thumbnail_release(void)
{
    g_mutex_lock(&thumbnail_lock);
    active_thumbnails--;
    g_cond_signal(&thumbnail_ready);
    g_mutex_unlock(&thumbnail_lock);
}
