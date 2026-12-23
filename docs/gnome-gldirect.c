/*
 * DroidDesk: lets OpenGL apps in GNOME show their pictures.
 *
 * Android has no Linux graphics device (/dev/dri/renderD*). Mesa's EGL then copies each picture through shared memory,
 * and with Zink on mali-panvk those pictures stay empty. EGL also has a direct way, where Zink hands them to the Vulkan
 * driver. EGL uses it with LIBGL_ALWAYS_SOFTWARE, but Zink would then look for a CPU driver. So only EGL gets to see it.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <elf.h>
#include <errno.h>
#include <link.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

extern char **environ;

static const char *plain(const char *name)
{
    size_t n = strlen(name);
    for (char **e = environ; e && *e; e++)
        if (!strncmp(*e, name, n) && (*e)[n] == '=')
            return *e + n + 1;
    return NULL;
}

static int wanted(const char *name)
{
    const char *driver;
    /* GNOME's window manager draws for the Anland app, not into a window */
    return name && strcmp(program_invocation_short_name, "gnome-shell") && strcmp(program_invocation_short_name, "Xwayland") && !strcmp(name, "LIBGL_ALWAYS_SOFTWARE") && !plain(name) &&
           (driver = plain("MESA_LOADER_DRIVER_OVERRIDE")) && !strcmp(driver, "zink");
}

char *getenv(const char *name)
{
    static char *(*next)(const char *);
    Dl_info caller;

    if (!next)
        next = (char *(*)(const char *))dlsym(RTLD_NEXT, "getenv");
    if (wanted(name) && dladdr(__builtin_return_address(0), &caller) && caller.dli_fname &&
        strstr(caller.dli_fname, "libEGL_mesa"))
        return "true";
    return next(name);
}

/* Firefox has a getenv of its own, which comes before the one above. There, EGL's own link to it is changed instead. */
static char *(*others)(const char *);
static char *egl_getenv(const char *name) { return wanted(name) ? "true" : others(name); }

static int relink(struct dl_phdr_info *i, size_t size, void *data)
{
    (void)size;
    (void)data;
    const ElfW(Dyn) *d = NULL;
    const ElfW(Sym) *sym = NULL;
    const char *str = NULL;
    const ElfW(Rela) *rel[2] = {NULL, NULL};
    size_t len[2] = {0, 0};

    if (!i->dlpi_name || !strstr(i->dlpi_name, "libEGL_mesa"))
        return 0;
    for (int n = 0; n < i->dlpi_phnum; n++)
        if (i->dlpi_phdr[n].p_type == PT_DYNAMIC)
            d = (const ElfW(Dyn) *)(i->dlpi_addr + i->dlpi_phdr[n].p_vaddr);
    for (; d && d->d_tag != DT_NULL; d++) {
        if (d->d_tag == DT_SYMTAB) sym = (const void *)d->d_un.d_ptr;
        else if (d->d_tag == DT_STRTAB) str = (const void *)d->d_un.d_ptr;
        else if (d->d_tag == DT_RELA) rel[0] = (const void *)d->d_un.d_ptr;
        else if (d->d_tag == DT_RELASZ) len[0] = d->d_un.d_val;
        else if (d->d_tag == DT_JMPREL) rel[1] = (const void *)d->d_un.d_ptr;
        else if (d->d_tag == DT_PLTRELSZ) len[1] = d->d_un.d_val;
    }
    for (int t = 0; sym && str && t < 2; t++)
        for (size_t n = 0; rel[t] && n < len[t] / sizeof(ElfW(Rela)); n++) {
            const ElfW(Rela) *r = &rel[t][n];
            long page = sysconf(_SC_PAGESIZE);
            void **slot = (void **)(i->dlpi_addr + r->r_offset), *start = (void *)((uintptr_t)slot & ~(uintptr_t)(page - 1));
            if (strcmp(str + sym[ELF64_R_SYM(r->r_info)].st_name, "getenv"))
                continue;
            if (mprotect(start, page, PROT_READ | PROT_WRITE)) /* stays writable: other data can share the page */
                continue;
            *slot = (void *)egl_getenv;
        }
    return 1;
}

__attribute__((constructor)) static void start(int argc, char **argv)
{
    void *egl;

    if (strncmp(program_invocation_short_name, "firefox", 7) || (argc > 1 && !strcmp(argv[1], "-contentproc")))
        return;
    others = (char *(*)(const char *))dlsym(RTLD_DEFAULT, "getenv");
    if (others && (egl = dlopen("libEGL_mesa.so.0", RTLD_NOW | RTLD_LOCAL)))
        dl_iterate_phdr(relink, NULL);
}
