#!/system/bin/sh
# Runs during installation (sourced by Magisk's installer).

if [ "$ARCH" != "arm64" ]; then
  abort "! This build contains arm64 binaries only (device: $ARCH)"
fi

ui_print "- Setting permissions"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm_recursive "$MODPATH/system/vendor/bin" 0 2000 0755 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/sync.service.sh" 0 0 0755
set_perm "$MODPATH/automount.service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755

RCLONEPROP="$MODPATH/module.prop"
OLD_CONF="/data/adb/modules/rclone/conf"

# v1.8 kept the VFS cache inside the module dir, which Magisk deletes on update.
# Move it out so files not yet uploaded survive (same filesystem: instant).
NEW_CACHE=/data/adb/rclone-cache
if [ -d /data/adb/modules/rclone/cache ] && [ ! -e "$NEW_CACHE" ]; then
  ui_print "- Moving VFS cache to $NEW_CACHE"
  mv /data/adb/modules/rclone/cache "$NEW_CACHE" && chmod 700 "$NEW_CACHE"
fi

if [ -d "$OLD_CONF" ]; then
  ui_print "- Existing config found, carrying it over: $OLD_CONF"
  cp -a "$OLD_CONF" "$MODPATH/"
  sed -E -i 's/^description=(.{1,8}[|] )?/description=✅| /' "$RCLONEPROP"
else
  ui_print "- No config yet. Configure it with:"
  ui_print "    su -c rclone-config      (command line)"
  ui_print "    or tap Action in Magisk  (Web GUI)"
  sed -E -i 's/^description=(.{1,8}[|] )?/description=⚙️| /' "$RCLONEPROP"
fi
