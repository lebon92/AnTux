/*
 * DroidDesk: keeps Termux's sound server from freezing.
 *
 * When nothing plays, PulseAudio's module-aaudio-sink closes the Android output from its own thread. Android's close waits
 * until the output's callback has returned, and the callback waits for an answer from that same thread. If one is running at
 * that moment, both wait forever, and so does every program that wants to play something. Here another thread closes the
 * output, so the first one can still answer. GNOME's start loads this into the sound server only (LD_PRELOAD).
 */
#include <aaudio/AAudio.h>
#include <dlfcn.h>
#include <pthread.h>

static aaudio_result_t (*next)(AAudioStream *);

static void *close_stream(void *stream)
{
    next(stream);
    return NULL;
}

aaudio_result_t AAudioStream_close(AAudioStream *stream)
{
    pthread_attr_t a;
    pthread_t t;
    int failed;

    if (!next)
        next = (aaudio_result_t (*)(AAudioStream *))dlsym(dlopen("libaaudio.so", RTLD_NOW), "AAudioStream_close");
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    failed = pthread_create(&t, &a, close_stream, stream);
    pthread_attr_destroy(&a);
    return failed ? next(stream) : AAUDIO_OK;
}
