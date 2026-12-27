#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

struct pdf_library {
    void *handle;
    char *(*filename_to_uri)(const char *, const char *, void **);
    void (*release)(void *);
    void (*object_unref)(void *);
    void *(*document_open)(const char *, const char *, void **);
    int (*document_pages)(void *);
    void *(*document_page)(void *, int);
    void (*page_size)(void *, double *, double *);
    void (*page_render)(void *, void *);
    void *(*surface_new)(unsigned char *, int, int, int, int);
    void (*surface_flush)(void *);
    void (*surface_destroy)(void *);
    void *(*context_new)(void *);
    void (*context_destroy)(void *);
    void (*context_color)(void *, double, double, double);
    void (*context_paint)(void *);
    void (*context_scale)(void *, double, double);
};

static struct pdf_library library;
static pthread_once_t loaded = PTHREAD_ONCE_INIT;
static pthread_mutex_t rendering = PTHREAD_MUTEX_INITIALIZER;

#define LOOKUP(field, name)                                   \
    do {                                                      \
        *(void **)&library.field = dlsym(library.handle, name); \
        if (library.field == NULL)                            \
            goto missing;                                     \
    } while (0)

static void load_library(void) {
    library.handle = dlopen("libpoppler-glib.so.8", RTLD_NOW | RTLD_LOCAL);
    if (library.handle == NULL)
        return;
    LOOKUP(filename_to_uri, "g_filename_to_uri");
    LOOKUP(release, "g_free");
    LOOKUP(object_unref, "g_object_unref");
    LOOKUP(document_open, "poppler_document_new_from_file");
    LOOKUP(document_pages, "poppler_document_get_n_pages");
    LOOKUP(document_page, "poppler_document_get_page");
    LOOKUP(page_size, "poppler_page_get_size");
    LOOKUP(page_render, "poppler_page_render");
    LOOKUP(surface_new, "cairo_image_surface_create_for_data");
    LOOKUP(surface_flush, "cairo_surface_flush");
    LOOKUP(surface_destroy, "cairo_surface_destroy");
    LOOKUP(context_new, "cairo_create");
    LOOKUP(context_destroy, "cairo_destroy");
    LOOKUP(context_color, "cairo_set_source_rgb");
    LOOKUP(context_paint, "cairo_paint");
    LOOKUP(context_scale, "cairo_scale");
    return;
missing:
    dlclose(library.handle);
    library.handle = NULL;
}

static void *open_document(const char *path) {
    pthread_once(&loaded, load_library);
    if (library.handle == NULL || path == NULL)
        return NULL;
    char *uri = library.filename_to_uri(path, NULL, NULL);
    if (uri == NULL)
        return NULL;
    void *document = library.document_open(uri, NULL, NULL);
    library.release(uri);
    return document;
}

int32_t shell_pdf_probe(const char *path, double *width, double *height) {
    pthread_mutex_lock(&rendering);
    int32_t pages = 0;
    void *document = open_document(path);
    if (document != NULL) {
        pages = library.document_pages(document);
        void *page = pages > 0 ? library.document_page(document, 0) : NULL;
        if (page != NULL) {
            library.page_size(page, width, height);
            library.object_unref(page);
        } else {
            pages = 0;
        }
        library.object_unref(document);
    }
    pthread_mutex_unlock(&rendering);
    return pages;
}

static uint8_t *render_page(void *page, double box_width, double box_height, int32_t *width, int32_t *height) {
    double page_width = 0;
    double page_height = 0;
    library.page_size(page, &page_width, &page_height);
    if (page_width <= 0 || page_height <= 0 || box_width <= 0 || box_height <= 0)
        return NULL;
    const double scale = fmin(box_width / page_width, box_height / page_height);
    const double across = fmin(fmax(1, round(page_width * scale)), 8192);
    const double down = fmin(fmax(1, round(page_height * scale)), 8192);
    *width = (int32_t)across;
    *height = (int32_t)down;
    const int stride = *width * 4;
    uint8_t *pixels = calloc((size_t)*height, (size_t)stride);
    if (pixels == NULL)
        return NULL;
    void *surface = library.surface_new(pixels, 0, *width, *height, stride);
    void *context = library.context_new(surface);
    library.context_color(context, 1, 1, 1);
    library.context_paint(context);
    library.context_scale(context, scale, scale);
    library.page_render(page, context);
    library.context_destroy(context);
    library.surface_flush(surface);
    library.surface_destroy(surface);
    return pixels;
}

uint8_t *shell_pdf_render(const char *path, int32_t index, double box_width, double box_height, int32_t *width, int32_t *height) {
    pthread_mutex_lock(&rendering);
    uint8_t *pixels = NULL;
    void *document = open_document(path);
    if (document != NULL) {
        void *page = library.document_page(document, index);
        if (page != NULL) {
            pixels = render_page(page, box_width, box_height, width, height);
            library.object_unref(page);
        }
        library.object_unref(document);
    }
    pthread_mutex_unlock(&rendering);
    return pixels;
}

void shell_pdf_free(uint8_t *pixels) {
    free(pixels);
}
