#!/bin/sh

# Sail Commander launcher

APPDIR=@APPDIR@

# The Qt binding library is shipped together with the application
export LD_LIBRARY_PATH=$APPDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}

# Sailfish OS compositor is a Wayland compositor
# which draws the window decorations by itself
export QT_QPA_PLATFORM=${QT_QPA_PLATFORM:-wayland}
export QT_WAYLAND_DISABLE_WINDOWDECORATION=${QT_WAYLAND_DISABLE_WINDOWDECORATION:-1}

# The home screen compares the command of the launcher with the command of the
# running program, so the program gets the name of this launcher
run()
{
  if (exec -a test true) 2>/dev/null; then
    exec -a /usr/bin/sailcommander "$APPDIR/doublecmd" "$@"
  fi
  exec "$APPDIR/doublecmd" "$@"
}

# Without a terminal the output has nowhere to go, it is written to a log
# file which is useful when something goes wrong (the previous one is kept)
if [ ! -t 1 ]; then
  LOGDIR="${XDG_CACHE_HOME:-$HOME/.cache}/sailcommander"
  mkdir -p "$LOGDIR"
  [ -f "$LOGDIR/sailcommander.log" ] && mv -f "$LOGDIR/sailcommander.log" "$LOGDIR/sailcommander.old.log"
  run "$@" > "$LOGDIR/sailcommander.log" 2>&1
fi

run "$@"
