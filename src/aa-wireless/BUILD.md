# Building the AA-wireless binaries

Target: Mazda Connect CMU, ARMv7, glibc 2.11 (74.00.324A). All builds use the
`arm-linux-gnueabihf` cross toolchain (the project uses the one on a Debian
ARM host; any Linux arm-linux-gnueabihf-gcc of the same version works).

## libaawifi-chain.so  (expected md5: 7a5c5c0422590d416d04ceee2cb647de)

Prerequisite: `libpatch-blmjciaapa.so` — third-party oem-aa-mod binary (AGPL,
see `USB_tout-en-un/LICENSES/NOTICE.txt`); a copy ships in
`USB_tout-en-un/aio/12-aa-wireless/payload/`. Place it next to the sources.

    sh build_chain.sh        # produces libaawifi-listener-chain.so

which runs:

    arm-linux-gnueabihf-gcc -std=c11 -Wall -Wextra -Werror -O2 \
      -march=armv7-a -mfloat-abi=softfp -fPIC -fvisibility=hidden \
      -fno-stack-protector -ffreestanding -nostdlib -shared \
      -Wl,-z,noexecstack \
      -DAA_SSID=\"Mazda Connect\" -DAA_CHANNEL=6 \
      -DAA_ENABLE_FILE=\"/data_persist/aawifi/enable\" \
      -Wl,-soname,libaawifi-listener-probe.so \
      -Wl,--no-as-needed -Wl,-rpath,/data_persist/aawifi \
      libaawifi_listener_probe.c libpatch-blmjciaapa.so \
      -o libaawifi-listener-chain.so

The AP passphrase/BSSID are deliberately NOT build-time constants: they are
generated per unit at install time (see module 12 `install.sh`).

## aawppd  (expected md5: 82a93b2bd06602895da96d3b2538c877)

    arm-linux-gnueabihf-gcc -O2 -s -static aawppd.c -o aawppd

Static is mandatory — the CMU has no matching dynamic loader path for a
dynamically linked tool.

## captivefix  (expected md5: a56a3c077b402f731744036792a2e95c)

    arm-linux-gnueabihf-gcc -O2 -static captivefix.c -o captivefix

## Host unit tests (optional, native gcc)

    gcc -std=c11 -Wall -Wextra -Werror -O2 test_native_start_worker.c -o test_native_start_worker
    gcc -std=c11 -Wall -Wextra -Werror -O2 test_native_start_info.c -o test_native_start_info
