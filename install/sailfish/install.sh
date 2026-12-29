#!/bin/bash

# Installs Sail Commander built by build.sh into the given root directory.
#
# Usage: install/sailfish/install.sh <root directory> <library directory>
# Example: install/sailfish/install.sh /tmp/root /usr/lib64

set -e

DC_ROOT=$1
DC_LIBDIR=${2:-/usr/lib}

if [ -z "$DC_ROOT" ]; then
  echo "Usage: $0 <root directory> [library directory]" >&2
  exit 1
fi

DC_APP_DIR=$DC_LIBDIR/sailcommander
DC_INSTALL_DIR=$DC_ROOT$DC_APP_DIR

install -d "$DC_INSTALL_DIR"

# Program and its data, the same layout as the portable version
# but the configuration is stored in the user home directory
install -m 644 doublecmd.help pinyin.tbl "$DC_INSTALL_DIR/"
if [ -f doublecmd.zdli ]; then
  install -m 644 doublecmd.zdli "$DC_INSTALL_DIR/"
fi
cp -a libQt5Pas.so* "$DC_INSTALL_DIR/"
cp -r default language highlighters "$DC_INSTALL_DIR/"

install -d "$DC_INSTALL_DIR/pixmaps"
cp -r pixmaps/dctheme pixmaps/mainicon "$DC_INSTALL_DIR/pixmaps/"
# The icon cache is used only when it is newer than the theme directory,
# otherwise all the icons are searched at every start, which is slow
touch "$DC_INSTALL_DIR/pixmaps/dctheme/icon-theme.cache"

install -d "$DC_INSTALL_DIR/doc"
install -m 644 doc/*.txt "$DC_INSTALL_DIR/doc/"
# Pages of the help
cp -r doc/en doc/mobile "$DC_INSTALL_DIR/doc/"

# Plugins which have been built
for PLUGIN in wcx/base64/base64.wcx wcx/cpio/cpio.wcx wcx/deb/deb.wcx \
              wcx/rpm/rpm.wcx wcx/zip/zip.wcx wcx/sevenzip/sevenzip.wcx \
              wcx/torrent/torrent.wcx wdx/audioinfo/audioinfo.wdx \
              wdx/deb_wdx/deb_wdx.wdx wdx/rpm_wdx/rpm_wdx.wdx wdx/textline/textline.wdx \
              wfx/ftp/ftp.wfx wfx/shares/shares.wfx; do
  if [ -f "plugins/$PLUGIN" ]; then
    install -d "$DC_INSTALL_DIR/plugins/$(dirname $PLUGIN)"
    install -m 644 "plugins/$PLUGIN" "$DC_INSTALL_DIR/plugins/$PLUGIN"
    if [ -d "plugins/$(dirname $PLUGIN)/language" ]; then
      cp -r "plugins/$(dirname $PLUGIN)/language" "$DC_INSTALL_DIR/plugins/$(dirname $PLUGIN)/"
    fi
    if [ -f "plugins/${PLUGIN%.w?x}.lng" ]; then
      install -m 644 "plugins/${PLUGIN%.w?x}.lng" "$DC_INSTALL_DIR/plugins/$(dirname $PLUGIN)/"
    fi
  fi
done

# Libraries of the plugins (see libraries.sh)
LIBRARIES=${TOOLCHAIN:-install/sailfish/toolchain}/libraries
if [ -f "$LIBRARIES/7z.so" ]; then
  install -d "$DC_INSTALL_DIR/plugins/wcx/sevenzip"
  install -m 755 "$LIBRARIES/7z.so" "$DC_INSTALL_DIR/plugins/wcx/sevenzip/"
fi
if [ -f "$LIBRARIES/libssh2.so.1" ]; then
  install -m 755 "$LIBRARIES/libssh2.so.1" "$DC_INSTALL_DIR/"
  # Used only when the system has another version
  install -d "$DC_INSTALL_DIR/compat"
  install -m 755 "$LIBRARIES"/compat/* "$DC_INSTALL_DIR/compat/"
fi
if [ -f "$LIBRARIES/liblua5.1.so.0" ]; then
  install -m 755 "$LIBRARIES/liblua5.1.so.0" "$DC_INSTALL_DIR/"
  install -d "$DC_INSTALL_DIR/plugins/wdx/scripts"
  install -m 644 plugins/wdx/scripts/descriptionwdx.lua "$DC_INSTALL_DIR/plugins/wdx/scripts/"
fi
if ls "$LIBRARIES"/license-*.txt >/dev/null 2>&1; then
  install -m 644 "$LIBRARIES"/license-*.txt "$DC_INSTALL_DIR/doc/"
fi
echo "Libraries:" $(cd "$DC_INSTALL_DIR" && find . -name '*.so*')
echo "Plugins:" $(cd "$DC_INSTALL_DIR/plugins" && find . -name '*.w?x')
echo "Pages of the help:" $(find "$DC_INSTALL_DIR/doc" -name '*.html' | wc -l)

# The launcher is directly the program, the home screen would not recognize
# its window if it was started by a script (see src/platform/usailfishstart.pas)
install -d "$DC_ROOT/usr/bin"
install -m 755 doublecmd "$DC_ROOT/usr/bin/sailcommander"

# Asks for the PIN when files of the system are changed
install -d "$DC_ROOT/usr/share/polkit-1/actions"
install -m 644 install/sailfish/sailcommander.policy "$DC_ROOT/usr/share/polkit-1/actions/org.sailcommander.root.policy"

# Desktop entry and icons
install -d "$DC_ROOT/usr/share/applications"
install -m 644 install/sailfish/sailcommander.desktop "$DC_ROOT/usr/share/applications/"
for ICON in install/sailfish/icons/*.png; do
  SIZE=$(basename "$ICON" .png)
  install -d "$DC_ROOT/usr/share/icons/hicolor/${SIZE}x${SIZE}/apps"
  install -m 644 "$ICON" "$DC_ROOT/usr/share/icons/hicolor/${SIZE}x${SIZE}/apps/sailcommander.png"
done
