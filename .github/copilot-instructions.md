# Copilot Instructions for rclone-magisk

## Repository Overview

This repository builds a Magisk module that integrates Rclone with FUSE support into Android. The module enables automatic mounting of remote storage as local directories during system boot and runtime. This build is **arm64 only**.

## Technology Stack

- **Primary Languages**: Shell/Bash scripting
- **Build System**: Meson + Ninja (for libfuse3)
- **Target Platform**: Android (Magisk module, arm64-v8a)
- **Dependencies**:
  - Rclone (downloaded from beta.rclone.org testbuilds, version in `rclone.version`)
  - FUSE 3.18.3 (libfuse, built from source with patches)
  - Android NDK (r27c or compatible)
  - Python (for meson)

## Repository Structure

```
.
├── .github/
│   └── workflows/          # CI/CD workflows
├── build.sh                # Main build script for creating the Magisk module zip
├── patch.sh                # Applies patches to libfuse
├── rclone.version          # Bundled rclone version (e.g. v1.76.0)
├── scripts/
│   ├── build-libfuse3.sh   # Cross-compiles libfuse3 for Android
│   └── download-rclone.sh  # Downloads the rclone binary
├── patch-libfuse3/         # Patches for libfuse3 compatibility
├── magisk-rclone/          # Magisk module template
│   ├── module.prop         # Module metadata (module version, e.g. v1.8)
│   ├── service.sh          # Boot-time service: starts server, mounts, watcher, sync
│   ├── automount.service.sh # Watcher: keeps remotes mounted, remounts dead mounts
│   ├── sync.service.sh     # Background sync/copy loop (every 3 min)
│   ├── action.sh           # Magisk Action button: opens the Web GUI
│   ├── customize.sh        # Install-time: arm64 check, perms, config carry-over
│   ├── rc.lib.sh           # Shared helpers (server, mounts, switches, logging)
│   ├── env                 # Default environment / rclone flags (override in conf/env)
│   └── system/vendor/bin/  # User-facing rclone wrapper scripts
└── libfuse/                # Git submodule for FUSE library
```

## Build Process

### Supported Architectures
- `arm64-v8a` (aarch64) only — `customize.sh` aborts on other architectures

### Build Steps

1. **Patch libfuse**: Run `./patch.sh` to apply Android compatibility patches
2. **Build**: Run `./build.sh arm64-v8a [TAG_NAME]`
   - Downloads the rclone binary for the version in `rclone.version`
   - Cross-compiles libfuse3 using Android NDK
   - Creates the Magisk module ZIP package (`rclone-magisk_arm64-v8a.zip`)
   - Generates `update-arm64-v8a.json` for Magisk OTA updates

### Build Environment Requirements
- Android NDK r27c (set via `ANDROID_NDK_HOME`)
- Python with meson and ninja installed
- Standard Unix tools: wget, curl, zip, patch

## Key Files and Their Purpose

### Version Management
- `magisk-rclone/module.prop`: Module `version` (e.g. v1.8) and `versionCode` (numeric, monotonically increasing). This is the *module* version, not the rclone version.
- `rclone.version`: Bundled rclone version (e.g. v1.76.0). The daily update checker opens a PR against this file and bumps `versionCode`.

### Scripts in Module (`magisk-rclone/system/vendor/bin/`)
- `rclone-config`: Opens the rclone configuration interface
- `rclone-web`: Prints the Web GUI login link (starts the server if needed)
- `rclone-start`: Starts the server, mounts every remote, starts watcher + sync loop
- `rclone-mount`: Mounts one remote at `/mnt/rclone-<remote>` + `/sdcard/<remote>`
- `rclone-switch`: Turns auto-mount on/off per remote (persisted in `conf/env`)
- `rclone-sync`: One-off sync; the background loop reads `conf/sync` / `conf/copy`
- `rclone-kill-all`: Stops watcher, sync loop, all mounts and the server
- `rclone-logs`: Turns module log files on/off
- `rclone-mediascan`: Adds a mounted remote to Android's media index

### Configuration Files (Runtime, in `/data/adb/modules/rclone/conf/`)
- `rclone.conf`: Main rclone configuration
- `env`: User overrides for the defaults in the module's `env`
- `sync`: Sync job definitions (one per line)
- `copy`: Copy job definitions (one per line)
- `.rc_credentials`: Auto-generated Web GUI login (unless `RCLONE_RC_USER` / `RCLONE_RC_PASS` are set in `conf/env`)

## CI/CD Workflows

### build-android.yml
- Triggers on: Push to main, tags, and PRs
- Builds arm64-v8a only
- Uploads artifacts
- On a module-version change on main (or a tag): creates a GitHub release with the ZIP and update.json

### check-rclone-update.yml
- Runs daily at 10:00 UTC
- Checks for new rclone releases via GitHub API
- Automatically creates a PR updating `rclone.version` and incrementing `versionCode` if newer version found

### check-libfuse-update.yml
- Runs monthly on the 1st at 10:00 UTC
- Checks for new libfuse releases via GitHub API
- Opens a tracking issue when a newer release exists; changes no code (libfuse upgrades need the patches in `patch-libfuse3/` re-ported by hand)

## Coding Conventions

### Shell Scripts
- Use `set -e` for error handling in build scripts
- Use proper quoting for variables (e.g. `"$VARIABLE"`)
- Chinese comments are acceptable (project has bilingual documentation)
- Logging in module scripts: Use `log -t Magisk "[rclone] message"`

### Build Scripts
- Validate architecture parameters before proceeding
- Use descriptive error messages in both English and Chinese when appropriate
- Clean up temporary files after build

### Version Updates
- When updating the bundled rclone version:
  - Update `rclone.version`
  - Increment `versionCode=` in `magisk-rclone/module.prop` (must be monotonically increasing integer)
  - Leave the module `version=` unchanged unless the module itself changed
- When changing the module itself, bump `version=` and `versionCode=` in `module.prop`

## Testing Guidelines

### Manual Testing Requirements
- After version updates, verify:
  - Build completes successfully for arm64-v8a
  - Generated ZIP is a valid Magisk module
  - `update-arm64-v8a.json` is well-formed JSON
  - Rclone binary downloads succeed from beta.rclone.org

### Module Testing (Manual, requires Android device)
- Install module via Magisk Manager
- Verify boot-time mounting works
- Test wrapper scripts (rclone-config, rclone-web, rclone-switch, etc.)
- Check log output via `logcat -s Magisk:*`

## Important Notes

1. **Submodule Management**: The `libfuse` directory is a git submodule. Always initialize with `git submodule update --init`

2. **Architecture Mapping**:
   - Magisk uses: `arm64-v8a`
   - Rclone URLs use: `armv8a`
   - NDK uses: `aarch64-linux-android`
   - Ensure mappings are consistent in scripts

3. **NDK Cross-Compilation**: The build uses meson cross-files for Android. API level 28 (Android 9) is the default target.

4. **FUSE Patches**: Do not modify libfuse directly. All changes should be patch files in `patch-libfuse3/`

5. **Automated PRs**: The update checker workflow creates PRs automatically. Review these carefully before merging.

6. **Binary Downloads**: Rclone binaries come from `beta.rclone.org` testbuilds, not official releases. This provides Android-21 compatible binaries.

7. **Binaries are not committed**: `rclone` and `fusermount3` are downloaded / built by CI. Never commit them under `magisk-rclone/system/vendor/bin/`.

## External Resources

- [Rclone Documentation](https://rclone.org/)
- [FUSE for Android](https://github.com/libfuse/libfuse)
- [Magisk Module Documentation](https://topjohnwu.github.io/Magisk/)
- [Android NDK Documentation](https://developer.android.com/ndk)

## Security Considerations

- Do not commit secrets or credentials (note: `conf/.rc_credentials` is runtime-generated on device, never in the repo)
- Be cautious with automated PR merges from update checker
- Validate download URLs before using (prevent supply chain attacks)
- Test new rclone versions for security vulnerabilities before release
