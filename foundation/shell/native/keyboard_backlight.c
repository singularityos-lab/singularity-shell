#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <glib-unix.h>
#include <unistd.h>

struct keyboard_backlight_watch {
    int fd;
    GSourceFunc changed;
    gpointer data;
    GDestroyNotify destroy;
};

static gboolean clear_hardware_event(int fd)
{
    char buffer[16];

    return lseek(fd, 0, SEEK_SET) >= 0 &&
           read(fd, buffer, sizeof(buffer)) > 0;
}

static gboolean keyboard_backlight_ready(
    gint fd, GIOCondition condition, gpointer data)
{
    struct keyboard_backlight_watch *watch = data;

    if ((condition & (G_IO_HUP | G_IO_NVAL)) != 0 ||
        !clear_hardware_event(fd))
        return G_SOURCE_REMOVE;
    return watch->changed(watch->data);
}

static void keyboard_backlight_watch_free(gpointer data)
{
    struct keyboard_backlight_watch *watch = data;

    close(watch->fd);
    watch->destroy(watch->data);
    g_free(watch);
}

guint shell_watch_keyboard_backlight(
    const char *path, GSourceFunc changed, gpointer data, GDestroyNotify destroy)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        destroy(data);
        return 0;
    }
    clear_hardware_event(fd);
    struct keyboard_backlight_watch *watch =
        g_new(struct keyboard_backlight_watch, 1);
    *watch = (struct keyboard_backlight_watch){fd, changed, data, destroy};
    return g_unix_fd_add_full(
        G_PRIORITY_DEFAULT, fd, G_IO_PRI | G_IO_ERR | G_IO_HUP | G_IO_NVAL,
        keyboard_backlight_ready, watch, keyboard_backlight_watch_free);
}

void shell_unwatch_keyboard_backlight(guint source_id)
{
    GSource *source = g_main_context_find_source_by_id(NULL, source_id);
    if (source != NULL)
        g_source_destroy(source);
}
