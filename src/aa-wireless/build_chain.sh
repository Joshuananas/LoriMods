F="-std=c11 -Wall -Wextra -Werror -O2"
D="-march=armv7-a -mfloat-abi=softfp -fPIC -fvisibility=hidden -fno-stack-protector -ffreestanding -nostdlib -shared -Wl,-z,noexecstack"
arm-linux-gnueabihf-gcc $F $D "-DAA_SSID=\"Mazda Connect\"" -DAA_CHANNEL=6 "-DAA_ENABLE_FILE=\"/data_persist/aawifi/enable\"" -Wl,-soname,libaawifi-listener-probe.so -Wl,--no-as-needed -Wl,-rpath,/data_persist/aawifi libaawifi_listener_probe.c libpatch-blmjciaapa.so -o libaawifi-listener-chain.so && md5sum libaawifi-listener-chain.so
