/*
 * aawppd - WPP (WiFi Projection Protocol) bypass daemon for CMU 74.00.324.
 *
 * Plays the head-unit side of the Android Auto wireless bootstrap on the
 * BCA-provided RFCOMM pts (service 14 "Android VDT"). Sequence:
 *   HU -> WifiVersionRequest(4)      phone -> WifiVersionResponse(5)
 *   HU -> WifiStartRequest(1) ip:port
 *   phone -> WifiInfoRequest(2)      HU -> WifiInfoResponse(3) creds
 *   phone joins AP, opens TCP, phone -> WifiStartResponse(7)
 * Frame: [u16be payload_len][u16be msg_id][payload]
 *
 * Usage: aawppd <pts> <ssid> <key> <bssid> <ip> <port> [-f freqMHz]
 * Static build for glibc 2.11 CMU.
 */
#define _POSIX_C_SOURCE 199309L
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdint.h>
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "aawppd_offer.h"

static long mono_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

#define LOGF(...) do { \
    long _m = mono_ms(); \
    fprintf(stderr, "[%ld.%03ld] ", _m / 1000, _m % 1000); \
    fprintf(stderr, __VA_ARGS__); fflush(stderr); } while (0)

static void evarint(uint64_t v, uint8_t **o) {
    while (v >= 0x80) { *(*o)++ = (v & 0x7f) | 0x80; v >>= 7; }
    *(*o)++ = v;
}
static void efield_varint(uint32_t f, uint64_t v, uint8_t **o) {
    evarint((f << 3) | 0, o); evarint(v, o);
}
static void efield_str(uint32_t f, const char *s, uint8_t **o) {
    evarint((f << 3) | 2, o);
    evarint(strlen(s), o);
    memcpy(*o, s, strlen(s)); *o += strlen(s);
}

static int read_full(int fd, uint8_t *buf, size_t len, int timeout_ms) {
    size_t got = 0;
    while (got < len) {
        fd_set rf; FD_ZERO(&rf); FD_SET(fd, &rf);
        struct timeval tv = { timeout_ms / 1000, (timeout_ms % 1000) * 1000 };
        int s = select(fd + 1, &rf, 0, 0, &tv);
        if (s <= 0) return s == 0 ? -2 : -1;
        ssize_t n = read(fd, buf + got, len - got);
        if (n <= 0) return -1;
        got += n;
    }
    return 0;
}

static int send_frame(int fd, uint16_t id, const uint8_t *pl, uint16_t len) {
    uint8_t h[4] = { len >> 8, len, id >> 8, id & 0xff };
    if (write(fd, h, 4) != 4) return -1;
    if (len && write(fd, pl, len) != len) return -1;
    LOGF(">> id=%u len=%u\n", id, len);
    return 0;
}

static int read_frame(int fd, uint16_t *id, uint8_t *pl, uint16_t *len,
                      int timeout_ms) {
    uint8_t h[4];
    int r = read_full(fd, h, 4, timeout_ms);
    if (r) return r;
    *len = (h[0] << 8) | h[1];
    *id = (h[2] << 8) | h[3];
    if (*len > 4096) return -3;
    if (*len) {
        r = read_full(fd, pl, *len, timeout_ms);
        if (r) return r;
    }
    LOGF("<< id=%u len=%u: ", *id, *len);
    for (int i = 0; i < *len && i < 48; i++) LOGF("%02x", pl[i]);
    LOGF("\n");
    return 0;
}

static int open_ap;  /* -o: AP ouvert (jci-wifiap.sh natif, aucune cle) */

/* WifiSetupInfo(11): {major=1, minor=6, setup_token=3,
   wpp_endpoint=4{ip_address=1,port=2},
   access_point_info=5{ssid=1,key=2,bssid=3,security=4,ap_type=5,channels=6}} */
static int send_setup(int fd, uint8_t *pl, const char *ip, int port,
                      const char *ssid, const char *key, const char *bssid) {
    uint8_t *e2 = pl + 200, *a2 = pl + 400, *e0 = e2, *a0 = a2, *o;
    efield_str(1, ip, &e2);
    efield_varint(2, port, &e2);
    efield_str(1, ssid, &a2);
    if (!open_ap)
        efield_str(2, key, &a2);
    efield_str(3, bssid, &a2);
    efield_varint(4, open_ap ? 1 : 8, &a2);  /* OPEN : WPA2_PERSONAL */
    efield_varint(5, 1, &a2);   /* DYNAMIC (as aa-proxy-rs sends) */
    evarint((6 << 3) | 2, &a2); /* channels as bytes */
    evarint(3, &a2);
    *a2++ = 1; *a2++ = 6; *a2++ = 11;
    o = pl;
    efield_varint(1, 1, &o);
    efield_varint(2, 6, &o);
    evarint((3 << 3) | 2, &o);  /* setup_token: stable per HU/network */
    evarint(6, &o);
    memcpy(o, "CMUAP9", 6); o += 6;
    evarint((4 << 3) | 2, &o);
    evarint(e2 - e0, &o);
    memcpy(o, e0, e2 - e0); o += e2 - e0;
    evarint((5 << 3) | 2, &o);
    evarint(a2 - a0, &o);
    memcpy(o, a0, a2 - a0); o += a2 - a0;
    return send_frame(fd, 11, pl, o - pl);
}

/* non-LISTEN socket on our announced port = phone TCP session in progress */
/* ESTABLISHED (01) connection on our port only: CLOSE_WAIT sockets left
   by a refused session must not look like a live session, otherwise the
   offer is never repeated and Wi-Fi never comes back (rapport §126). */
static int tcp_session_seen(unsigned port) {
    char pat[8], line[256], local[64], state[8];
    snprintf(pat, sizeof(pat), ":%04X", port);
    FILE *f = fopen("/proc/net/tcp", "r");
    if (!f) return 0;
    int found = 0;
    while (fgets(line, sizeof(line), f)) {
        if (sscanf(line, " %*d: %63s %*s %7s", local, state) != 2)
            continue;
        if (strlen(local) == 13 && !strcmp(local + 8, pat) &&
            !strcmp(state, "01"))
            found = 1;
    }
    fclose(f);
    return found;
}

/* LISTEN socket on our announced port = native AA listener ready */
static int listener_present(unsigned port) {
    char pat[8], line[256], local[64], state[8];
    snprintf(pat, sizeof(pat), ":%04X", port);
    FILE *f = fopen("/proc/net/tcp", "r");
    if (!f) return 0;
    int found = 0;
    while (fgets(line, sizeof(line), f)) {
        if (sscanf(line, " %*d: %63s %*s %7s", local, state) != 2)
            continue;
        if (strlen(local) == 13 && !strcmp(local + 8, pat) &&
            !strcmp(state, "0A"))
            found = 1;
    }
    fclose(f);
    return found;
}

/* announced IP configured on a local iface = AP fully up (aawatchd only
   adds it after hostapd reports ENABLED). A stale LISTEN socket can
   survive ap_down, so the listener alone is not proof the AP exists. */
static int ip_local(const char *ip) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return 0;
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    inet_pton(AF_INET, ip, &a.sin_addr);
    int ok = bind(fd, (struct sockaddr *)&a, sizeof(a)) == 0;
    close(fd);
    return ok;
}

/* /tmp/aa-ap-ready is created by aawatchd only once hostapd is ENABLED,
   the IP is on wlan0 and udhcpd/iptables are up (and removed on
   ap_down/abort): lo always carries 192.168.53.1/32 since §76, so
   ip_local alone cannot distinguish client-mode from a beaconing AP. */
static int ap_ready(void) {
    return access("/tmp/aa-ap-ready", F_OK) == 0;
}

/* USB Android Auto (AOA accessory mode) active: a real HU never offers
   Wi-Fi projection while the phone is in wired AA -- inviting it over
   WPP makes the phone open TCP 5288, our chain then pokes jciAAPA and
   the USB session dies on ping timeout (rapport ss107-109). */
static int usb_aoa_devpath(char *out, size_t outsz) {
    const char *root = getenv("AAWIFI_USB_SYSFS");
    if (!root || !*root) root = "/sys/bus/usb/devices";
    DIR *d = opendir(root);
    if (!d) return 0;
    int active = 0;
    struct dirent *e;
    while (!active && (e = readdir(d))) {
        char path[512], buf[16];
        snprintf(path, sizeof(path), "%s/%s/idVendor", root, e->d_name);
        int fd = open(path, O_RDONLY);
        if (fd < 0) continue;
        ssize_t n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n < 4 || memcmp(buf, "18d1", 4)) continue;
        snprintf(path, sizeof(path), "%s/%s/idProduct", root, e->d_name);
        fd = open(path, O_RDONLY);
        if (fd < 0) continue;
        n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n >= 4 && buf[0] == '2' && buf[1] == 'd' && buf[2] == '0' &&
            buf[3] >= '0' && buf[3] <= '5') {
            size_t i;
            for (i = 0; i + 1 < outsz && e->d_name[i]; i++)
                out[i] = e->d_name[i];
            out[i] = 0;
            active = 1;
        }
    }
    closedir(d);
    return active;
}

/* returns non-zero while a USB AA session holds the Wi-Fi offer;
   logs once per state change. */
/* AOA disappears for a few seconds while the phone re-enumerates into
   accessory mode: keep the offer held until it has been gone for 10 s
   continuously, so the phone is not invited to Wi-Fi mid-switch (§126). */
static struct offer_sm offer = {OS_IDLE, 0, 0};

static const char *offer_state_name(enum offer_state s)
{
    static const char *names[] = {"IDLE", "OFFERED", "ACKED",
                                  "JOINED", "SESSION"};
    return s >= OS_IDLE && s <= OS_SESSION ? names[s] : "?";
}
static const char *offer_event_name(enum offer_event e)
{
    static const char *names[] = {"TICK", "SENT", "ACK", "CREDS_REQ",
                                  "JOIN_OK", "JOIN_FAIL", "TCP_UP",
                                  "TCP_DOWN", "USB_BLOCK", "USB_CLEAR"};
    return e >= OE_TICK && e <= OE_USB_CLEAR ? names[e] : "?";
}
/* feed one event; log every transition (rapport ss128) */
static int offer_event(enum offer_event ev)
{
    enum offer_state before = offer.st;
    int send = offer_step(&offer, ev, mono_ms());
    if (offer.st != before)
        LOGF("offer: %s -> %s (%s)\n", offer_state_name(before),
             offer_state_name(offer.st), offer_event_name(ev));
    return send;
}

static int usb_offer_blocked(void) {
    /* ss128b: the phone keeps the same USB devpath while it switches
       MTP <-> AOA (observed gaps 0.3-1.0 s).  Only an empty devpath
       for USB_GATE_EMPTY_MS means a real unplug. */
    static struct usb_gate g = {-1, 0, 0};
    static char port[64];
    static int held = -1;
    char aoa_port[64];
    int aoa = usb_aoa_devpath(aoa_port, sizeof(aoa_port));
    int port_present = 0;
    if (aoa) {
        size_t i;
        for (i = 0; i + 1 < sizeof(port) && aoa_port[i]; i++)
            port[i] = aoa_port[i];
        port[i] = 0;
    } else if (port[0]) {
        const char *root = getenv("AAWIFI_USB_SYSFS");
        if (!root || !*root) root = "/sys/bus/usb/devices";
        char path[512];
        snprintf(path, sizeof(path), "%s/%s/idVendor", root, port);
        int fd = open(path, O_RDONLY);
        if (fd >= 0) { port_present = 1; close(fd); }
    }
    int a = usb_gate_step(&g, aoa, port_present, mono_ms());
    if (!g.have_port)
        port[0] = 0;
    if (a && held != 1) { LOGF("usb-aa active: wifi offer held\n"); held = 1; }
    if (!a && held == 1) { LOGF("usb-aa gone: port empty, offering\n"); held = 0; }
    return a;
}

/* WifiVersionResponse: protobuf field 3 = phone serial.  Publish it
   so the devconn monitor can recognize THIS phone when it enumerates
   on USB (ss132 Wi-Fi -> USB handover).  Idempotent, atomic write. */
static void save_phone_serial(const uint8_t *pl, uint16_t len)
{
    char serial[64];
    if (offer_parse_serial(pl, len, serial, sizeof(serial)))
        return;
    mkdir("/tmp/aawifi-native-probe", 0755);
    int fd = open("/tmp/aawifi-native-probe/phone-serial.tmp",
                  O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        ssize_t wr = write(fd, serial, strlen(serial));
        close(fd);
        if (wr > 0)
            rename("/tmp/aawifi-native-probe/phone-serial.tmp",
                   "/tmp/aawifi-native-probe/phone-serial");
    }
    LOGF("phone serial: %s\n", serial);
}

/* shared per-message reactions, used by the bootstrap loop and by the
   hold loop (in_hold): a phone that got a held offer keeps asking for
   credentials (id=2) or ACKing (id=7) and must still get them, but once
   a TCP session is up on the port nothing start-related is answered, so
   a live session is never disturbed. Returns <0 on send failure. */
static int handle_msg(int fd, uint16_t id, uint8_t *pl, uint16_t len,
                      const char *ip, int port, const char *ssid,
                      const char *key, const char *bssid,
                      int *creds_sent, int in_hold) {
    uint8_t *o;
    if (id == 8) {
        /* WifiPingRequest -> WifiPingResponse(9): echo payload
           verbatim. 10 missed replies => phone declares
           WPP_PING_TIMEOUT and aborts before dialing TCP. */
        if (send_frame(fd, 9, pl, len)) return -1;
        return 0;
    }
    if (id == 7) {
        offer_event(OE_ACK);
        /* phone sent StartResponse(SUCCESS/ACK). Proven cycle
           (NOTES 1112-1127): the HU does NOT send msg7 back -- it
           only delivers credentials via WifiSetupInfo(11). */
        int want = in_hold ? !tcp_session_seen((unsigned)port) : !*creds_sent;
        if (want && !usb_offer_blocked()) {
            if (send_setup(fd, pl, ip, port, ssid, key, bssid)) return -1;
            *creds_sent = 1;
            LOGF("StartResponse ACK -> WifiSetupInfo sent\n");
        }
        return 0;
    }
    if (id == 2) {
        offer_event(OE_CREDS_REQ);
        /* legacy WifiInfoResponse(3): ssid=1,key=2,bssid=3,
           security_mode=4, access_point_type=5 */
        if (in_hold && tcp_session_seen((unsigned)port)) return 0;
        if (usb_offer_blocked()) return 0;
        o = pl;
        efield_str(1, ssid, &o);
        if (!open_ap)
            efield_str(2, key, &o);
        efield_str(3, bssid, &o);
        efield_varint(4, open_ap ? 1 : 8, &o);  /* OPEN : WPA2_PERSONAL */
        efield_varint(5, 1, &o);    /* DYNAMIC (as aa-proxy-rs sends) */
        if (send_frame(fd, 3, pl, o - pl)) return -1;
        *creds_sent = 1;
        LOGF("WifiInfoResponse sent\n");
        return 0;
    }
    if (id == 1) {
        /* phone-initiated start: reply WifiStartResponse(7)
           {ip_address=1, port=2, status=3=SUCCESS(0)} */
        if (in_hold && tcp_session_seen((unsigned)port)) return 0;
        o = pl;
        efield_str(1, ip, &o);
        efield_varint(2, port, &o);
        efield_varint(3, 0, &o);    /* STATUS_SUCCESS */
        if (send_frame(fd, 7, pl, o - pl)) return -1;
        LOGF("phone StartRequest -> StartResponse(SUCCESS)\n");
        return 0;
    }
    if (id == 6) {
        /* WifiConnectStatus {status=1}: 0=success, -7=INVALID_HOST.
           On error, resend StartRequest + SetupInfo (with setup_token)
           so the phone re-caches a valid endpoint. */
        long st = (len > 1 && pl[0] == 0x08) ? (char)pl[1] : -99;
        LOGF("WifiConnectStatus st=%ld\n", st);
        offer_event(st == 0 ? OE_JOIN_OK : OE_JOIN_FAIL);
        if (st != 0 && !usb_offer_blocked()) {
            o = pl;
            efield_str(1, ip, &o);
            efield_varint(2, port, &o);
            if (send_frame(fd, 1, pl, o - pl)) return -1;
            if (send_setup(fd, pl, ip, port, ssid, key, bssid)) return -1;
            LOGF("re-sent StartRequest+SetupInfo\n");
        }
        return 0;
    }
    if (id == 5) {
        save_phone_serial(pl, len);
        return 0;
    }
    LOGF(in_hold ? "hold msg id=%u len=%u\n" : "post-start msg id=%u len=%u\n", id, len);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 7) {
        fprintf(stderr, "usage: %s <pts> <ssid> <key> <bssid> <ip> <port> [-f freq]\n", argv[0]);
        return 2;
    }
    const char *pts = argv[1], *ssid = argv[2], *key = argv[3],
               *ip = argv[5];
    static char bssid_up[18];
    strncpy(bssid_up, argv[4], sizeof(bssid_up) - 1);
    for (char *p = bssid_up; *p; p++)
        if (*p >= 'a' && *p <= 'f') *p -= 32;
    const char *bssid = bssid_up;   /* real impls send uppercase */
    int port = atoi(argv[6]);
    int freq = 2437; /* channel 6 default; 2.4GHz only on WL1271 */
    int nover = 0;
    for (int i = 7; i < argc; i++) {
        if (!strcmp(argv[i], "-f") && i + 1 < argc) freq = atoi(argv[++i]);
        if (!strcmp(argv[i], "-nv")) nover = 1;
        if (!strcmp(argv[i], "-o")) open_ap = 1;
    }

    int fd = open(pts, O_RDWR | O_NOCTTY);
    if (fd < 0) { perror("open pts"); return 3; }
    LOGF("aawppd: opened %s\n", pts);

    uint8_t pl[4096], *o;

    /* 1) WifiVersionRequest (id=4): major=1 minor=6, one channel (MHz).
       Optional: aa-proxy-rs skips it entirely (phone logs
       "WIRELESS_WIFI_VERSION_NOT_REQUESTED") — use -nv to test. */
    if (!nover) {
        /* supported_wifi_channels = repeated int32 MHz at field 3
           (aa-proxy-rs), plus optional second channel varint at field 4.
           Phone rejects a 2.4GHz-only single freq with
           STATUS_NO_SUPPORTED_WIFI_CHANNELS (-8): include the 5GHz band. */
        static const int chans[] = {
            2412, 2417, 2422, 2427, 2432, 2437, 2442, 2447, 2452, 2457,
            2462, 2467, 2472,
            5180, 5200, 5220, 5240, 5745, 5765, 5785, 5805, 5825
        };
        o = pl;
        efield_varint(1, 1, &o);       /* major */
        efield_varint(2, 6, &o);       /* minor */
        for (size_t i = 0; i < sizeof(chans) / sizeof(chans[0]); i++)
            efield_varint(3, chans[i], &o);
        efield_varint(4, freq, &o);    /* MBUX-style AP channel (MHz) */
        if (send_frame(fd, 4, pl, o - pl)) goto fail;

        uint16_t id, len;
        int r = read_frame(fd, &id, pl, &len, 8000);
        if (r) { LOGF("no version response (%d)\n", r); goto fail; }
        if (id == 5)
            save_phone_serial(pl, len);
        else
            LOGF("warn: expected id=5 got %u\n", id);
    }

    /* 1b) wait for the native listener: aawatchd now launches us the
       instant the pts appears, before aap_service has bound 5288. Keep
       the phone engaged (HU ping on timeout, pong on phone ping) and
       only offer the start request once the port is really listening,
       so the first WifiStartRequest/SetupInfo is never ignored. */
    if (!ap_ready() || !ip_local(ip) || !listener_present((unsigned)port)) {
        LOGF("waiting for%s%s%s on %s:%d\n",
             ap_ready() ? "" : " ap-ready",
             ip_local(ip) ? "" : " ip(local)",
             listener_present((unsigned)port) ? "" : " listener",
             ip, port);
        long t0 = mono_ms(), deadline = t0 + 120000;
        while (!ap_ready() || !ip_local(ip) || !listener_present((unsigned)port)) {
            if (mono_ms() >= deadline) {
                LOGF("still not ready after 120s\n");
                goto fail;
            }
            uint16_t id, len;
            int r = read_frame(fd, &id, pl, &len, 1000);
            if (r == -2) {
                o = pl;
                efield_varint(1, (uint64_t)time(NULL) * 1000, &o);
                send_frame(fd, 8, pl, o - pl);
                continue;
            }
            if (r) goto fail;
            if (id == 8) { send_frame(fd, 9, pl, len); continue; }
            LOGF("pre-listener msg id=%u len=%u\n", id, len);
        }
        LOGF("listener ready after %ld s\n", (mono_ms() - t0) / 1000);
    }

    /* 2) WifiStartRequest (id=1) FIRST: ip_address=1, port=2
       (proven field numbering: aa-proxy-rs/openauto, used by real phones).
       The phone ACKs with WifiStartResponse(7) before we send creds.
       Held entirely while a USB AA session is active. */
    int creds_sent = 0;
    if (usb_offer_blocked()) goto hold;
    if (tcp_session_seen((unsigned)port)) {
        LOGF("wifi session active on port %d: offer held\n", port);
        goto hold;
    }
    o = pl;
    efield_str(1, ip, &o);
    efield_varint(2, port, &o);
    if (send_frame(fd, 1, pl, o - pl)) goto fail;
    offer_event(OE_SENT);

    /* 3) react to phone, in the order real implementations use:
         msg 7 = phone ACK'd the start request -> send WifiSetupInfo(11)
         msg 2 = phone asks credentials the legacy way -> WifiInfoResponse(3)
         msg 1 = phone-initiated start -> reply WifiStartResponse(7) SUCCESS
         msg 6 = phone's WifiConnectStatus (log only, keep going)
         msg 8 = ping -> pong */
    for (int tries = 0; tries < 40; tries++) {
        uint16_t id, len;
        int r = read_frame(fd, &id, pl, &len, 1000);
        if (r == -2) {
            /* HU-side keepalive ping (aa-proxy-rs does ~1s during join) */
            o = pl;
            efield_varint(1, (uint64_t)time(NULL) * 1000, &o);
            send_frame(fd, 8, pl, o - pl);
            continue;
        }
        if (r) break;
        if (handle_msg(fd, id, pl, len, ip, port, ssid, key, bssid,
                       &creds_sent, 0)) goto fail;
    }
    if (!creds_sent) {
        send_setup(fd, pl, ip, port, ssid, key, bssid);
        LOGF("WifiSetupInfo sent (fallback)\n");
    }
hold:

    /* stay attached: keep RFCOMM alive for the whole AA session; answer
       pings, log everything, exit only when the phone drops the link.
       While no TCP session exists on the announced port, periodically
       re-offer StartRequest+SetupInfo so the phone retries the dial
       (Gearhead backs off and stops retrying after error 21). */
    LOGF("aawppd: bootstrap finished, holding channel\n");
    int prev_tcp = -1, prev_usb = -1;
    for (;;) {
        uint16_t id, len;
        int r = read_frame(fd, &id, pl, &len, 1000);
        if (r == -2) {
            o = pl;
            efield_varint(1, (uint64_t)time(NULL) * 1000, &o);
            send_frame(fd, 8, pl, o - pl);
        } else if (r) {
            break;                        /* EOF/error: phone dropped */
        } else if (handle_msg(fd, id, pl, len, ip, port, ssid, key,
                              bssid, &creds_sent, 1)) {
            break;
        }
        /* offer state machine (ss128): re-offers are driven by the
           phone's own WPP answers and TCP/USB edges, never by fixed
           intervals. TICK is not fed while IDLE with TCP up, so the
           machine cannot even want an offer during a live session. */
        int tcp = tcp_session_seen(port);
        int ub = usb_offer_blocked();
        if (ub != prev_usb) {
            offer_event(ub ? OE_USB_BLOCK : OE_USB_CLEAR);
            prev_usb = ub;
        }
        if (tcp != prev_tcp) {
            offer_event(tcp ? OE_TCP_UP : OE_TCP_DOWN);
            prev_tcp = tcp;
        }
        int want = (offer.st != OS_IDLE || !tcp) ? offer_event(OE_TICK) : 0;
        if (want && !tcp && !ub) {
            o = pl;
            efield_str(1, ip, &o);
            efield_varint(2, port, &o);
            if (send_frame(fd, 1, pl, o - pl)) break;
            if (send_setup(fd, pl, ip, port, ssid, key, bssid)) break;
            LOGF("re-offered StartRequest+SetupInfo (offer sm)\n");
        }
    }

    LOGF("aawppd: channel closed\n");
    close(fd);
    return 0;
fail:
    LOGF("aawppd: failed\n");
    close(fd);
    return 4;
}
