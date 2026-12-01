#!/system/bin/sh
# Runs at boot: starts the server, mounts every remote, starts the watcher and sync loop.

L() {
  log -t Magisk "[rclone] $1"
}

L "service script started"

[ -z "${MODPATH}" ] && MODPATH="${0%/*}"
L "load env: $MODPATH/env"
set -a
. "$MODPATH/env"
set +a
. "$MODPATH/rc.lib.sh"

set_status() {
  # Replace any existing status prefix (emoji up to 8 bytes + "| ") with $1
  sed -E -i "s/^description=(.{1,8}[|] )?/description=$1/" "$RCLONEPROP"
}
set_status ""

# PID files survive a reboot but the PIDs don't (and may be reused): drop them.
# Mediascan locks live on tmpfs too, but a killed scan's lock survives until reboot.
rm -f "$RCLONE_RCD_PID" "$RCLONEAUTO_PID" "$RCLONESYNC_PID"
rm -rf "$RCLONE_RUN_DIR"/mediascan-*.lock

COUNT=0
until [ "$(getprop sys.boot_completed)" = "1" ] || [ "$COUNT" -ge 120 ]; do
  COUNT=$((COUNT + 1))
  sleep 5
done
# Internal storage is only readable after the first unlock. Wait up to 30 min for it;
# if it takes longer, the watcher adds the /sdcard folders once it's there.
COUNT=0
until [ -d /data/media/0/Android ] || [ "$COUNT" -ge 180 ]; do
  COUNT=$((COUNT + 1))
  sleep 10
done
if [ "$COUNT" -ge 180 ]; then
  L "internal storage not ready after 30 min; mounts start anyway, /sdcard folders added later."
else
  L "system is ready after ${COUNT} checks. Starting the mounting process."
fi

L "starting rclone server, mounts and automount watcher"
/vendor/bin/rclone-start >>"$(logpath service.log)" 2>&1
RC=$?
if [ "$RC" -eq 100 ]; then
  L "rclone server failed to start, see $RCLONE_LOG_DIR/rclone-rcd.log"
  set_status "❌| "
elif [ ! -f "$RCLONE_CONFIG" ]; then
  L "no config at $RCLONE_CONFIG yet; automount will pick it up once remotes are added."
  set_status "⚙️| "
elif [ "$RC" -eq 0 ] && [ "$COUNT" -lt 180 ]; then
  L "all remotes mounted successfully."
  set_status "🚀| "
elif [ "$RC" -eq 0 ]; then
  L "all remotes mounted; internal storage was not ready, the watcher will add /sdcard folders."
  set_status "⚠️| "
else
  L "$RC remote(s) failed to mount."
  set_status "⚠️| "
fi

L "service script finished!"
