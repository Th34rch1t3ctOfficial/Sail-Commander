#!/bin/bash

# Builds the libraries used by the plugins, Sailfish OS does not have them:
#   7z.so            - 7-Zip, for the plugin sevenzip
#   libssh2.so.1     - for SFTP and SCP in the plugin ftp
#   liblua5.1.so.0   - for the plugins which are scripts
#
# Usage: install/sailfish/libraries.sh <work directory> <output directory> [library...]

set -e

WORK=$1
OUT=$2
shift 2
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}
CC=${CC:-gcc}

SEVENZIP_URL=${SEVENZIP_URL:-https://downloads.sourceforge.net/project/sevenzip/7-Zip/26.01/7z2601-src.tar.xz}
SEVENZIP_SHA=b2389e0e930b2f9a348cf0fe7d9870a46482a8ec044ee0bdf42e2136db31c3d6
LIBSSH2_URL=${LIBSSH2_URL:-https://www.libssh2.org/download/libssh2-1.11.1.tar.gz}
LIBSSH2_SHA=d9ec76cbe34db98eec3539fe2c899d26b0c837cb3eb466a56b0f109cabf658f7
LUA_URL=${LUA_URL:-https://www.lua.org/ftp/lua-5.1.5.tar.gz}
LUA_SHA=2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333

mkdir -p "$WORK" "$OUT"

# The same archives, when the first address does not work
LIBSSH2_MIRROR=http://archive.ubuntu.com/ubuntu/pool/main/libs/libssh2/libssh2_1.11.1.orig.tar.gz
LUA_MIRROR=http://archive.ubuntu.com/ubuntu/pool/universe/l/lua5.1/lua5.1_5.1.5.orig.tar.gz

# Downloads and unpacks a source: name, address, checksum, another address
download()
{
  if [ ! -d "$WORK/$1" ]; then
    curl -sSL --fail --retry 3 -o "$WORK/$1.archive" "$2" ||
      curl -sSL --fail --retry 3 -o "$WORK/$1.archive" "$4"
    echo "$3  $WORK/$1.archive" | sha256sum -c -
    mkdir -p "$WORK/$1.new"
    tar -xf "$WORK/$1.archive" -C "$WORK/$1.new"
    mv "$WORK/$1.new" "$WORK/$1"
  fi
}

build_sevenzip()
{
  [ -f "$OUT/7z.so" ] && return
  echo "*** Building 7-Zip"
  download 7zip "$SEVENZIP_URL" $SEVENZIP_SHA "$SEVENZIP_URL"
  # Warnings are not errors, the compiler can be older or newer
  make -C "$WORK/7zip/CPP/7zip/Bundles/Format7zF" -j"$JOBS" -f makefile.gcc \
       CFLAGS_WARN_WALL=-Wall > "$WORK/7zip.log" 2>&1 || { tail -30 "$WORK/7zip.log"; return 1; }
  cp "$WORK/7zip/CPP/7zip/Bundles/Format7zF/_o/7z.so" "$OUT/"
  cat "$WORK/7zip/DOC/License.txt" "$WORK/7zip/DOC/unRarLicense.txt" > "$OUT/license-7zip.txt"
}

build_libssh2()
{
  [ -f "$OUT/libssh2.so.1" ] && return
  echo "*** Building libssh2"
  download libssh2 "$LIBSSH2_URL" $LIBSSH2_SHA $LIBSSH2_MIRROR
  # When the system has another version of OpenSSL, the copy is used
  $CC -shared -fPIC -O2 -w -o "$OUT/libssh2.so.1" "$WORK"/libssh2/*/src/*.c \
      -I"$(echo "$WORK"/libssh2/*/include)" -DLIBSSH2_OPENSSL \
      -DHAVE_UNISTD_H -DHAVE_INTTYPES_H -DHAVE_SYS_SELECT_H -DHAVE_SYS_UIO_H \
      -DHAVE_SYS_SOCKET_H -DHAVE_SYS_IOCTL_H -DHAVE_SYS_TIME_H -DHAVE_SYS_UN_H \
      -DHAVE_ARPA_INET_H -DHAVE_NETINET_IN_H -DHAVE_GETTIMEOFDAY -DHAVE_STRTOLL \
      -DHAVE_SNPRINTF -DHAVE_EXPLICIT_BZERO -DHAVE_POLL -DHAVE_SELECT -DHAVE_O_NONBLOCK \
      -Wl,-soname,libssh2.so.1 -Wl,-z,relro -Wl,-z,defs \
      '-Wl,-rpath,/usr/lib64:/usr/lib:$ORIGIN/compat' -lcrypto
  strip "$OUT/libssh2.so.1"
  cp "$WORK"/libssh2/*/COPYING "$OUT/license-libssh2.txt"

  # The version of OpenSSL which libssh2 was built with
  mkdir -p "$OUT/compat"
  CRYPTO=$($CC -print-file-name=libcrypto.so)
  CRYPTO=$(readlink -f "$CRYPTO")
  SONAME=$(readelf -d "$CRYPTO" | sed -n 's/.*(SONAME).*\[\(.*\)\].*/\1/p')
  cp "$CRYPTO" "$OUT/compat/$SONAME"
  cp "$(readlink -f "$(dirname "$CRYPTO")/$(echo "$SONAME" | sed s/crypto/ssl/)")" \
     "$OUT/compat/$(echo "$SONAME" | sed s/crypto/ssl/)"
}

build_lua()
{
  [ -f "$OUT/liblua5.1.so.0" ] && return
  echo "*** Building Lua"
  download lua "$LUA_URL" $LUA_SHA $LUA_MIRROR
  SOURCES=$(ls "$WORK"/lua/*/src/*.c | grep -v -E '/(lua|luac|print)\.c$')
  $CC -shared -fPIC -O2 -w -DLUA_USE_POSIX -DLUA_USE_DLOPEN -o "$OUT/liblua5.1.so.0" $SOURCES \
      -Wl,-soname,liblua5.1.so.0 -Wl,-z,relro -Wl,-z,defs -lm -ldl
  strip "$OUT/liblua5.1.so.0"
  cp "$WORK"/lua/*/COPYRIGHT "$OUT/license-lua.txt"
}

for LIBRARY in ${@:-sevenzip libssh2 lua}; do
  build_$LIBRARY
done
