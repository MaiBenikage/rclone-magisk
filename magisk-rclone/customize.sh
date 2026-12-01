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
