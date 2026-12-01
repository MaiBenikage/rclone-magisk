#!/bin/bash
# Build the Magisk module zip (arm64-v8a only).
# Usage: ./build.sh [arm64-v8a] [TAG_NAME]
#   TAG_NAME defaults to the module version (v1.8) when not given.
# Reads the bundled rclone version from rclone.version and the module
# version / versionCode from magisk-rclone/module.prop.
# Layout follows NewFuture/rclone-fuse3-magisk, adapted for this fork:
# this module is arm64-only and versions the *module* (v1.8) separately
# from the bundled rclone (rclone.version).
set -e

ABI=${1:-arm64-v8a}
TAG_NAME=${TAG_NAME:-$2}

if [ "$ABI" != "arm64-v8a" ]; then
  echo "! This module contains arm64 binaries only (requested: $ABI)" >&2
  exit 1
fi

RCLONE_VERSION=$(cat rclone.version)
MODULE_VERSION=$(grep -oP '^version=\Kv.*' magisk-rclone/module.prop)
VERSION_CODE=$(grep -oP '^versionCode=\K.*' magisk-rclone/module.prop)
TAG_NAME=${TAG_NAME:-$MODULE_VERSION}

# Copy the module tree and prepare the build directory
rm -rf "rclone-magisk_$ABI"
cp -r magisk-rclone "rclone-magisk_$ABI"

./scripts/download-rclone.sh "$ABI" "$RCLONE_VERSION" "rclone-magisk_$ABI/system/vendor/bin/rclone"

./scripts/build-libfuse3.sh "$ABI"
cp libfuse/build/util/fusermount3 "rclone-magisk_$ABI/system/vendor/bin/"
chmod +x "rclone-magisk_$ABI/system/vendor/bin/"*

# updateJson points at the update file published with the release
UPDATE_JSON_URL="https://github.com/MaiBenikage/rclone-magisk/releases/latest/download/update-$ABI.json"
sed -i "s|^updateJson=.*|updateJson=$UPDATE_JSON_URL|" "rclone-magisk_$ABI/module.prop"

# Generate the Magisk update.json for this ABI
cat <<EOF > "update-$ABI.json"
{
  "version": "$MODULE_VERSION",
  "versionCode": $VERSION_CODE,
  "zipUrl": "https://github.com/MaiBenikage/rclone-magisk/releases/download/$TAG_NAME/rclone-magisk_$ABI.zip",
  "changelog": "https://github.com/MaiBenikage/rclone-magisk/releases/tag/$TAG_NAME"
}
EOF

echo "Generated update.json: update-$ABI.json (module $MODULE_VERSION, rclone $RCLONE_VERSION)"

# Package the ZIP (META-INF installer is generated, not committed)
cd "rclone-magisk_$ABI"
mkdir -p META-INF/com/google/android
echo "#MAGISK" > META-INF/com/google/android/updater-script
wget -q https://raw.githubusercontent.com/topjohnwu/Magisk/refs/heads/master/scripts/module_installer.sh -O META-INF/com/google/android/update-binary
chmod +x META-INF/com/google/android/update-binary

ZIP_NAME="rclone-magisk_$ABI.zip"
zip -r9 "../$ZIP_NAME" .
cd ..

echo "Packaged: $ZIP_NAME"
