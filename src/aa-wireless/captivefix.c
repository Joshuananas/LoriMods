/* captivefix.c - Android network-validation responder for the CMU AP.
 * 1) UDP DNS :53 : answers every A query with 192.168.53.1
 * 2) TCP HTTP :80 : answers 204 No Content (generate_204 probe)
 * Makes Android mark the AP network "validated" so AA proceeds to TCP.
 * Static ARM build. Usage: captivefix <ip>  (e.g. 192.168.53.1) */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <netinet/in.h>
#include <fcntl.h>
#include <sys/types.h>

static void die(const char *m) { perror(m); exit(1); }

/* Build a minimal DNS response: copy query, set flags, append answer. */
static int dns_reply(const unsigned char *q, int qlen, unsigned char *r,
                     unsigned long a_ip) {
    if (qlen < 12) return 0;
    memcpy(r, q, qlen);
    r[2] = 0x81; r[3] = 0x80;                    /* standard response, no err */
    r[4] = 0;    r[5] = 1;                       /* qdcount = 1 */
    r[6] = 0;    r[7] = 1;                       /* ancount = 1 */
    r[8] = 0;    r[9] = 0; r[10] = 0; r[11] = 0; /* ns/ar = 0 */
    unsigned char *a = r + qlen;
    *a++ = 0xC0; *a++ = 0x0C;                    /* name -> offset 12 */
    *a++ = 0; *a++ = 1;                          /* TYPE A */
    *a++ = 0; *a++ = 1;                          /* CLASS IN */
    *a++ = 0; *a++ = 0; *a++ = 0; *a++ = 60;     /* TTL 60 */
    *a++ = 0; *a++ = 4;                          /* RDLENGTH */
    memcpy(a, &a_ip, 4); a += 4;
    return a - r;
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s <ap-ip>\n", argv[0]); return 1; }
    struct in_addr apip;
    if (inet_pton(AF_INET, argv[1], &apip) != 1) return 1;
    signal(SIGPIPE, SIG_IGN);          /* client may RST before send() */

    int dns = socket(AF_INET, SOCK_DGRAM, 0);
    int http = socket(AF_INET, SOCK_STREAM, 0);
    if (dns < 0 || http < 0) die("socket");
    int one = 1;
    setsockopt(dns, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    setsockopt(http, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in sa = {0};
    sa.sin_family = AF_INET; sa.sin_port = htons(53); sa.sin_addr = apip;
    if (bind(dns, (void*)&sa, sizeof sa) < 0) die("bind53");
    sa.sin_port = htons(80);
    if (bind(http, (void*)&sa, sizeof sa) < 0) die("bind80");
    if (listen(http, 8) < 0) die("listen");
    fcntl(http, F_SETFL, fcntl(http, F_GETFL, 0) | O_NONBLOCK);

    const char *r204 = "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n";
    unsigned char q[2048], r[2200];
    for (;;) {
        fd_set rs; FD_ZERO(&rs); FD_SET(dns, &rs); FD_SET(http, &rs);
        if (select(http + 1, &rs, NULL, NULL, NULL) < 0) {
            if (errno == EINTR) continue;
            die("select");
        }
        if (FD_ISSET(dns, &rs)) {
            struct sockaddr_in c; socklen_t cl = sizeof c;
            int n = recvfrom(dns, q, sizeof q, 0, (void*)&c, &cl);
            if (n > 0) {
                int rl = dns_reply(q, n, r, apip.s_addr);
                if (rl) sendto(dns, r, rl, 0, (void*)&c, cl);
            }
        }
        if (FD_ISSET(http, &rs)) {
            int c = accept(http, NULL, NULL);
            if (c < 0) continue;   /* conn vanished between select and accept */
            char b[2048];
            (void)recv(c, b, sizeof b, MSG_DONTWAIT);
            send(c, r204, strlen(r204), MSG_NOSIGNAL);
            close(c);
        }
    }
}
