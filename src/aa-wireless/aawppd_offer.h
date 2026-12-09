#ifndef AAWPPD_OFFER_H
#define AAWPPD_OFFER_H

/* Pure offer state machine for the WPP WifiStartRequest/SetupInfo offer
   loop (rapport §128): reacts to phone WPP events instead of fixed
   timing guesses. No I/O; unit-testable on the host.
   Returns 1 when an offer (StartRequest+SetupInfo) must be sent now.
   TCP-established gating stays in the caller (tcp_session_seen). */

enum offer_state {
    OS_IDLE,     /* nothing offered yet / ready to offer on next tick */
    OS_OFFERED,  /* offer sent, waiting for the phone to answer */
    OS_ACKED,    /* phone answered (id=7 StartRequest or id=2 creds req) */
    OS_JOINED,   /* WifiConnectStatus st=0: phone is joining the AP */
    OS_SESSION   /* ESTABLISHED TCP on the AA port: session live */
};

enum offer_event {
    OE_TICK,       /* periodic (~1 s) hold-loop tick */
    OE_SENT,       /* an offer was just sent by other means (bootstrap) */
    OE_ACK,        /* id=7: phone ACKed the offer */
    OE_CREDS_REQ,  /* id=2: phone requests Wi-Fi credentials */
    OE_JOIN_OK,    /* id=6 st=0: join succeeded */
    OE_JOIN_FAIL,  /* id=6 st!=0: join failed */
    OE_TCP_UP,     /* ESTABLISHED TCP edge on the announced port */
    OE_TCP_DOWN,   /* last ESTABLISHED TCP gone */
    OE_USB_BLOCK,  /* USB AA (AOA) became active: never offer */
    OE_USB_CLEAR   /* USB AA gone: free to offer */
};

struct offer_sm {
    enum offer_state st;
    long since_ms;  /* mono_ms() of the last state entry / resend */
    int blocked;    /* USB AA active: no sends, TICKs ignored */
};

#ifndef OFFER_NO_ANSWER_MS
#define OFFER_NO_ANSWER_MS  15000L  /* OFFERED, phone silent -> resend */
#endif
#ifndef OFFER_JOIN_SAFETY_MS
#define OFFER_JOIN_SAFETY_MS 60000L /* ACKED, never joined -> resend */
#endif
#ifndef OFFER_TCP_SAFETY_MS
#define OFFER_TCP_SAFETY_MS  60000L /* JOINED, TCP never came -> resend */
#endif

static int offer_step(struct offer_sm *sm, enum offer_event ev, long now_ms)
{
    if (ev == OE_USB_BLOCK) {
        sm->st = OS_IDLE;
        sm->since_ms = now_ms;
        sm->blocked = 1;
        return 0;
    }
    if (ev == OE_USB_CLEAR) {
        sm->st = OS_IDLE;
        sm->since_ms = now_ms;
        sm->blocked = 0;
        return 0;
    }
    if (sm->blocked)
        return 0;
    if (ev == OE_SENT) {
        sm->st = OS_OFFERED;
        sm->since_ms = now_ms;
        return 0;
    }
    switch (sm->st) {
    case OS_IDLE:
        if (ev == OE_TICK) {
            sm->st = OS_OFFERED;
            sm->since_ms = now_ms;
            return 1;
        }
        break;
    case OS_OFFERED:
        if (ev == OE_ACK || ev == OE_CREDS_REQ) {
            sm->st = OS_ACKED;
            sm->since_ms = now_ms;
            return 0;
        }
        if (ev == OE_JOIN_OK) {
            sm->st = OS_JOINED;
            sm->since_ms = now_ms;
            return 0;
        }
        if (ev == OE_JOIN_FAIL ||
            (ev == OE_TICK && now_ms - sm->since_ms >= OFFER_NO_ANSWER_MS)) {
            sm->since_ms = now_ms;
            return 1;
        }
        break;
    case OS_ACKED:
        if (ev == OE_JOIN_OK) {
            sm->st = OS_JOINED;
            sm->since_ms = now_ms;
            return 0;
        }
        if (ev == OE_JOIN_FAIL) {
            sm->st = OS_OFFERED;
            sm->since_ms = now_ms;
            return 1;
        }
        if (ev == OE_TICK && now_ms - sm->since_ms >= OFFER_JOIN_SAFETY_MS) {
            sm->st = OS_OFFERED;
            sm->since_ms = now_ms;
            return 1;
        }
        break;
    case OS_JOINED:
        if (ev == OE_TCP_UP) {
            sm->st = OS_SESSION;
            sm->since_ms = now_ms;
            return 0;
        }
        if (ev == OE_TICK && now_ms - sm->since_ms >= OFFER_TCP_SAFETY_MS) {
            sm->st = OS_OFFERED;
            sm->since_ms = now_ms;
            return 1;
        }
        break;
    case OS_SESSION:
        if (ev == OE_TCP_DOWN) {
            sm->st = OS_IDLE;
            sm->since_ms = now_ms;
        }
        break;
    }
    return 0;
}


/* USB-AA offer gate (rapport ss128b): instead of a fixed absence
   debounce, watch the USB port the AOA device enumerates on.  Held
   while (a) an AOA device is present, (b) the watched devpath still
   exists with an idVendor file (any device on that port: the phone
   re-enumerates MTP->AOA on the same 1-1.x within ~1 s), or (c) the
   devpath went empty less than USB_GATE_EMPTY_MS ago.  Only (b) and
   (c) both false means a real unplug -> forget the port, unblocked. */

#ifndef USB_GATE_EMPTY_MS
#define USB_GATE_EMPTY_MS 3000L
#endif

struct usb_gate {
    long gone_ms;   /* mono_ms when the watched port went empty */
    int have_port;  /* an AOA devpath is being watched */
    int blocked;
};

/* aoa = an AOA device currently seen; port_present = the watched
   devpath directory still contains an idVendor file.  The caller owns
   the devpath string; the gate only tracks blocked/forget decisions. */
static int usb_gate_step(struct usb_gate *g, int aoa, int port_present,
                         long now_ms)
{
    if (aoa) {
        g->have_port = 1;
        g->gone_ms = -1;
        g->blocked = 1;
        return 1;
    }
    if (!g->have_port) {           /* never enumerated as AOA */
        g->blocked = 0;
        return 0;
    }
    if (port_present) {            /* still a device on that port */
        g->gone_ms = -1;
        g->blocked = 1;
        return 1;
    }
    if (g->gone_ms < 0)
        g->gone_ms = now_ms;
    if (now_ms - g->gone_ms < USB_GATE_EMPTY_MS) {
        g->blocked = 1;
        return 1;
    }
    g->have_port = 0;              /* real unplug: forget the port */
    g->blocked = 0;
    return 0;
}


/* WifiVersionResponse (id=5) serial extraction (rapport ss132):
   protobuf field 3, length-delimited string.  Bounds-checked; returns
   0 and a NUL-terminated printable serial (<=63 chars) or -1. */
static int offer_parse_serial(const unsigned char *pl, unsigned int len,
                              char *out, unsigned int outsz)
{
    unsigned int i = 0;
    while (i < len) {
        unsigned int tag = pl[i++];
        unsigned int field = tag >> 3, wire = tag & 7;
        if (field == 3 && wire == 2) {
            unsigned long l = 0;
            int sh = 0;
            for (;;) {
                if (i >= len || sh > 28)
                    return -1;
                unsigned char b = pl[i++];
                l |= (unsigned long)(b & 0x7f) << sh;
                if (!(b & 0x80))
                    break;
                sh += 7;
            }
            if (l == 0 || l > 63 || l >= (unsigned long)outsz ||
                i + l > len)
                return -1;
            unsigned int k;
            for (k = 0; k < l; k++) {
                unsigned char c = pl[i + k];
                if (c < 0x20 || c > 0x7e)
                    return -1;
                out[k] = (char)c;
            }
            out[l] = 0;
            return 0;
        }
        if (wire == 0) {
            while (i < len && (pl[i++] & 0x80))
                ;
        } else if (wire == 2) {
            unsigned long l = 0;
            int sh = 0;
            for (;;) {
                if (i >= len || sh > 28)
                    return -1;
                unsigned char b = pl[i++];
                l |= (unsigned long)(b & 0x7f) << sh;
                if (!(b & 0x80))
                    break;
                sh += 7;
            }
            if (i + l > len)
                return -1;
            i += (unsigned int)l;
        } else if (wire == 5) {
            i += 4;
        } else if (wire == 1) {
            i += 8;
        } else {
            return -1;
        }
        if (i > len)
            return -1;
    }
    return -1;
}

#endif
