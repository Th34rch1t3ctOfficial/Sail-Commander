#!/bin/sh
# Builds the plugin with shared folders (SMB), needs only a C compiler
set -e
cd "$(dirname "$0")"
CC=${CC:-gcc}
OBJ=$(mktemp -d)
trap 'rm -rf "$OBJ"' EXIT
HAVE="-DHAVE_ARPA_INET_H -DHAVE_FCNTL_H -DHAVE_INTTYPES_H -DHAVE_NETDB_H -DHAVE_NETINET_IN_H
 -DHAVE_NETINET_TCP_H -DHAVE_POLL_H -DHAVE_SOCKADDR_STORAGE -DHAVE_LINGER -DHAVE_STDINT_H -DHAVE_STDIO_H
 -DHAVE_STDLIB_H -DHAVE_STRINGS_H -DHAVE_STRING_H -DHAVE_SYS_IOCTL_H -DHAVE_SYS_POLL_H
 -DHAVE_SYS_SOCKET_H -DHAVE_SYS_STAT_H -DHAVE_SYS_TYPES_H -DHAVE_SYS_UIO_H -DHAVE_SYS_TIME_H
 -DHAVE_SYS_UNISTD_H -DHAVE_SYS_ERRNO_H -DHAVE_TIME_H -DHAVE_UNISTD_H -DHAVE_ERRNO_H -DHAVE_DEV_URANDOM -DSTDC_HEADERS"
for FILE in libsmb2/lib/*.c; do
  $CC -O2 -fPIC -fvisibility=hidden -w -D_U_= $HAVE -Ilibsmb2/include -Ilibsmb2/include/smb2 -Ilibsmb2/lib \
      -c "$FILE" -o "$OBJ/$(basename "$FILE" .c).o"
done
$CC -O2 -fPIC -fvisibility=hidden -Wall -Ilibsmb2/include -I../../../sdk -c src/shares.c -o "$OBJ/plugin.o"
$CC -shared -s -o shares.wfx "$OBJ"/*.o -lpthread
