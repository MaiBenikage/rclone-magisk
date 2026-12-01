#!/system/bin/sh
# Runs when the module is removed in Magisk: drop the VFS cache kept outside the module dir.
# (A custom RCLONE_CACHE_DIR from conf/env is left alone.)
rm -rf /data/adb/rclone-cache
