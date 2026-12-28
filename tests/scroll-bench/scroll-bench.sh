#!/bin/sh
# SPDX-FileCopyrightText: 2026 The Atoll authors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Measures how smoothly the contact list scrolls, with 500 invented contacts.
#
#   scroll-bench.sh [PROGRAM [ARGUMENTS...]]     default: gnome-contacts
#
# Run it in the session of the phone, with the screen on. The app opens, scrolls
# by itself and closes again. It is stopped after a minute (SCROLL_BENCH_SECONDS),
# and what was measured until then is printed. An app with a list of its own, as
# the Priel demo, needs no contacts:
#
#   SCROLL_BENCH_NO_SEED=1 scroll-bench.sh priel-demo --app contacts
#
# The probe beside this script is loaded into the app as it is installed:
#
#   gcc -O2 -shared -fPIC -Wl,-z,lazy $(pkg-config --cflags gtk4) scroll-probe.c \
#     -o scroll-probe-$(uname -m).so -ldl -lm
#
# It has a D-Bus, an address book and settings of its own in a throw-away folder
# that is deleted at the end. The contacts of the person are neither read nor
# changed, and only numbers are printed.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
probe=${SCROLL_PROBE_LIB:-$here/scroll-probe-$(uname -m).so}
[ -r "$probe" ] || { echo "Missing: $probe" >&2; exit 1; }
[ $# -gt 0 ] || set -- gnome-contacts
command -v "$1" > /dev/null || { echo "Not found: $1" >&2; exit 1; }
command -v dbus-run-session > /dev/null || { echo "Needs dbus-run-session (dbus-daemon)" >&2; exit 1; }

# The socket of the compositor, before the runtime folder changes
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  case $WAYLAND_DISPLAY in
    /*) ;;
    *) WAYLAND_DISPLAY=$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY; export WAYLAND_DISPLAY ;;
  esac
fi

dir=$(mktemp -d "${TMPDIR:-/tmp}/scroll-bench.XXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP
mkdir -p "$dir/data" "$dir/config/glib-2.0/settings" "$dir/cache" "$dir/state" "$dir/home"
mkdir -m 700 "$dir/run"
cat > "$dir/config/glib-2.0/settings/keyfile" <<'K'
[org/gnome/Contacts]
did-initial-setup=true
window-width=360
window-height=780
K

export SCROLL_PROBE_DIR="$dir" HOME="$dir/home" XDG_DATA_HOME="$dir/data" XDG_CONFIG_HOME="$dir/config" \
  XDG_CACHE_HOME="$dir/cache" XDG_STATE_HOME="$dir/state" XDG_RUNTIME_DIR="$dir/run" \
  GSETTINGS_BACKEND=keyfile GDK_DEBUG=no-portals GTK_USE_PORTAL=0 PROBE="$probe"
unset DBUS_SESSION_BUS_ADDRESS DBUS_STARTER_ADDRESS DBUS_STARTER_BUS_TYPE

status=0
timeout -k 5 "${SCROLL_BENCH_SECONDS:-60}" dbus-run-session -- sh -c '
  if [ -z "${SCROLL_BENCH_NO_SEED:-}" ]; then
    SCROLL_PROBE=seed LD_PRELOAD=$PROBE "$1" 2> "$SCROLL_PROBE_DIR/log" || { cat "$SCROLL_PROBE_DIR/log" >&2; exit 1; }
  fi
  SCROLL_PROBE=scroll LD_PRELOAD=$PROBE "$@" 2> "$SCROLL_PROBE_DIR/log" || { tail -5 "$SCROLL_PROBE_DIR/log" >&2; exit 1; }
' sh "$@" || status=$?
[ $status = 0 ] || echo "FAILED ($status)" >&2
exit $status
