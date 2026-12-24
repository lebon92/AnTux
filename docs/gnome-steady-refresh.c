/*
 * DroidDesk, GNOME on Qualcomm Adreno only: keeps GNOME still when the phone's screen changes its refresh rate.
 *
 * Such a screen drops from 120 to 60 or 24 Hz when nothing moves, and Anland's app reports each change. Anland's window
 * manager then makes a new monitor, and GNOME lays out its whole interface again. That is movement, so Android goes back to
 * 120 Hz, a few seconds later it drops again, and GNOME never rests: about 25% of a CPU core instead of 3%.
 * GNOME draws when Anland asks for a picture, so it doesn't need to know. A new screen size doesn't come this way.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

/* struct InputEvent of Anland's transport: the type, then up to 16 bytes */
#define EVENT_SIZE 20
#define DISPLAY_REFRESH 7
#define TOP_RATE 120000 /* thousandths of a Hz */

static int shell;

__attribute__((constructor)) static void start(void)
{
    char *all, *me, *end;

    if (!(shell = !strcmp(program_invocation_short_name, "gnome-shell")))
        return;
    /* the programs that GNOME Shell starts don't need this library */
    if (!(all = getenv("LD_PRELOAD")) || !(all = strdup(all)) || !(me = strstr(all, "steady-refresh.so")))
        return;
    end = me + strlen("steady-refresh.so");
    while (me > all && me[-1] != ':')
        me--;
    if (*end == ':')
        end++;
    else if (me > all)
        me--;
    memmove(me, end, strlen(end) + 1);
    if (*all)
        setenv("LD_PRELOAD", all, 1);
    else
        unsetenv("LD_PRELOAD");
}

ssize_t recv(int fd, void *data, size_t size, int flags)
{
    static ssize_t (*next)(int, void *, size_t, int);
    uint32_t event[2], none = 0; /* the window manager ignores a rate of 0 */
    ssize_t n;

    if (!next)
        next = (ssize_t (*)(int, void *, size_t, int))dlsym(RTLD_NEXT, "recv");
    n = next(fd, data, size, flags);
    if (shell && n == EVENT_SIZE && size == EVENT_SIZE) {
        memcpy(event, data, sizeof(event));
        if (event[0] == DISPLAY_REFRESH && event[1] < TOP_RATE)
            memcpy((char *)data + sizeof(event[0]), &none, sizeof(none));
    }
    return n;
}
