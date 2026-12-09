#ifndef AAWIFI_NATIVE_START_INFO_H
#define AAWIFI_NATIVE_START_INFO_H

#include <stddef.h>

struct AawifiDeviceInfo {
    unsigned int type;
    char name[64];
    char serial[64];
    unsigned short vendor;
    unsigned short product;
};

struct AawifiStartInfo {
    unsigned char header[0x14];
    struct AawifiDeviceInfo device;
    unsigned char options[0x94];
};

_Static_assert(sizeof(unsigned int) == 4, "Requires 32-bit unsigned int");
_Static_assert(sizeof(struct AawifiDeviceInfo) == 0x88, "Wrong DeviceInfo size");
_Static_assert(sizeof(struct AawifiStartInfo) == 0x130, "Wrong StartInfo size");
_Static_assert(offsetof(struct AawifiStartInfo, device) == 0x14, "Wrong DeviceInfo offset");
_Static_assert(offsetof(struct AawifiStartInfo, device.name) == 0x18, "Wrong name offset");
_Static_assert(offsetof(struct AawifiStartInfo, device.serial) == 0x58, "Wrong serial offset");

static inline int aawifi_identity_length(const char *text)
{
    if (!text || !*text)
        return -1;
    for (int i = 0; i < 64; i++)
        if (!text[i])
            return i;
    return -1;
}

static inline void aawifi_start_store32(unsigned char *bytes, unsigned int value)
{
    for (unsigned int i = 0; i < 4; i++)
        bytes[i] = (unsigned char)(value >> (8 * i));
}

static inline int aawifi_make_wifi_start(struct AawifiStartInfo *out, const char *name, const char *serial)
{
    int name_length = aawifi_identity_length(name);
    int serial_length = aawifi_identity_length(serial);
    if (!out || name_length < 0 || serial_length < 0)
        return -1;
    struct AawifiStartInfo value = {0};
    value.device.type = 2;
    for (int i = 0; i <= name_length; i++)
        value.device.name[i] = name[i];
    for (int i = 0; i <= serial_length; i++)
        value.device.serial[i] = serial[i];
    unsigned char *bytes = (unsigned char *)&value;
    static const unsigned int flags[] = {0xd8, 0xe4, 0xec, 0xf8, 0x114, 0x120};
    for (unsigned int i = 0; i < sizeof(flags) / sizeof(flags[0]); i++)
        bytes[flags[i]] = 1;
    aawifi_start_store32(bytes + 0xdc, 15);
    aawifi_start_store32(bytes + 0xe0, 1);
    aawifi_start_store32(bytes + 0xf0, 15);
    aawifi_start_store32(bytes + 0xf4, 1);
    aawifi_start_store32(bytes + 0x118, 16);
    aawifi_start_store32(bytes + 0x11c, 1);
    *out = value;
    return 0;
}

#endif
