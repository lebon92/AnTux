/*
 * DroidDesk: lets Chromium put its pages together on the GPU in GNOME.
 *
 * On Wayland, Chromium's GPU process makes its window pictures with GBM, and Mesa's GBM needs a Linux graphics device
 * (/dev/dri/renderD*). Android has none, so Chromium falls back to the CPU. The pictures themselves are ordinary dma-bufs,
 * and Android gives those to every app through /dev/dma_heap. This library offers the few GBM functions that Chromium
 * calls and takes the memory from there. /etc/chromium.d/droiddesk-gnome loads it, with --render-node-override=/dev/mali0.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <drm_fourcc.h>
#include <errno.h>
#include <fcntl.h>
#include <gbm.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <drm.h>

struct gbm_device { int fd, heap; };
struct gbm_bo {
    struct gbm_device *dev;
    int fd;
    uint32_t width, height, format, stride, offset;
    size_t size;
    void *map, *data;
    void (*destroy)(struct gbm_bo *, void *);
};

static uint32_t bytes(uint32_t format)
{
    switch (format) {
    case DRM_FORMAT_ARGB8888: case DRM_FORMAT_XRGB8888: case DRM_FORMAT_ABGR8888: case DRM_FORMAT_XBGR8888:
        return 4;
    default:
        return 0;
    }
}

/* Chromium asks the device it was told to use for its name, and ends without an answer */
static void answer(char *to, size_t *len, const char *text)
{
    if (to && *len) memcpy(to, text, *len < strlen(text) ? *len : strlen(text));
    *len = strlen(text);
}
int ioctl(int fd, unsigned long request, ...)
{
    static int (*next)(int, unsigned long, void *);
    va_list l;
    void *arg;

    va_start(l, request);
    arg = va_arg(l, void *);
    va_end(l);
    if (request == DRM_IOCTL_VERSION && arg) {
        struct drm_version *v = arg;
        size_t n[3] = {v->name_len, v->date_len, v->desc_len};
        v->version_major = 1; v->version_minor = v->version_patchlevel = 0;
        answer(v->name, &n[0], "droiddesk"); answer(v->date, &n[1], "0"); answer(v->desc, &n[2], "Android dma-buf heap");
        v->name_len = n[0]; v->date_len = n[1]; v->desc_len = n[2];
        return 0;
    }
    if (!next) next = (int (*)(int, unsigned long, void *))dlsym(RTLD_NEXT, "ioctl");
    return next(fd, request, arg);
}

/*
 * A fence of a picture that is already finished has no file: the Vulkan driver answers -1, as Vulkan allows, and EGL passes
 * that on. Chromium takes it for an error and ends its GPU process. It gets the fence of an unused buffer instead, which
 * is always finished.
 */
static int (*next_dup)(void *, void *);
static void *(*next_proc)(const char *);
static int finished(void)
{
    struct dma_heap_allocation_data a = {.len = 4096, .fd_flags = O_RDWR | O_CLOEXEC};
    struct dma_buf_export_sync_file e = {.flags = DMA_BUF_SYNC_RW, .fd = -1};
    int heap = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
    if (heap < 0) return -1;
    if (!ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &a)) {
        if (ioctl(a.fd, DMA_BUF_IOCTL_EXPORT_SYNC_FILE, &e)) e.fd = -1;
        close(a.fd);
    }
    close(heap);
    return e.fd;
}
static int dup_fence(void *display, void *sync)
{
    int fd = next_dup(display, sync);
    return fd >= 0 ? fd : finished();
}
static void *get_proc(const char *name)
{
    void *f = next_proc(name);
    if (f && !strcmp(name, "eglDupNativeFenceFDANDROID")) { next_dup = (int (*)(void *, void *))f; return (void *)dup_fence; }
    return f;
}
void *dlsym(void *lib, const char *name)
{
    static void *(*next)(void *, const char *);
    if (!next && !(next = (void *(*)(void *, const char *))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.34")))
        next = (void *(*)(void *, const char *))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.17");
    if (lib != RTLD_NEXT && lib != RTLD_DEFAULT && !strcmp(name, "eglGetProcAddress")) {
        Dl_info i;
        void *f = next(lib, name);
        if (f && dladdr(f, &i) && i.dli_fname && strstr(i.dli_fname, "libEGL.so.1")) { next_proc = (void *(*)(const char *))f; return (void *)get_proc; }
        return f;
    }
    return next(lib, name); /* must stay a tail call: for RTLD_NEXT, libc looks at who called */
}

struct gbm_device *gbm_create_device(int fd)
{
    /* memory without a CPU cache: only the GPU reads and writes these pictures */
    int heap = open("/dev/dma_heap/system-uncached", O_RDONLY | O_CLOEXEC);
    if (heap < 0) heap = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
    struct gbm_device *d = heap < 0 ? NULL : calloc(1, sizeof *d);
    if (d) { d->fd = fd; d->heap = heap; }
    return d;
}
void gbm_device_destroy(struct gbm_device *d) { if (d) { close(d->heap); free(d); } }
int gbm_device_get_fd(struct gbm_device *d) { return d->fd; }
const char *gbm_device_get_backend_name(struct gbm_device *d) { (void)d; return "droiddesk"; }
int gbm_device_is_format_supported(struct gbm_device *d, uint32_t format, uint32_t flags) { (void)d; (void)flags; return bytes(format) != 0; }
int gbm_device_get_format_modifier_plane_count(struct gbm_device *d, uint32_t format, uint64_t m) { (void)d; return m == DRM_FORMAT_MOD_LINEAR && bytes(format) ? 1 : -1; }

struct gbm_bo *gbm_bo_create(struct gbm_device *d, uint32_t w, uint32_t h, uint32_t format, uint32_t flags)
{
    (void)flags;
    uint32_t b = bytes(format), stride = (w * b + 255) & ~255u;
    struct dma_heap_allocation_data a = {.fd_flags = O_RDWR | O_CLOEXEC};
    if (!b || !w || !h || w > 16384 || h > 16384) { errno = EINVAL; return NULL; }
    a.len = ((size_t)stride * ((h + 15) & ~15u) + 4095) & ~(size_t)4095;
    if (ioctl(d->heap, DMA_HEAP_IOCTL_ALLOC, &a)) return NULL;
    struct gbm_bo *bo = calloc(1, sizeof *bo);
    if (!bo) { close(a.fd); return NULL; }
    *bo = (struct gbm_bo){.dev = d, .fd = a.fd, .width = w, .height = h, .format = format, .stride = stride, .size = a.len};
    return bo;
}
struct gbm_bo *gbm_bo_create_with_modifiers2(struct gbm_device *d, uint32_t w, uint32_t h, uint32_t format, const uint64_t *m, const unsigned n, uint32_t flags)
{
    for (unsigned i = 0; i < n; i++)
        if (m[i] == DRM_FORMAT_MOD_LINEAR || m[i] == DRM_FORMAT_MOD_INVALID) return gbm_bo_create(d, w, h, format, flags);
    errno = ENOTSUP;
    return NULL;
}
struct gbm_bo *gbm_bo_create_with_modifiers(struct gbm_device *d, uint32_t w, uint32_t h, uint32_t format, const uint64_t *m, const unsigned n)
{
    return gbm_bo_create_with_modifiers2(d, w, h, format, m, n, 0);
}
struct gbm_bo *gbm_bo_import(struct gbm_device *d, uint32_t type, void *data, uint32_t flags)
{
    struct gbm_import_fd_modifier_data *i = data;
    (void)flags;
    if (type != GBM_BO_IMPORT_FD_MODIFIER || i->num_fds != 1 || !bytes(i->format) || (i->modifier != DRM_FORMAT_MOD_LINEAR && i->modifier != DRM_FORMAT_MOD_INVALID)) {
        errno = ENOTSUP;
        return NULL;
    }
    struct gbm_bo *bo = calloc(1, sizeof *bo);
    int fd = fcntl(i->fds[0], F_DUPFD_CLOEXEC, 3);
    if (!bo || fd < 0) { free(bo); if (fd >= 0) close(fd); return NULL; }
    *bo = (struct gbm_bo){.dev = d, .fd = fd, .width = i->width, .height = i->height, .format = i->format, .stride = i->strides[0], .offset = i->offsets[0],
                          .size = (size_t)i->strides[0] * i->height + i->offsets[0]};
    return bo;
}
void gbm_bo_destroy(struct gbm_bo *bo)
{
    if (!bo) return;
    if (bo->destroy) bo->destroy(bo, bo->data);
    if (bo->map) munmap(bo->map, bo->size);
    close(bo->fd);
    free(bo);
}

struct gbm_device *gbm_bo_get_device(struct gbm_bo *bo) { return bo->dev; }
uint32_t gbm_bo_get_width(struct gbm_bo *bo) { return bo->width; }
uint32_t gbm_bo_get_height(struct gbm_bo *bo) { return bo->height; }
uint32_t gbm_bo_get_format(struct gbm_bo *bo) { return bo->format; }
uint32_t gbm_bo_get_bpp(struct gbm_bo *bo) { return bytes(bo->format) * 8; }
uint32_t gbm_bo_get_stride(struct gbm_bo *bo) { return bo->stride; }
uint32_t gbm_bo_get_stride_for_plane(struct gbm_bo *bo, int plane) { return plane ? 0 : bo->stride; }
uint32_t gbm_bo_get_offset(struct gbm_bo *bo, int plane) { return plane ? 0 : bo->offset; }
uint64_t gbm_bo_get_modifier(struct gbm_bo *bo) { (void)bo; return DRM_FORMAT_MOD_LINEAR; }
int gbm_bo_get_plane_count(struct gbm_bo *bo) { (void)bo; return 1; }
int gbm_bo_get_fd(struct gbm_bo *bo) { return fcntl(bo->fd, F_DUPFD_CLOEXEC, 3); }
int gbm_bo_get_fd_for_plane(struct gbm_bo *bo, int plane) { return plane ? -1 : gbm_bo_get_fd(bo); }
union gbm_bo_handle gbm_bo_get_handle(struct gbm_bo *bo) { return (union gbm_bo_handle){.u32 = bo->fd}; }
union gbm_bo_handle gbm_bo_get_handle_for_plane(struct gbm_bo *bo, int plane) { (void)plane; return gbm_bo_get_handle(bo); }
void gbm_bo_set_user_data(struct gbm_bo *bo, void *data, void (*destroy)(struct gbm_bo *, void *)) { bo->data = data; bo->destroy = destroy; }
void *gbm_bo_get_user_data(struct gbm_bo *bo) { return bo->data; }

static void sync_cpu(struct gbm_bo *bo, uint64_t flags)
{
    struct dma_buf_sync s = {.flags = flags | DMA_BUF_SYNC_RW};
    ioctl(bo->fd, DMA_BUF_IOCTL_SYNC, &s);
}
void *gbm_bo_map(struct gbm_bo *bo, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t flags, uint32_t *stride, void **data)
{
    (void)w; (void)h; (void)flags;
    if (!bo->map) {
        void *p = mmap(NULL, bo->size, PROT_READ | PROT_WRITE, MAP_SHARED, bo->fd, 0);
        if (p == MAP_FAILED) return NULL;
        bo->map = p;
    }
    sync_cpu(bo, DMA_BUF_SYNC_START);
    *stride = bo->stride; *data = bo;
    return (char *)bo->map + bo->offset + (size_t)y * bo->stride + (size_t)x * bytes(bo->format);
}
void gbm_bo_unmap(struct gbm_bo *bo, void *data) { (void)data; sync_cpu(bo, DMA_BUF_SYNC_END); }

/* Programs that Chromium starts, such as the one that opens a download, start once more without this library */
__attribute__((constructor)) static void start(int argc, char **argv, char **env)
{
    char exe[4096], *list = getenv("LD_PRELOAD"), *me = list ? strstr(list, "/usr/local/lib/droiddesk/gbmheap.so") : NULL;
    ssize_t n;

    (void)argc;
    if (!me || !strncmp(program_invocation_short_name, "chrom", 5)) return;
    if ((n = readlink("/proc/self/exe", exe, sizeof exe - 1)) <= 0) return;
    exe[n] = 0;
    if (me > list && (me[-1] == ':' || me[-1] == ' ')) me--;
    char *end = me + strcspn(me + 1, ": ") + 1;
    if (me == list && *end) end++;
    memmove(me, end, strlen(end) + 1);
    if (!*list) unsetenv("LD_PRELOAD");
    execve(exe, argv, env);
}
