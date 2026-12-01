# Rclone Magisk Module

This Magisk module integrates Rclone with FUSE support into Android, allowing you to manage remote storage mounts seamlessly. It includes scripts for managing Rclone services and automating tasks during boot and runtime.

本 Magisk 模块将 Rclone（支持 FUSE）集成到 Android，实现远程存储的无缝挂载与自动化管理。包含服务脚本，可在开机和运行时自动管理 Rclone 任务。

> Forked from the layout of [NewFuture/rclone-fuse3-magisk](https://github.com/NewFuture/rclone-fuse3-magisk), with this fork's own module scripts. This build is **arm64 only**.
> 结构仿照 [NewFuture/rclone-fuse3-magisk](https://github.com/NewFuture/rclone-fuse3-magisk)，模块脚本为本仓库自有版本。本模块仅支持 **arm64**。

## Features / 功能

- **FUSE Integration**: Mount remote storage as local directories using Rclone with FUSE. (通过 Rclone + FUSE 挂载远程存储为本地目录)
- **Automated Boot Mounts**: Automatically mount configured remotes during system boot, and keep them mounted with a watcher. (系统启动时自动挂载配置的远程存储，并由守护进程持续维护)
- **Web GUI Management**: Start and manage the Rclone Web GUI. (一键启动 Rclone Web GUI，网页管理)
- **Customizable Configuration**: Easily configure Rclone options via environment variables. (通过环境变量灵活配置 Rclone 选项)
- **Rclone Sync / Copy**: Sync and copy jobs run every 3 minutes from config files. (同步 / 复制任务每 3 分钟按配置文件执行)
- **Per-remote switch**: Turn auto-mount on/off per remote, remembered across reboots. (按远程单独开关自动挂载，重启后保持)
- **Media scan (opt-in)**: Add `/sdcard/<remote>` to Android's media index so Gallery / Google Photos see it. (可选：把挂载目录加入媒体库，相册可见)
- Click the action button to open the Web GUI for configuration
  - 点击 Action 打开 Web GUI 网页配置
- Automatically mount all configured remotes at boot
  - 开机自动挂载所有配置
- Configuration directory:
  - 配置文件夹:
    - `/data/adb/modules/rclone/conf/rclone.conf` - Main config (use `rclone-config` to edit)
      - 配置文件 (可使用 rclone-config 配置)
    - `/data/adb/modules/rclone/conf/env` - Custom environment variables and flags
      - 自定义参数和 Flag
    - `/data/adb/modules/rclone/conf/sync` - Sync jobs config file
      - 同步任务配置文件
    - `/data/adb/modules/rclone/conf/copy` - Copy jobs config file
      - 复制任务配置文件
    - `/data/adb/modules/rclone/conf/.rc_credentials` - Auto-generated Web GUI login (unless `RCLONE_RC_USER` / `RCLONE_RC_PASS` are set in `conf/env`)
      - 自动生成的 Web GUI 账号密码（除非在 `conf/env` 中设置了固定账号密码）

## Mounts / 挂载位置

Each remote is mounted at `/mnt/rclone-<remote>` and exposed at `/sdcard/<remote>`. The automount watcher (every 60 s by default, `RCLONE_AUTOMOUNT_INTERVAL`) remounts dead mounts, mounts remotes added later in the Web GUI, and unmounts remotes removed from the config or switched off.

每个远程挂载到 `/mnt/rclone-<远程名>`，并映射到 `/sdcard/<远程名>`。自动挂载守护进程（默认每 60 秒，`RCLONE_AUTOMOUNT_INTERVAL`）会重挂失效的挂载、挂载后加的远程，并卸载已删除或已关闭的远程。

## Scripts / 脚本

All commands run as root, e.g. `su -c rclone-switch`. 以下命令均需 root，例如 `su -c rclone-switch`。

### `rclone-config`

Opens the Rclone configuration interface. 打开 Rclone 配置界面。

```
rclone-config
```

### `rclone-web`

Prints the Web GUI login link (starting the rclone server if it isn't running). 打印 Web GUI 登录链接（服务器未运行时先启动）。

```
rclone-web
```

### `rclone-start`

Starts the rclone server, mounts every remote, and starts the automount watcher and sync loop. Safe to run repeatedly. 启动 rclone 服务器、挂载全部远程，并启动自动挂载守护和同步循环，可重复执行。

```
rclone-start
```

### `rclone-mount`

Mounts one remote. 挂载单个远程。

```
rclone-mount <remote> [extra mount/mount rc params]
```

### `rclone-switch`

Turn auto-mounting of one remote (or all) on or off. The choice is saved in `conf/env` (`RCLONE_DISABLED`) and survives reboots. 开关某个（或全部）远程的自动挂载，记录在 `conf/env` 中，重启后保持。

```
rclone-switch                  # list remotes, on/off, mounted
rclone-switch <remote> on|off
rclone-switch all on|off
```

### `rclone-sync`

Runs a one-off Rclone sync. 执行一次同步。

```
rclone-sync <source> <dest> [options]
```

Sync/copy jobs for the background loop live in `conf/sync` and `conf/copy`, one job per line: `<remote>:<remote_path> <local_path> [options]`. Lines starting with `#` are comments; quote paths containing spaces.

后台循环的同步 / 复制任务写在 `conf/sync` 与 `conf/copy`，每行一个任务：`<远程名>:<远程路径> <本地路径> [可选参数]`。`#` 开头为注释，含空格的路径用英文双引号包裹。

### `rclone-logs`

Turn the module's log files on or off (saved in `conf/env` as `RCLONE_LOGS`, takes effect within a minute). 开关模块日志文件（存入 `conf/env` 的 `RCLONE_LOGS`，一分钟内生效）。

```
rclone-logs          # show current setting
rclone-logs on|off
```

### `rclone-mediascan`

Adds `/sdcard/<remote>` to Android's media index. With no arguments, scans every remote listed in `RCLONE_MEDIA_SCAN`. 把挂载目录加入媒体库；无参数时扫描 `RCLONE_MEDIA_SCAN` 中的全部远程。

```
rclone-mediascan [remote ...]
```

### `rclone-kill-all`

Stops the automount watcher, sync loop, all mounts and the rclone server. Bring it back with `rclone-start`. 停止守护进程、同步循环、全部挂载和服务器，用 `rclone-start` 恢复。

```
rclone-kill-all
```

## Build / 构建

The repo does not commit the `rclone` / `fusermount3` binaries. CI downloads rclone and builds libfuse3, then packages the module zip.

仓库不提交 `rclone` / `fusermount3` 二进制文件，由 CI 下载 rclone、编译 libfuse3 后打包模块 zip。

```
./build.sh arm64-v8a [tag]
```

- Bundled rclone version: `rclone.version` (currently v1.76.0)
- Module version: `magisk-rclone/module.prop` (`version` / `versionCode`, currently v1.8.1 / 49)
- `fusermount3` is built from the `libfuse` submodule (`fuse-3.18.x` branch, 3.18.3) with `patch.sh` applied (Android port of the reference repo's patches)
- Output: `rclone-magisk_arm64-v8a.zip` and `update-arm64-v8a.json` (Magisk update channel)

## Automated Updates / 自动更新

A daily workflow checks for new Rclone releases and creates a pull request updating `rclone.version` (and bumping `versionCode`). Pushing a `version` / `versionCode` change to `main` builds the module and creates a GitHub Release; Magisk picks it up via `updateJson`.

每日自动检查 Rclone 新版本并创建更新 PR（更新 `rclone.version` 并递增 `versionCode`）。推送到 `main` 的版本变化会构建模块并创建 GitHub Release，Magisk 通过 `updateJson` 获取更新。

A monthly workflow checks for new libfuse releases and opens a tracking issue when one is available. It changes no code: libfuse upgrades need the patches in `patch-libfuse3/` re-ported by hand, so they are done deliberately, not automatically.

每月检查一次 libfuse 新版本，有新版时开一个跟踪 issue，不改任何代码：libfuse 升级需要手工重写 `patch-libfuse3/` 里的补丁，所以只提醒、不自动改。

## Contributing / 贡献

Contributions are welcome! Please ensure that your changes are well-documented and tested.
欢迎贡献！请确保你的更改有良好文档和测试。

## License / 许可证

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
本项目采用 MIT License，详见 [LICENSE](LICENSE)。
