#!/system/bin/sh
# Magisk "Action" button: opens the Web GUI of the always-on rclone server.

MODPATH=${MODPATH:-/data/adb/modules/rclone}
set -a
. "$MODPATH/env"
set +a
. "$MODPATH/rc.lib.sh"
# The Magisk app runs this in its own mount namespace; a server started here
# must live in the global one or its mounts would be invisible to other apps.
ensure_global_ns "$MODPATH/action.sh" "$@"

echo "Config: $MODPATH/env (defaults), $MODPATH/conf/env (your overrides)"

if ! rc_alive; then
  echo "rclone server is not running, starting it..."
  rcd_start || { cat "$RCLONE_LOG_DIR/rclone-rcd.log" 2>/dev/null; exit 1; }
fi
# Bring back mounts, watcher and sync loop too if they were stopped (rclone-kill-all)
if ! pid_is "$RCLONEAUTO_PID" "automount.service.sh" && [ "$RCLONE_AUTOMOUNT" = "true" ]; then
  echo "Starting mounts and the automount watcher in the background..."
  nohup /vendor/bin/rclone-start </dev/null >>"$(logpath service.log)" 2>&1 &
fi

URL=$(rc_login_url)
echo "rclone server running (PID $(cat "$RCLONE_RCD_PID" 2>/dev/null))."
echo "Open: $URL"
# The URL carries the login, so the browser opens already signed in
am start --user 0 -a android.intent.action.VIEW -d "$URL" >/dev/null 2>&1 || true
echo
echo "Switches (run with su -c):"
echo "  rclone-switch                  list remotes, on/off, mounted"
echo "  rclone-switch <remote> on|off  mount/unmount one remote, remembered across reboots"
echo "  rclone-logs on|off             log files on/off"
