#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "native_start_info.h"

static void expect_invalid(struct AawifiStartInfo *value, const char *name, const char *serial)
{
    struct AawifiStartInfo before = *value;
    assert(aawifi_make_wifi_start(value, name, serial) == -1);
    assert(memcmp(value, &before, sizeof(before)) == 0);
}

int main(int argc, char **argv)
{
    const char *name = "CMU local diagnostic peer";
    const char *serial = "aawifi-local-diagnostic";
    struct AawifiStartInfo value;
    memset(&value, 0xa5, sizeof(value));
    assert(aawifi_make_wifi_start(&value, name, serial) == 0);
    assert(value.device.type == 2);
    assert(strcmp(value.device.name, name) == 0);
    assert(strcmp(value.device.serial, serial) == 0);
    assert(value.device.vendor == 0 && value.device.product == 0);
    struct AawifiStartInfo expected = value;
    assert(aawifi_make_wifi_start(&value, value.device.name, value.device.serial) == 0);
    assert(memcmp(&value, &expected, sizeof(value)) == 0);
    expect_invalid(&value, NULL, serial);
    expect_invalid(&value, name, NULL);
    expect_invalid(&value, "", serial);
    expect_invalid(&value, name, "");
    assert(aawifi_make_wifi_start(NULL, name, serial) == -1);
    char limit[64];
    memset(limit, 'A', sizeof(limit));
    expect_invalid(&value, limit, serial);
    expect_invalid(&value, name, limit);
    limit[63] = 0;
    assert(aawifi_make_wifi_start(&value, limit, limit) == 0);
    assert(value.device.name[63] == 0 && value.device.serial[63] == 0);
    assert(strlen(value.device.name) == 63 && strlen(value.device.serial) == 63);
    assert(aawifi_make_wifi_start(&value, name, serial) == 0);
    if (argc == 2 && strcmp(argv[1], "--emit") == 0) {
        const unsigned char *bytes = (const unsigned char *)&value;
        printf("STARTINFO=");
        for (size_t i = 0; i < sizeof(value); i++)
            printf("%02x", bytes[i]);
        putchar('\n');
    } else {
        assert(argc == 1);
        puts("PASS native StartInfo contract and identity boundaries");
    }
    return 0;
}
