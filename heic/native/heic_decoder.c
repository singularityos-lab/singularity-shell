#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int code;
    int subcode;
    const char *message;
} HeifError;

typedef void *(*ContextAlloc)(void);
typedef void (*ContextFree)(void *);
typedef HeifError (*ReadFromFile)(void *, const char *, const void *);
typedef int (*ImageCount)(void *);
typedef int (*ImageIds)(void *, uint32_t *, int);
typedef HeifError (*ImageHandle)(void *, uint32_t, void **);
typedef void (*HandleRelease)(void *);
typedef HeifError (*Decode)(void *, void **, int, int, const void *);
typedef const uint8_t *(*Plane)(const void *, int, int *);
typedef int (*Dimension)(const void *, int);
typedef void (*ImageRelease)(void *);

enum { COLORSPACE_RGB = 1, CHROMA_RGBA = 11, CHANNEL_INTERLEAVED = 10 };

typedef struct {
    ContextAlloc ctx_alloc;
    ContextFree ctx_free;
    ReadFromFile read_file;
    ImageCount image_count;
    ImageIds image_ids;
    ImageHandle image_handle;
    HandleRelease handle_release;
    Decode decode;
    Plane plane;
    Dimension get_width;
    Dimension get_height;
    ImageRelease image_release;
} HeifApi;

typedef struct {
    void *ctx;
    uint32_t *ids;
    int total;
} HeicFile;

static void *heif_lib = NULL;
static pthread_once_t heif_once = PTHREAD_ONCE_INIT;

static void heif_load(void) {
    heif_lib = dlopen("libheif.so.1", RTLD_NOW | RTLD_LOCAL);
}

static void *heif_library(void) {
    pthread_once(&heif_once, heif_load);
    return heif_lib;
}

static void put_message(char **message, const char *text) {
    if (message != NULL && *message == NULL) {
        size_t length = strlen(text) + 1;
        char *copy = malloc(length);
        if (copy != NULL) {
            memcpy(copy, text, length);
            *message = copy;
        }
    }
}

static void put_frame_message(char **message, int index, const char *text) {
    char buffer[512];
    snprintf(buffer, sizeof buffer, "frame %d: %s", index, text);
    put_message(message, buffer);
}

static int heif_api(HeifApi *api, char **message) {
    void *lib = heif_library();
    if (lib == NULL) {
        put_message(message, "libheif is not installed");
        return 0;
    }
    api->ctx_alloc = (ContextAlloc) (uintptr_t) dlsym(lib, "heif_context_alloc");
    api->ctx_free = (ContextFree) (uintptr_t) dlsym(lib, "heif_context_free");
    api->read_file = (ReadFromFile) (uintptr_t) dlsym(lib, "heif_context_read_from_file");
    api->image_count = (ImageCount) (uintptr_t) dlsym(lib, "heif_context_get_number_of_top_level_images");
    api->image_ids = (ImageIds) (uintptr_t) dlsym(lib, "heif_context_get_list_of_top_level_image_IDs");
    api->image_handle = (ImageHandle) (uintptr_t) dlsym(lib, "heif_context_get_image_handle");
    api->handle_release = (HandleRelease) (uintptr_t) dlsym(lib, "heif_image_handle_release");
    api->decode = (Decode) (uintptr_t) dlsym(lib, "heif_decode_image");
    api->plane = (Plane) (uintptr_t) dlsym(lib, "heif_image_get_plane_readonly");
    api->get_width = (Dimension) (uintptr_t) dlsym(lib, "heif_image_get_width");
    api->get_height = (Dimension) (uintptr_t) dlsym(lib, "heif_image_get_height");
    api->image_release = (ImageRelease) (uintptr_t) dlsym(lib, "heif_image_release");
    if (!api->ctx_alloc || !api->ctx_free || !api->read_file || !api->image_count || !api->image_ids
        || !api->image_handle || !api->handle_release || !api->decode || !api->plane || !api->get_width
        || !api->get_height || !api->image_release) {
        put_message(message, "libheif is missing required functions");
        return 0;
    }
    return 1;
}

int singularity_heic_available(void) {
    return heif_library() != NULL;
}

void *singularity_heic_open(const char *source, int *total, char **message) {
    HeifApi api;
    if (!heif_api(&api, message)) return NULL;
    void *ctx = api.ctx_alloc();
    if (ctx == NULL) {
        put_message(message, "unreadable HEIC file");
        return NULL;
    }
    HeifError err = api.read_file(ctx, source, NULL);
    if (err.code != 0) {
        put_message(message, err.message ? err.message : "unreadable HEIC file");
        api.ctx_free(ctx);
        return NULL;
    }
    int count = api.image_count(ctx);
    HeicFile *file = calloc(1, sizeof(HeicFile));
    uint32_t *ids = count > 0 ? calloc((size_t) count, sizeof(uint32_t)) : NULL;
    if (file == NULL || (count > 0 && ids == NULL)) {
        free(file);
        free(ids);
        api.ctx_free(ctx);
        put_message(message, "out of memory");
        return NULL;
    }
    if (count > 0) api.image_ids(ctx, ids, count);
    file->ctx = ctx;
    file->ids = ids;
    file->total = count;
    *total = count;
    return file;
}

int singularity_heic_decode_frame(void *handle_file, int index, uint8_t **pixels, int *width, int *height,
                                  char **message) {
    HeicFile *file = handle_file;
    HeifApi api;
    *pixels = NULL;
    if (!heif_api(&api, message)) return 0;
    if (file == NULL || index < 0 || index >= file->total) {
        put_frame_message(message, index, "decode failed");
        return 0;
    }
    void *handle = NULL;
    void *img = NULL;
    int ok = 0;
    HeifError err = api.image_handle(file->ctx, file->ids[index], &handle);
    if (err.code == 0) err = api.decode(handle, &img, COLORSPACE_RGB, CHROMA_RGBA, NULL);
    if (err.code != 0) {
        put_frame_message(message, index, err.message ? err.message : "decode failed");
    } else {
        int stride = 0;
        const uint8_t *data = api.plane(img, CHANNEL_INTERLEAVED, &stride);
        int w = api.get_width(img, CHANNEL_INTERLEAVED);
        int h = api.get_height(img, CHANNEL_INTERLEAVED);
        if (data == NULL || w <= 0 || h <= 0 || stride <= 0 || w > stride / 4) {
            {
                char buffer[64];
                snprintf(buffer, sizeof buffer, "frame %d has no pixels", index);
                put_message(message, buffer);
            }
        } else {
            size_t row = (size_t) w * 4;
            uint8_t *copy = malloc(row * (size_t) h);
            if (copy == NULL) {
                {
                char buffer[64];
                snprintf(buffer, sizeof buffer, "frame %d has no pixels", index);
                put_message(message, buffer);
            }
            } else {
                for (int y = 0; y < h; y++) memcpy(copy + (size_t) y * row, data + (size_t) y * (size_t) stride, row);
                *pixels = copy;
                *width = w;
                *height = h;
                ok = 1;
            }
        }
    }
    if (img) api.image_release(img);
    if (handle) api.handle_release(handle);
    return ok;
}

void singularity_heic_free(void *memory) {
    free(memory);
}

void singularity_heic_close(void *handle_file) {
    HeicFile *file = handle_file;
    if (file == NULL) return;
    HeifApi api;
    char *ignored = NULL;
    if (heif_api(&api, &ignored)) api.ctx_free(file->ctx);
    free(ignored);
    free(file->ids);
    free(file);
}
