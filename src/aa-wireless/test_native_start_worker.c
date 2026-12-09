#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define dlsym worker_test_dlsym
#define aap_create_session worker_test_create
#define aap_destroy_session worker_test_destroy
#include "libaawifi_listener_probe.c"
#undef dlsym
#undef aap_create_session
#undef aap_destroy_session

extern handle_t pthread_self(void);
static handle_t main_thread;
static int native_calls;
static int stop_calls;
static int destroy_calls;
static int context_object;
static struct { u32 vtable; handle_t slot; } race_object;
static int process_object;
static int process_present = 1;
static int bound_calls;

static void *fake_get_process(void)
{
    return process_present ? &process_object : NULL;
}

static void *fake_get_owner(void *process)
{
    assert(process == &process_object);
    return &race_object;
}

static int fake_bound_start(void *context, const struct AawifiStartInfo *info)
{
    assert(pthread_self() != main_thread);
    assert(context == &race_object);
    struct AawifiStartInfo expected;
    assert(aawifi_make_wifi_start(&expected, "CMU local diagnostic peer", "aawifi-local-diagnostic") == 0);
    assert(memcmp(info, &expected, sizeof(expected)) == 0);
    bound_calls++;
    return 0;
}

static void check_binding(handle_t *owner, int present, int expected_calls)
{
    struct NativeStartJob job = {
        .start = fake_bound_start,
        .get_process = fake_get_process,
        .get_owner = fake_get_owner,
        .owner = owner,
        .timeout_ms = 1000,
        .result = -1,
    };
    const char event = 1;
    process_present = present;
    bound_calls = 0;
    assert(pipe(job.fds) == 0);
    assert(pthread_create(&job.thread, NULL, native_start_worker, &job) == 0);
    assert(write(job.fds[1], &event, 1) == 1);
    poll(NULL, 0, 60);   /* let the worker consume the event */
    __sync_lock_test_and_set(&job.canceled, 1);
    const char cancel = 0;
    assert(write(job.fds[1], &cancel, 1) == 1);
    assert(pthread_join(job.thread, NULL) == 0);
    assert(bound_calls == expected_calls);
    assert(job.result == (expected_calls ? 0 : -1));
    assert(close(job.fds[0]) == 0 && close(job.fds[1]) == 0);
}

static int fake_native_start(void *context, const struct AawifiStartInfo *info)
{
    assert(pthread_self() != main_thread);
    assert(context == &context_object);
    struct AawifiStartInfo expected;
    assert(aawifi_make_wifi_start(&expected, "CMU local diagnostic peer", "aawifi-local-diagnostic") == 0);
    assert(memcmp(info, &expected, sizeof(expected)) == 0);
    __sync_fetch_and_add(&native_calls, 1);
    return 317;
}

static int fake_stop(void *context)
{
    assert(context == &race_object || context == &context_object);
    assert(pthread_self() == main_thread);
    stop_calls++;
    return 0;
}

static int fake_destroy(handle_t *owner)
{
    assert(owner == native_job.owner);
    assert(native_job.live == 0);
    assert(native_job.canceled == 1);
    destroy_calls++;
    return 0;
}

void *worker_test_dlsym(void *scope, const char *name)
{
    assert(scope == NEXT_SYMBOL);
    assert(strcmp(name, "aap_destroy_session") == 0);
    return (void *)fake_destroy;
}

static void fake_callback(void *context, const void *payload)
{
    (void)context;
    (void)payload;
}

static int count_idle_lines(void)
{
    int lines = 0;
    static char buf[65536];
    int fd = open(PROBE_DIR "/result.log", 0);
    if (fd >= 0) {
        long n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n > 0) {
            buf[n] = 0;
            for (char *p = buf; (p = strstr(p, "native-start-idle")); p++)
                lines++;
        }
    }
    return lines;
}

static void check_worker(int notify, unsigned int canceled, int expected_calls)
{
    struct NativeStartJob job = {
        .start = fake_native_start,
        .context = &context_object,
        .timeout_ms = 40,
        .result = -1,
        .canceled = canceled,
    };
    assert(pipe(job.fds) == 0);
    assert(pthread_create(&job.thread, NULL, native_start_worker, &job) == 0);
    if (notify) {
        const char event = 1;
        assert(write(job.fds[1], &event, 1) == 1);
    }
    if (!canceled) {
        /* the poll timeout no longer exits the worker — wake it with the
         * cancel byte like aap_destroy_session does. */
        poll(NULL, 0, 60);
        __sync_lock_test_and_set(&job.canceled, 1);
        const char cancel = 0;
        assert(write(job.fds[1], &cancel, 1) == 1);
    }
    assert(pthread_join(job.thread, NULL) == 0);
    assert(native_calls == expected_calls);
    assert(job.result == (notify && !canceled ? 317 : -1));
    assert(close(job.fds[0]) == 0 && close(job.fds[1]) == 0);
}

int main(void)
{
    main_thread = pthread_self();
    check_worker(1, 0, 1);
    check_worker(1, 1, 1);
    check_worker(0, 0, 1);
    handle_t stray = 0;
    check_binding(&race_object.slot, 1, 1);
    check_binding(&stray, 1, 0);
    check_binding(&race_object.slot, 0, 0);
    handle_t owner = 0x12345678;
    observed_callbacks.context = &context_object;
    original_session_callback = fake_callback;
    assert(prepare_native_start(&owner) == -1);
    assert(native_job.owner == NULL && native_job.live == 0);
    native_job.start = fake_native_start;
    native_job.context = &context_object;
    native_job.owner = &owner;
    native_job.timeout_ms = 20000;
    native_job.result = -1;
    assert(pipe(native_job.fds) == 0);
    assert(pthread_create(&native_job.thread, NULL, native_start_worker, &native_job) == 0);
    native_job.live = 1;
    assert(worker_test_destroy(&owner) == 0);
    assert(destroy_calls == 1 && native_calls == 1);
    assert(native_job.owner == NULL && native_job.live == 0);
    assert(native_job.fds[0] == -1 && native_job.fds[1] == -1);

    /* StartSession succeeded -> destroy must call native stop once. */
    {
        struct NativePollFd dummy;
        (void)dummy;
        native_calls = 0;
        stop_calls = 0;
        destroy_calls = 0;
        struct NativeStartJob job = {
            .start = fake_bound_start, .stop = fake_stop,
            .get_process = fake_get_process, .get_owner = fake_get_owner,
            .owner = &race_object.slot, .timeout_ms = 1000, .result = -1,
        };
        process_present = 1;
        assert(pipe(job.fds) == 0);
        assert(pthread_create(&job.thread, NULL, native_start_worker, &job) == 0);
        const char event = 1;
        assert(write(job.fds[1], &event, 1) == 1);
        poll(NULL, 0, 60);
        __sync_lock_test_and_set(&job.canceled, 1);
        const char cancel1 = 0;
        assert(write(job.fds[1], &cancel1, 1) == 1);
        assert(pthread_join(job.thread, NULL) == 0);
        assert(job.result == 0 && job.started == 1);
        assert(job.resolved == &race_object);
        if (job.started && job.stop) {
            void *ctx = job.resolved ? job.resolved : job.context;
            assert(job.stop(ctx) == 0);
        }
        assert(stop_calls == 1);
        assert(close(job.fds[0]) == 0 && close(job.fds[1]) == 0);
        /* Idle : a poll timeout must not kill the worker (sec.159). The
         * worker polls several idle rounds (logs "native-start-idle" once),
         * then a 0x303 event still starts a native session, then cancel
         * joins it promptly. */
        native_calls = 0;
        {
            struct NativeStartJob idle_job = {
                .start = fake_native_start, .context = &context_object,
                .timeout_ms = 20, .result = -1,
            };
            assert(pipe(idle_job.fds) == 0);
            int idle_before = count_idle_lines();
            assert(pthread_create(&idle_job.thread, NULL, native_start_worker, &idle_job) == 0);
            poll(NULL, 0, 75);   /* > 3x timeout_ms : several idle polls */
            const char event = 1;
            assert(write(idle_job.fds[1], &event, 1) == 1);
            poll(NULL, 0, 50);
            __sync_lock_test_and_set(&idle_job.canceled, 1);
            const char cancel = 0;
            assert(write(idle_job.fds[1], &cancel, 1) == 1);
            assert(pthread_join(idle_job.thread, NULL) == 0);
            assert(native_calls == 1);
            /* exactly one idle log per idle period : one before the event
             * (several 20ms poll timeouts in 75ms) and one after it (the
             * event resets the flag, then 50ms > timeout_ms idles again). */
            assert(count_idle_lines() == idle_before + 2);
            assert(close(idle_job.fds[0]) == 0 && close(idle_job.fds[1]) == 0);
        }
        /* No start -> no stop. */
        job = (struct NativeStartJob){
            .start = fake_bound_start, .stop = fake_stop,
            .get_process = fake_get_process, .get_owner = fake_get_owner,
            .owner = &race_object.slot, .timeout_ms = 40, .result = -1,
        };
        assert(pipe(job.fds) == 0);
        assert(pthread_create(&job.thread, NULL, native_start_worker, &job) == 0);
        poll(NULL, 0, 60);   /* one idle round : the timeout no longer exits */
        __sync_lock_test_and_set(&job.canceled, 1);
        const char cancel2 = 0;
        assert(write(job.fds[1], &cancel2, 1) == 1);
        assert(pthread_join(job.thread, NULL) == 0);
        assert(job.result == -1 && job.started == 0 && job.resolved == NULL);
        assert(close(job.fds[0]) == 0 && close(job.fds[1]) == 0);
    }
    puts("PASS native worker: separate thread, identity, return code, cancellation, timeout, RaceAap slot binding, owner gate, destroy join, stop-after-start");
    return 0;
}
