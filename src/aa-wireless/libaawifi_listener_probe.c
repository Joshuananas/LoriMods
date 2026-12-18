#define _GNU_SOURCE
#include <stddef.h>
#include "native_start_info.h"

typedef unsigned int u32;
typedef unsigned char u8;
typedef unsigned long handle_t;
extern void *memcpy(void *, const void *, size_t);
extern void *memset(void *, int, size_t);
extern void *dlsym(void *, const char *);
extern void *dlopen(const char *, int);
extern int dlclose(void *);
extern int open(const char *, int, ...);
extern __PTRDIFF_TYPE__ read(int, void *, size_t);
extern __PTRDIFF_TYPE__ write(int, const void *, size_t);
extern int close(int);
extern int ioctl(int, unsigned long, void *);
extern long time(void *);
extern int snprintf(char *, size_t, const char *, ...);
extern char *getenv(const char *);
extern void *opendir(const char *);
extern void *readdir(void *);
extern int closedir(void *);

#ifndef PROBE_DIR
#define PROBE_DIR "/tmp/aawifi-native-probe"
#endif
#ifndef AA_SSID
#define AA_SSID "Mazda Connect"
#endif
#ifndef AA_CHANNEL
#define AA_CHANNEL 11
#endif
#ifndef AA_CONF
#define AA_CONF "/data_persist/aawifi/ap.conf"
#endif
#ifndef AA_WLAN_ADDR
#define AA_WLAN_ADDR "/sys/class/net/wlan0/address"
#endif
#define NEXT_SYMBOL ((void *)-1L)

#ifndef AAWIFI_RTC_DEV
#define AAWIFI_RTC_DEV "/dev/rtc0"
#endif
#ifndef AAWIFI_CERT_TIME_FLOOR
#define AAWIFI_CERT_TIME_FLOOR 1797206400
#endif
#define RTC_RD_TIME_REQ 0x80247009UL


typedef int (*cert_time_fn)(void *, int);

struct rtc_time_tm {
    int tm_sec, tm_min, tm_hour, tm_mday, tm_mon, tm_year,
        tm_wday, tm_yday, tm_isdst;
};

/* Days since 1970-01-01 for a civil (UTC) date, Howard Hinnant's algorithm;
   no timegm/TZ dependency. */
static long days_from_civil(int y, int m, int d)
{
    int era;
    unsigned int yoe, doy, doe;
    y -= m <= 2;
    era = (y >= 0 ? y : y - 399) / 400;
    yoe = (unsigned int)(y - era * 400);
    doy = (153u * (unsigned int)(m + (m > 2 ? -3 : 9)) + 2u) / 5u + (unsigned int)d - 1u;
    doe = yoe * 365u + yoe / 4u - yoe / 100u + doy;
    return (long)era * 146097L + (long)doe - 719468L;
}

static int rtc_epoch(void)
{
    struct rtc_time_tm tm;
    long e;
    int fd = open(AAWIFI_RTC_DEV, 0);
    if (fd < 0)
        return 0;
    if (ioctl(fd, RTC_RD_TIME_REQ, &tm) < 0) {
        close(fd);
        return 0;
    }
    close(fd);
    e = days_from_civil(tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday) * 86400L
        + (long)tm.tm_hour * 3600L + (long)tm.tm_min * 60L + (long)tm.tm_sec;
    if (e < 0 || e > 0x7fffffffL)
        return 0;
    return (int)e;
}

/* Certification time offered to aap_service without touching the Linux
   clock (198): t = max(RTC, system time, build floor). src 0=rtc 1=sys 2=floor */
static int cert_time_now(int *src)
{
    int t = rtc_epoch();
    int n;
    *src = 0;
    n = (int)time(0);
    if (n > t) { t = n; *src = 1; }
    if (t < AAWIFI_CERT_TIME_FLOOR) { t = AAWIFI_CERT_TIME_FLOOR; *src = 2; }
    return t;
}

struct WifiPayload {
    char ip[128];
    u32 port;
    char bssid[128];
    char ssid[128];
    char passphrase[256];
    u32 security;
    u32 channel_count;
    u32 channels[10];
    u32 receive_window;
};

struct UpdateInfo {
    u32 type;
    struct WifiPayload wifi;
};

typedef int (*create_fn)(const char *, const void *, const void *, handle_t *);
typedef int (*update_fn)(handle_t *, const struct UpdateInfo *);
typedef int (*conn_status_fn)(handle_t *, const void *);
typedef void (*session_callback_fn)(void *, const void *);

struct CallbackTable {
    u32 options;
    session_callback_fn session;
    u32 other_callbacks[16];
    void *context;
};

static struct CallbackTable observed_callbacks;
static session_callback_fn original_session_callback;
static unsigned int observer_claimed;
static unsigned int tcp_event_logged;
static unsigned int create_attempted;

_Static_assert(sizeof(struct CallbackTable) == 0x4c, "Wrong callback table size");
_Static_assert(offsetof(struct CallbackTable, session) == 4, "Wrong session callback offset");
_Static_assert(offsetof(struct CallbackTable, context) == 0x48, "Wrong callback context offset");

_Static_assert(sizeof(void *) == 4, "Requires a 32-bit process");
_Static_assert(sizeof(handle_t) == 4, "Requires a 32-bit handle");
_Static_assert(sizeof(struct WifiPayload) == 0x2b8, "Wrong WifiPayload size");
_Static_assert(sizeof(struct UpdateInfo) == 0x2bc, "Wrong UpdateInfo size");
_Static_assert(offsetof(struct WifiPayload, port) == 0x80, "Wrong port offset");
_Static_assert(offsetof(struct WifiPayload, receive_window) == 0x2b4, "Wrong window offset");

static int same_text(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return *a == *b;
}

static int is_owner(void)
{
    char args[1024];
    int fd = open("/proc/self/cmdline", 0);
    if (fd < 0)
        return 0;
    long count = read(fd, args, sizeof(args) - 1);
    close(fd);
    if (count <= 0 || count >= (long)sizeof(args) - 1)
        return 0;
    args[count] = 0;
    for (long i = 0; i < count;) {
        if (same_text(args + i, "/jci/aapa/blmjciaapa.so"))
            return 1;
        while (i < count && args[i])
            i++;
        i++;
    }
    return 0;
}

static int enabled(void)
{
    char text[64];
#ifdef AA_ENABLE_FILE
    int fd = open(AA_ENABLE_FILE, 0);
#else
    int fd = open(PROBE_DIR "/enable", 0);
#endif
    if (fd < 0)
        return 0;
    long count = read(fd, text, sizeof(text) - 1);
    close(fd);
    static const char *const tokens[] = {"listener-only-v1\n", "listener-observer-v1\n", "native-start-diagnostic-v1\n", "native-inspect-v1\n", "native-wpp-real-v1\n"};
    static const size_t lengths[] = {sizeof("listener-only-v1\n") - 1, sizeof("listener-observer-v1\n") - 1, sizeof("native-start-diagnostic-v1\n") - 1, sizeof("native-inspect-v1\n") - 1, sizeof("native-wpp-real-v1\n") - 1};
    for (unsigned int mode = 0; mode < 5; mode++) {
        if (count != (long)lengths[mode])
            continue;
        long i = 0;
        while (i < count && text[i] == tokens[mode][i])
            i++;
        if (i == count)
            return (int)mode + 1;
    }
    return 0;
}

static void log_result(const char *stage, int result)
{
    char text[160];
    int count = snprintf(text, sizeof(text), "listener-probe: %s rc=%d\n", stage, result);
    if (count <= 0 || count >= (int)sizeof(text))
        return;
    int fd = open(PROBE_DIR "/result.log", 1 | 64 | 1024, 0600);
    if (fd >= 0) {
        write(fd, text, (unsigned long)count);
        close(fd);
    }
}

static void log_inspect(const char *text)
{
    int fd = open(PROBE_DIR "/inspect.log", 1 | 64 | 1024, 0600);
    if (fd >= 0) {
        write(fd, text, __builtin_strlen(text));
        close(fd);
    }
}

static void dump_words(const char *tag, const void *object, unsigned int words)
{
    const u32 *fields = object;
    char line[160];
    for (unsigned int off = 0; off < words * 4; off += 4) {
        int count = snprintf(line, sizeof(line), "%s +%03x = %08x\n", tag, off, fields[off / 4]);
        if (count > 0 && count < (int)sizeof(line))
            log_inspect(line);
    }
}

static int printable_span(const char *data, unsigned int len)
{
    unsigned int letters = 0;
    for (unsigned int i = 0; i < len; i++) {
        unsigned int c = (unsigned char)data[i];
        if (c >= 0x20 && c <= 0x7e)
            letters++;
        else if (c != 0)
            return 0;
    }
    return letters != 0;
}

static void inspect_member_objects(const char *tag, const void *owner, void *base, unsigned int words)
{
    const u32 *fields = owner;
    char line[192];
    for (unsigned int off = 0; off < words * 4; off += 4) {
        u32 candidate = fields[off / 4];
        if (candidate & 3 || candidate < 0x1000)
            continue;
        u32 *object = (u32 *)candidate;
        u32 first = object[0];
        if (first < (u32)base || first >= (u32)base + 0x100000)
            continue;
        const char *identity = (const char *)object + 0x50;
        if (!printable_span(identity, 0x88))
            continue;
        char preview[33];
        unsigned int used = 0;
        for (unsigned int i = 0; i < 0x88 && used + 1 < sizeof(preview); i++) {
            char c = identity[i];
            if (!c)
                break;
            preview[used++] = c;
        }
        preview[used] = 0;
        int count = snprintf(line, sizeof(line), "%s +%03x -> %08x devinfo+0x50 ascii=\"%s\"\n",
                             tag, off, candidate, preview);
        if (count > 0 && count < (int)sizeof(line))
            log_inspect(line);
        char hex[3 * 0x88 + 8];
        unsigned int at = 0;
        for (unsigned int i = 0; i < 0x88; i++)
            at += (unsigned int)snprintf(hex + at, sizeof(hex) - at, " %02x", (unsigned char)identity[i]);
        log_inspect(tag);
        log_inspect(hex);
        log_inspect("\n");
    }
}

struct NativeDlInfo {
    const char *filename;
    void *base;
    const char *symbol;
    void *address;
};

struct NativePollFd {
    int fd;
    short events;
    short revents;
};

typedef int (*native_start_fn)(void *, const struct AawifiStartInfo *);
typedef int (*native_stop_fn)(void *);
typedef void *(*native_process_fn)(void);
typedef void *(*native_owner_fn)(void *);
struct DevconnFns {
    void *(*get_instance)(void);
    void *(*get_dbus)(void *);
    void *(*get_hmi)(void *);
    void (*notify)(void *, unsigned int, unsigned int);
    void (*projection)(void *, unsigned int, unsigned int);
    void *(*get_connmgr)(void *);
    void (*stop_dnr)(void *);
};
typedef int (*destroy_fn)(handle_t *);
extern int dladdr(const void *, struct NativeDlInfo *);
extern int pipe(int [2]);
extern int poll(struct NativePollFd *, unsigned long, int);
extern int pthread_create(handle_t *, const void *, void *(*)(void *), void *);
extern int pthread_join(handle_t, void **);

struct NativeStartJob {
    native_start_fn start;
    native_stop_fn stop;
    native_process_fn get_process;
    native_owner_fn get_owner;
    void *context;
    void *resolved;
    void *base;
    handle_t *owner;
    int fds[2];
    int timeout_ms;
    handle_t thread;
    unsigned int live;
    unsigned int canceled;
    unsigned int started;
    unsigned int inspect;
    unsigned int wpp;
    int result;
    unsigned int busy;
    unsigned int sessions;
    struct DevconnFns devconn;
    unsigned int devconn_ok;
    unsigned int devconn_live;
    unsigned int armed;
    handle_t devconn_thread;
};

static struct NativeStartJob native_job = {.fds = {-1, -1}};
_Static_assert(sizeof(struct NativePollFd) == 8, "Wrong pollfd ABI");

static int usb_aa_active(void);
static int phone_on_usb_serial(void);

static unsigned int devconn_env_ms(const char *name, unsigned int def)
{
    const char *v = getenv(name);
    if (!v || !*v)
        return def;
    unsigned int r = 0;
    for (; *v >= '0' && *v <= '9'; v++)
        r = r * 10 + (unsigned int)(*v - '0');
    return r ? r : def;
}

static int devconn_words_ok(const void *p, u32 a, u32 b)
{
    const char *no = getenv("AAWIFI_DEVCONN_NOPEEK");
    if (no && *no == '1')
        return 0;
    const u32 *w = p;
    return w[0] == a && w[1] == b;
}

extern char *strstr(const char *, const char *);

/* count ESTABLISHED entries whose local address is 192.168.53.1:5288
   (0135A8C0:14A8) in /proc/net/tcp (path overridable for tests). */
static int wifi_tcp_count(void)
{
    const char *path = getenv("AAWIFI_PROC_TCP");
    if (!path || !*path)
        path = "/proc/net/tcp";
    int fd = open(path, 0);
    if (fd < 0)
        return -1;
    /* procfs seq_file returns about one page per read(): loop to EOF,
       otherwise entries past the first page are never seen (§121). */
    static char tcpbuf[262144];
    long n = 0;
    for (;;) {
        long r = read(fd, tcpbuf + n, sizeof(tcpbuf) - 1 - n);
        if (r <= 0)
            break;
        n += r;
        if (n >= (long)sizeof(tcpbuf) - 1)
            break;
    }
    close(fd);
    if (n <= 0)
        return 0;
    tcpbuf[n] = 0;
    int count = 0;
    char *p = tcpbuf;
    while ((p = strstr(p, "0135A8C0:14A8"))) {
        p += 13;
        if (*p != 32 && *p != 9)
            continue;
        while (*p == 32 || *p == 9) p++;
        while (*p && *p != 32 && *p != 9 && *p != 10) p++;
        while (*p == 32 || *p == 9) p++;
        if (p[0] == '0' && p[1] == '1' && (p[2] == 32 || p[2] == 9))
            count++;
    }
    return count;
}

/* §118 option A: after a wireless session ends, emit the native
   NotifyDeviceConnection(Disconnect) on the HMI bus, as on USB unplug,
   so MMUI clears androidauto status and the next session can display. */
static void *devconn_monitor(void *data)
{
    struct NativeStartJob *job = data;
    unsigned int poll_ms = devconn_env_ms("AAWIFI_DEVCONN_POLL_MS", 1000);
    unsigned int delay_ms = devconn_env_ms("AAWIFI_DEVCONN_DELAY_MS", 1500);
    unsigned int handover_ms = devconn_env_ms("AAWIFI_DEVCONN_HANDOVER_MS", 8000);
    unsigned int fast_ms = devconn_env_ms("AAWIFI_DEVCONN_FAST_MS", 200);
    unsigned long elapsed = 0, close_at = 0, handover_until = 0;
    int prev = -1, serial_seen = 0;
    while (!__sync_fetch_and_add(&job->canceled, 0)) {
        unsigned int wait = (handover_until && elapsed < handover_until) ||
                            close_at ? fast_ms : poll_ms;
        poll(NULL, 0, (int)wait);
        if (__sync_fetch_and_add(&job->canceled, 0))
            return NULL;
        elapsed += wait;
        if (!__sync_fetch_and_add(&job->devconn_ok, 0))
            continue;
        /* ss125 handover: the phone plugged to USB mid-session ends the
           Wi-Fi session itself (iStatus 280); BLM's 3 s DNR timer would
           fire long before the DevMgr attach (~30 s AOA re-enumeration).
           Disarm it repeatedly during the handover window, exactly like
           ReceiveDevMgrDisabledCap does natively. */
        if (__sync_fetch_and_add(&job->armed, 0) && usb_aa_active() &&
            !handover_until) {
            handover_until = elapsed + handover_ms;
            log_result("devconn-handover-dnr-suppress", 0);
        }
        if (handover_until) {
            job->devconn.stop_dnr(
                job->devconn.get_connmgr(job->devconn.get_instance()));
            if (elapsed >= handover_until) {
                handover_until = 0;
                log_result("devconn-handover-end", 0);
            }
        }
        int now = wifi_tcp_count();
        if (now < 0)
            continue;
        if (prev <= 0 && now > 0 && __sync_fetch_and_add(&job->armed, 0))
            log_result("devconn-session-seen", now);
        if (prev > 0 && now == 0 && __sync_fetch_and_add(&job->armed, 0)) {
            close_at = elapsed;
            log_result("devconn-session-closed", 0);
        }
        prev = now;
        if (now == 0)
            serial_seen = 0;
        /* ss132: the phone itself just plugged into USB while its Wi-Fi
           session is live: BLM will StartSession(USB) in ~1 s and get 279
           because the Wi-Fi session still exists -> 30 s retry.  End it
           now via the same RaceAap stop the destroy path uses. */
        if (!serial_seen && now > 0 &&
            __sync_fetch_and_add(&job->armed, 0) && phone_on_usb_serial()) {
            serial_seen = 1;
            if (!handover_until) {
                handover_until = elapsed + handover_ms;
                log_result("devconn-handover-dnr-suppress", 0);
            }
            void *ctx = __atomic_load_n(&job->resolved, __ATOMIC_ACQUIRE);
            if (!ctx)
                ctx = job->context;
            if (ctx && job->stop) {
                int src = job->stop(ctx);
                log_result("devconn-usb-handover-stop", src);
            }
        }
        if (!__sync_fetch_and_add(&job->armed, 0) || !close_at)
            continue;
        /* ss135: with no connection, keep waiting for delay_ms (the DNR
           dialog shows ~its own delay); when a NEW connection appears
           first, notify at this very poll -- before BLM activates the
           new session (~4 s) -- but never earlier than 1000 ms after
           the close so the DNR dialog is already displayed. */
        if (now <= 0 && elapsed - close_at < delay_ms)
            continue;
        if (now > 0 && elapsed - close_at < 1000)
            continue;
        close_at = 0;
        if (usb_aa_active()) {
            log_result("devconn-skip-usb", 0);
            __sync_lock_test_and_set(&job->armed, 0);
            continue;
        }
        if (enabled() < 2)
            continue;
        void *hmi = job->devconn.get_hmi(
            job->devconn.get_dbus(job->devconn.get_instance()));
        /* §122: as VideoManager::ReceiveProjectionStatus(AAP_PROJECTION_OFF)
           does natively, report projection off first so MMUI leaves
           VIDEO_OFF_TRAN (VideoStatus=0), then the device disconnect. */
        job->devconn.projection(hmi, 0, 0);
        job->devconn.notify(hmi, 0, 0);
        log_result(now > 0 ? "devconn-notified-before-new-session"
                         : "devconn-disconnect-notified", 0);
        __sync_lock_test_and_set(&job->armed, 0);
    }
    return NULL;
}

/* USB Android Auto (AOA accessory mode) active: a real head unit never
   offers Wi-Fi projection while the phone is in wired AA, and forcing
   conn_status here kills the USB session (rapport ss107-109). sysfs root
   overridable for tests via AAWIFI_USB_SYSFS. */
struct AaDirent {
    unsigned long d_ino;
    long d_off;
    unsigned short d_reclen;
    unsigned char d_type;
    char d_name[256];
};

static int usb_aa_active(void)
{
    const char *root = getenv("AAWIFI_USB_SYSFS");
    if (!root || !*root)
        root = "/sys/bus/usb/devices";
    void *dir = opendir(root);
    if (!dir)
        return 0;
    int active = 0;
    struct AaDirent *entry;
    while (!active && (entry = (struct AaDirent *)readdir(dir))) {
        char path[512];
        char buf[16];
        __PTRDIFF_TYPE__ n;
        int fd;
        snprintf(path, sizeof(path), "%s/%s/idVendor", root, entry->d_name);
        fd = open(path, 0);
        if (fd < 0)
            continue;
        n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n < 4 || buf[0] != '1' || buf[1] != '8' || buf[2] != 'd' || buf[3] != '1')
            continue;
        snprintf(path, sizeof(path), "%s/%s/idProduct", root, entry->d_name);
        fd = open(path, 0);
        if (fd < 0)
            continue;
        n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n >= 4 && buf[0] == '2' && buf[1] == 'd' && buf[2] == '0' &&
            buf[3] >= '0' && buf[3] <= '5')
            active = 1;
    }
    closedir(dir);
    return active;
}

/* read a small text file, trim trailing whitespace, return length */
static long read_trimmed(const char *path, char *out, long cap)
{
    int fd = open(path, 0);
    if (fd < 0)
        return -1;
    long n = read(fd, out, cap - 1);
    close(fd);
    if (n <= 0)
        return -1;
    while (n > 0 && (out[n - 1] == 10 || out[n - 1] == 13 ||
                     out[n - 1] == 32 || out[n - 1] == 9))
        n--;
    out[n] = 0;
    return n;
}

/* AP credentials, per unit: the WPA key lives in AA_CONF (one
   "AP_KEY=<8-63 chars>" line, created by aawatchd on first boot); the
   BSSID is wlan0's own MAC address.  Both paths overridable for tests
   (like AAWIFI_PHONE_SERIAL). */
static long ap_conf_key(char *out, long cap)
{
    const char *cf = getenv("AAWIFI_AP_CONF");
    if (!cf || !*cf)
        cf = AA_CONF;
    int fd = open(cf, 0);
    if (fd < 0)
        return -1;
    char buf[256];
    long n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0)
        return -1;
    buf[n] = 0;
    char *p = buf;
    while (*p) {
        char *e = p;
        while (*e && *e != '\n')
            e++;
        static const char prefix[] = "AP_KEY=";
        long i = 0;
        while (prefix[i] && p + i < e && p[i] == prefix[i])
            i++;
        if (!prefix[i] && i < e - p) {
            const char *v = p + i;
            long len = e - v;
            while (len > 0 && (v[len - 1] == '\r' || v[len - 1] == ' ' || v[len - 1] == '\t'))
                len--;
            if (len < 8 || len > 63 || len >= cap)
                return -1;
            memcpy(out, v, (unsigned long)len);
            out[len] = 0;
            return len;
        }
        p = *e ? e + 1 : e;
    }
    return -1;
}

/* wlan0 MAC as "xx:xx:xx:xx:xx:xx" (hex digits, colons), -1 if the
   sysfs node is absent or malformed : never announce a wrong BSSID. */
static long wlan_bssid(char *out, long cap)
{
    const char *af = getenv("AAWIFI_WLAN_ADDR");
    if (!af || !*af)
        af = AA_WLAN_ADDR;
    char buf[32];
    long n = read_trimmed(af, buf, sizeof(buf));
    if (n != 17 || cap < 18)
        return -1;
    for (long i = 0; i < 17; i++) {
        char c = buf[i];
        if (i % 3 == 2) {
            if (c != ':')
                return -1;
        } else if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
                     (c >= 'A' && c <= 'F')))
            return -1;
    }
    memcpy(out, buf, 18);
    return 17;
}

/* serial published by aawppd (WifiVersionResponse field 3) ; empty
   when absent, never a built-in phone identity. */
static void phone_serial_or_empty(char *out, long cap)
{
    const char *sf = getenv("AAWIFI_PHONE_SERIAL");
    if (!sf || !*sf)
        sf = PROBE_DIR "/phone-serial";
    if (read_trimmed(sf, out, cap) <= 0)
        out[0] = 0;
}

/* ss132: the phone the Wi-Fi session belongs to just appeared on USB
   (it enumerates as e.g. 2717:ff40 MTP before the AOA switch): its USB
   'serial' attribute equals the serial aawppd learned from
   WifiVersionResponse.  Match -> handover stop before BLM's 30 s retry. */
static int phone_on_usb_serial(void)
{
    const char *sf = getenv("AAWIFI_PHONE_SERIAL");
    if (!sf || !*sf)
        sf = "/tmp/aawifi-native-probe/phone-serial";
    char want[96];
    long wl = read_trimmed(sf, want, sizeof(want));
    if (wl <= 0)
        return 0;
    const char *root = getenv("AAWIFI_USB_SYSFS");
    if (!root || !*root)
        root = "/sys/bus/usb/devices";
    void *dir = opendir(root);
    if (!dir)
        return 0;
    int found = 0;
    struct AaDirent *entry;
    while (!found && (entry = (struct AaDirent *)readdir(dir))) {
        char path[512], buf[96];
        snprintf(path, sizeof(path), "%s/%s/serial", root, entry->d_name);
        long bl = read_trimmed(path, buf, sizeof(buf));
        if (bl != wl)
            continue;
        long i;
        for (i = 0; i < wl && buf[i] == want[i]; i++)
            ;
        if (i == wl)
            found = 1;
    }
    closedir(dir);
    return found;
}

static int native_start_once(struct NativeStartJob *job, char event)
{
    struct AawifiStartInfo libinfo;
    char devname[64] = "Android Phone";
    char devserial[64];
    phone_serial_or_empty(devserial, sizeof(devserial));
    if (!devserial[0])
        memcpy(devserial, "aawifi-phone", sizeof("aawifi-phone"));
    if (event == 1) {
        int fd = open(PROBE_DIR "/identity", 0);
        if (fd >= 0) {
            char raw[256];
            long count = read(fd, raw, sizeof(raw) - 1);
            close(fd);
            if (count > 0) {
                raw[count] = 0;
                char *nl = raw;
                while (*nl && *nl != '\n')
                    nl++;
                int have_serial = *nl == '\n' && nl[1];
                if (nl != raw) {
                    *nl = 0;
                    unsigned int i = 0;
                    for (; raw[i] && i < sizeof(devname) - 1; i++)
                        devname[i] = raw[i];
                    devname[i] = 0;
                    if (have_serial) {
                        const char *s = nl + 1;
                        unsigned int j = 0;
                        for (; s[j] && s[j] != '\n' && j < sizeof(devserial) - 1; j++)
                            devserial[j] = s[j];
                        devserial[j] = 0;
                    }
                }
            }
        }
        aawifi_make_wifi_start(&libinfo, devname, devserial);
        void *interface = dlopen("libaap_interface.so", 2 | 4);
        if (usb_aa_active()) {
            log_result("usb-aa-active", 1);
            if (interface)
                dlclose(interface);
            return 1;
        }
        conn_status_fn conn_status = interface ?
            (conn_status_fn)dlsym(interface, "aap_device_connection_status") : NULL;
        native_start_fn lib_start = interface ?
            (native_start_fn)dlsym(interface, "aap_start_session") : NULL;
        struct NativeDlInfo lib = {0};
        handle_t *slot = NULL;
        if (conn_status && dladdr((void *)conn_status, &lib) && lib.base)
            slot = (handle_t *)((char *)lib.base + 0x2e8ec);
        if (slot && *slot) {
            /* §127: a second TCP connection while a session is live must not
               reach aap_start_session: even refused (279) it tears down the
               live session. The phone retries once the old one is gone. */
            if (wifi_tcp_count() >= 2) {
                log_result("second-connection-ignored", 2);
                if (interface)
                    dlclose(interface);
                return 1;
            }
            if (lib_start) {
                cert_time_fn cert_time =
                    (cert_time_fn)dlsym(interface, "aap_set_cert_verification_time");
                if (cert_time) {
                    int csrc;
                    int crc = cert_time(slot, cert_time_now(&csrc));
                    log_result("cert-time", crc);
                    log_result("cert-time-src", csrc);
                } else {
                    log_result("cert-time-missing", 0);
                }
                int lrc = lib_start(slot, &libinfo);
                log_result("lib-start-session", lrc);
                if (lrc != 0) {
                    log_result("lib-start-busy", lrc);
                    if (interface)
                        dlclose(interface);
                    return 1;
                }
            }
            u8 status[0x400];
            memset(status, 0, sizeof(status));
            *(u32 *)status = 0x100;
            *(u32 *)(status + 0x24) = 1;
            char serial[96];
            phone_serial_or_empty(serial, sizeof(serial));
            if (!serial[0])
                log_result("conn-status-no-serial", 0);
            unsigned long sl = (unsigned long)__builtin_strlen(serial) + 1;
            memcpy(status + 0x28, serial, sl);
            memcpy(status + 0x58, serial, sl);
            int accepted = -1;
            for (int attempt = 0; attempt < 12 && accepted != 0; attempt++) {
                if (attempt)
                    poll(NULL, 0, 250);
                accepted = conn_status(slot, status);
            }
            log_result("conn-status-accept", accepted);
        } else {
            log_result("conn-status-slot", (int)(handle_t)slot);
        }
        if (interface)
            dlclose(interface);
    }
    void *context = job->context;
    if (job->get_process && job->get_owner) {
        void *process = job->get_process();
        context = process ? job->get_owner(process) : NULL;
        if (!context || (char *)context + 4 != (char *)job->owner) {
            log_result("native-owner-binding", -1);
            return 0;
        }
        log_result("native-owner-binding", 0);
    }
    if (!context)
        return 0;
    __atomic_store_n(&job->resolved, context, __ATOMIC_RELEASE);
    if (job->inspect) {
        void *process = job->get_process ? job->get_process() : NULL;
        log_inspect("inspect-begin\n");
        dump_words("aap-proc", process, 0x90);
        dump_words("race-aap", context, 0x50);
        inspect_member_objects("aap-proc", process, job->base, 0x90);
        inspect_member_objects("race-aap", context, job->base, 0x50);
        log_result("native-inspect", 0);
        return 0;
    }
    struct AawifiStartInfo info;
    if (job->wpp) {
        char name[64] = "Android Phone";
        char serial[64];
        phone_serial_or_empty(serial, sizeof(serial));
        if (!serial[0])
            memcpy(serial, "aawifi-phone", sizeof("aawifi-phone"));
        int fd = open(PROBE_DIR "/identity", 0);
        if (fd >= 0) {
            char raw[256];
            long count = read(fd, raw, sizeof(raw) - 1);
            close(fd);
            if (count > 0) {
                raw[count] = 0;
                char *nl = raw;
                while (*nl && *nl != '\n')
                    nl++;
                int have_serial = *nl == '\n' && nl[1];
                if (nl != raw) {
                    *nl = 0;
                    unsigned int i = 0;
                    for (; raw[i] && i < sizeof(name) - 1; i++)
                        name[i] = raw[i];
                    name[i] = 0;
                    if (have_serial) {
                        const char *s = nl + 1;
                        unsigned int j = 0;
                        for (; s[j] && s[j] != '\n' && j < sizeof(serial) - 1; j++)
                            serial[j] = s[j];
                        serial[j] = 0;
                    }
                }
            }
        }
        if (aawifi_make_wifi_start(&info, name, serial))
            return 0;
    } else if (aawifi_make_wifi_start(&info, "CMU local diagnostic peer", "aawifi-local-diagnostic")) {
        return 0;
    }
    log_result("native-start-begin", 0);
    job->result = job->start(context, &info);
    log_result("native-start-return", job->result);
    if (job->result == 0)
        __sync_lock_test_and_set(&job->started, 1);
    return 0;
}

static void *native_start_worker(void *data)
{
    struct NativeStartJob *job = data;
    struct NativePollFd request = {job->fds[0], 1, 0};
    int idle_logged = 0, wait_err_logged = 0;
    while (!__sync_fetch_and_add(&job->canceled, 0)) {
        request.revents = 0;
        int ready = poll(&request, 1, job->timeout_ms);
        if (__sync_fetch_and_add(&job->canceled, 0))
            return NULL;
        if (ready == 0) {
            /* timeout_ms only bounds the idle log cadence : a long AA
             * session must not kill the worker (bug sec.159). */
            if (!idle_logged) {
                log_result("native-start-idle", 0);
                idle_logged = 1;
            }
            continue;
        }
        if (ready < 0) {
            /* any poll error (incl. EINTR) : back off and keep polling, the
             * worker must not die (bug sec.159). */
            if (!wait_err_logged) {
                log_result("native-start-wait-err", ready);
                wait_err_logged = 1;
            }
            poll(NULL, 0, 10);
            continue;
        }
        char event;
        if (!(request.revents & 1) || read(job->fds[0], &event, 1) != 1) {
            log_result("native-start-wait", ready);
            return NULL;
        }
        idle_logged = wait_err_logged = 0;
        __sync_lock_test_and_set(&job->busy, 1);
        int ran = native_start_once(job, event) == 0;
        /* drop 0x303 events queued while the sequence was running */
        request.revents = 0;
        while (poll(&request, 1, 0) == 1 && (request.revents & 1)) {
            char dropped;
            if (read(job->fds[0], &dropped, 1) == 1)
                log_result("tcp-0x303-dropped", 0);
            request.revents = 0;
        }
        __sync_lock_release(&job->busy);
        if (ran) {
            job->sessions++;
            log_result("native-session", (int)job->sessions);
            __sync_lock_test_and_set(&job->armed, 1);
        }
    }
    return NULL;
}

static int prepare_native_start(handle_t *owner)
{
    struct NativeDlInfo origin = {0};
    if (!dladdr((void *)original_session_callback, &origin) ||
        !origin.filename || !origin.base || !same_text(origin.filename, "/jci/aapa/blmjciaapa.so") ||
        (handle_t)original_session_callback - (handle_t)origin.base != 0x8b128) {
        log_result("native-owner-contract", -1);
        return -1;
    }
    native_job.start = (native_start_fn)((char *)origin.base + 0x8d8f0);
    native_job.stop = (native_stop_fn)((char *)origin.base + 0x8dd00);
    native_job.get_process = (native_process_fn)((char *)origin.base + 0x62670);
    native_job.get_owner = (native_owner_fn)((char *)origin.base + 0x7f614);
    native_job.context = NULL;
    native_job.base = origin.base;
    native_job.owner = owner;
    native_job.timeout_ms = 900000;
    native_job.result = -1;
    if (pipe(native_job.fds)) {
        native_job.owner = NULL;
        log_result("native-worker-pipe", -1);
        return -1;
    }
    int result = pthread_create(&native_job.thread, NULL, native_start_worker, &native_job);
    if (result) {
        close(native_job.fds[0]);
        close(native_job.fds[1]);
        native_job.fds[0] = native_job.fds[1] = -1;
        native_job.owner = NULL;
        log_result("native-worker-create", result);
        return -1;
    }
    __sync_lock_test_and_set(&native_job.live, 1);
    if (!__sync_fetch_and_add(&native_job.devconn_ok, 0)) {
        char *b = origin.base;
        native_job.devconn.get_instance = (void *(*)(void))(b + 0x62670);
        native_job.devconn.get_dbus = (void *(*)(void *))(b + 0x62614);
        native_job.devconn.get_hmi = (void *(*)(void *))(b + 0x62574);
        native_job.devconn.notify =
            (void (*)(void *, unsigned int, unsigned int))(b + 0x5869c);
        native_job.devconn.projection =
            (void (*)(void *, unsigned int, unsigned int))(b + 0x58264);
        native_job.devconn.get_connmgr = (void *(*)(void *))(b + 0x872fc);
        native_job.devconn.stop_dnr = (void (*)(void *))(b + 0x779bc);
        if (devconn_words_ok(native_job.devconn.get_instance, 0xe92d4830, 0xe28db00c) &&
            devconn_words_ok(native_job.devconn.get_dbus, 0xe52db004, 0xe28db000) &&
            devconn_words_ok(native_job.devconn.get_hmi, 0xe52db004, 0xe28db000) &&
            devconn_words_ok(native_job.devconn.notify, 0xe92d4800, 0xe28db004) &&
            devconn_words_ok(native_job.devconn.projection, 0xe92d4800, 0xe28db004) &&
            devconn_words_ok(native_job.devconn.get_connmgr, 0xe52db004, 0xe28db000) &&
            devconn_words_ok(native_job.devconn.stop_dnr, 0xe92d4810, 0xe28db008) &&
            devconn_words_ok(native_job.stop, 0xe92d4800, 0xe28db004)) {
            __sync_lock_test_and_set(&native_job.devconn_ok, 1);
        } else {
            log_result("devconn-guard-mismatch", 0);
        }
    }
    result = pthread_create(&native_job.devconn_thread, NULL, devconn_monitor, &native_job);
    if (result) {
        log_result("devconn-thread-create", result);
    } else {
        __sync_lock_test_and_set(&native_job.devconn_live, 1);
    }
    log_result("native-worker-ready", 0);
    return 0;
}

__attribute__((visibility("default")))
int aap_destroy_session(handle_t *owner)
{
    void *interface = NULL;
    destroy_fn destroy = (destroy_fn)dlsym(NEXT_SYMBOL, "aap_destroy_session");
    if (!destroy) {
        interface = dlopen("libaap_interface.so", 2 | 4);
        destroy = interface ? (destroy_fn)dlsym(interface, "aap_destroy_session") : NULL;
    }
    if (!destroy) {
        if (interface)
            dlclose(interface);
        return -1;
    }
    int owns_job = native_job.owner == owner && owner;
    if (owns_job && __sync_fetch_and_add(&native_job.live, 0)) {
        __sync_lock_test_and_set(&native_job.canceled, 1);
        const char cancel = 0;
        write(native_job.fds[1], &cancel, 1);
        int joined = pthread_join(native_job.thread, NULL);
        if (joined) {
            log_result("native-worker-join", joined);
            if (interface)
                dlclose(interface);
            return -1;
        }
        __sync_lock_test_and_set(&native_job.live, 0);
        if (__sync_fetch_and_add(&native_job.devconn_live, 0)) {
            int djoin = pthread_join(native_job.devconn_thread, NULL);
            if (djoin)
                log_result("devconn-thread-join", djoin);
            __sync_lock_test_and_set(&native_job.devconn_live, 0);
        }
        if (__sync_fetch_and_add(&native_job.started, 0) && native_job.stop) {
            void *context = __atomic_load_n(&native_job.resolved, __ATOMIC_ACQUIRE);
            if (!context)
                context = native_job.context;
            if (context) {
                int stopped = native_job.stop(context);
                log_result("native-stop-return", stopped);
            }
        }
    }
    int result = destroy(owner);
    if (owns_job) {
        close(native_job.fds[0]);
        close(native_job.fds[1]);
        native_job.fds[0] = native_job.fds[1] = -1;
        native_job.owner = NULL;
        native_job.started = 0;
        native_job.canceled = 0;
        native_job.busy = 0;
        native_job.sessions = 0;
        native_job.devconn_ok = 0;
        native_job.armed = 0;
        __sync_lock_release(&tcp_event_logged);
        __sync_lock_release(&observer_claimed);
        __sync_lock_release(&create_attempted);
        log_result("native-job-rearmed", 0);
    }
    if (interface)
        dlclose(interface);
    return result;
}

static void observe_session(void *context, const void *payload)
{
    int log_event = 0;
    if (payload) {
        const u32 *words = payload;
        if (words[0] == 0x303) {
            log_result("tcp-0x303-reason", (int)words[1]);
            log_event = 1;
        }
    }
    session_callback_fn callback = original_session_callback;
    if (callback) {
        callback(context, payload);
        if (log_event) {
            log_result("tcp-0x303-forwarded", 0);
            if (__sync_fetch_and_add(&native_job.live, 0) && !__sync_fetch_and_add(&native_job.canceled, 0)) {
                if (__sync_fetch_and_add(&native_job.busy, 0)) {
                    log_result("tcp-0x303-busy", 0);
                } else {
                    const char event = 1;
                    write(native_job.fds[1], &event, 1);
                }
            }
        }
    }
}

__attribute__((visibility("default")))
int aap_create_session(const char *xml, const void *wifi, const void *callbacks, handle_t *out)
{
    create_fn create = (create_fn)dlsym(NEXT_SYMBOL, "aap_create_session");
    if (!create)
        return -1;
    int mode = is_owner() ? enabled() : 0;
    const void *effective_callbacks = callbacks;
    int observing = 0;
    if (mode >= 2 && callbacks && ((const struct CallbackTable *)callbacks)->session &&
        __sync_bool_compare_and_swap(&observer_claimed, 0, 1)) {
        observed_callbacks = *(const struct CallbackTable *)callbacks;
        original_session_callback = observed_callbacks.session;
        observed_callbacks.session = observe_session;
        tcp_event_logged = 0;
        __sync_synchronize();
        effective_callbacks = &observed_callbacks;
        observing = 1;
    }
    int result = create(xml, wifi, effective_callbacks, out);
    if (result && observing) {
        original_session_callback = NULL;
        __sync_lock_release(&observer_claimed);
    }
    if (result && mode)
        log_result("create-failed", result);
    if (result || !out || !*out || !mode)
        return result;
    if (__sync_lock_test_and_set(&create_attempted, 1))
        return result;
    if (mode >= 3) {
        if (!observing || prepare_native_start(out))
            return result;
        native_job.inspect = mode == 4;
        native_job.wpp = mode == 5;
    }
    void *interface = dlopen("libaap_interface.so", 2 | 4);
    update_fn update = interface ? (update_fn)dlsym(interface, "aap_update_info") : NULL;
    if (!update) {
        log_result("resolve-update", -1);
        if (interface)
            dlclose(interface);
        return result;
    }
    struct UpdateInfo info = {0};
    const char *ip = mode == 5 ? "192.168.53.1" : "10.77.0.10";
    for (unsigned int i = 0; ip[i]; i++)
        info.wifi.ip[i] = ip[i];
    info.type = 1;
    info.wifi.port = mode == 5 ? 5288 : 5289;
    info.wifi.receive_window = 0x4000;
    int skip_update = 0;
    if (mode == 5) {
        char bssid[32];
        char passphrase[96];
        const char ssid[] = AA_SSID;
        if (ap_conf_key(passphrase, sizeof(passphrase)) < 0) {
            log_result("update-no-ap-key", -1);
            skip_update = 1;
        } else if (wlan_bssid(bssid, sizeof(bssid)) < 0) {
            log_result("update-no-bssid", -1);
            skip_update = 1;
        } else {
            for (unsigned int i = 0; bssid[i]; i++)
                info.wifi.bssid[i] = bssid[i];
            for (unsigned int i = 0; i < sizeof(ssid); i++)
                info.wifi.ssid[i] = ssid[i];
            for (unsigned int i = 0; passphrase[i]; i++)
                info.wifi.passphrase[i] = passphrase[i];
            info.wifi.security = 5;      /* WPA2_PERSONAL : AP AA sans fil */
            info.wifi.channel_count = 1;
            info.wifi.channels[0] = AA_CHANNEL;
        }
    } else if (mode >= 3) {
        const char bssid[] = "02:00:00:00:00:01";
        const char ssid[] = "CMU-local-diagnostic";
        const char passphrase[] = "diagnostic-not-a-real-ap";
        for (unsigned int i = 0; i < sizeof(bssid); i++)
            info.wifi.bssid[i] = bssid[i];
        for (unsigned int i = 0; i < sizeof(ssid); i++)
            info.wifi.ssid[i] = ssid[i];
        for (unsigned int i = 0; i < sizeof(passphrase); i++)
            info.wifi.passphrase[i] = passphrase[i];
        info.wifi.security = 5;
        info.wifi.channel_count = 1;
        info.wifi.channels[0] = 6;
    }
    log_result("create", result);
    if (skip_update) {
        /* jamais d'AP annoncee avec une cle ou un BSSID faux */
        dlclose(interface);
        return result;
    }
    int update_result = update(out, &info);
    log_result("update", update_result);
    dlclose(interface);
    return result;
}
