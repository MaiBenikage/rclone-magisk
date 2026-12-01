# Shared helpers for the module's scripts. Source after env.
RCLONE_BIN=${RCLONE_BIN:-/vendor/bin/rclone}
RC_CRED_FILE="$RCLONE_CONFIG_DIR/.rc_credentials"
# Volatile state (locks) lives on tmpfs so a reboot always clears it
RCLONE_RUN_DIR=${RCLONE_RUN_DIR:-/dev/rclone-run}
mkdir -p "$RCLONE_RUN_DIR" 2>/dev/null

# Take a mkdir lock under $RCLONE_RUN_DIR, waiting up to $2 seconds (default 10).
# A lock left by a dead process is broken after the wait. Best effort: returns
# 1 if the lock could not be taken, callers still proceed (writes stay atomic).
take_lock() {
  _tl_dir="$RCLONE_RUN_DIR/$1"; _tl_wait=0; _tl_max=${2:-10}
  until mkdir "$_tl_dir" 2>/dev/null; do
    sleep 1; _tl_wait=$((_tl_wait + 1))
    [ "$_tl_wait" -ge "$_tl_max" ] && { rmdir "$_tl_dir" 2>/dev/null; mkdir "$_tl_dir" 2>/dev/null && return 0; return 1; }
  done
  return 0
}
release_lock() { rmdir "$RCLONE_RUN_DIR/$1" 2>/dev/null; }

GUI_ADDR=${RCLONE_RC_ADDR:-127.0.0.1:5572}
case "$GUI_ADDR" in :*) GUI_ADDR="127.0.0.1$GUI_ADDR" ;; esac
API_ADDR=${RCLONE_API_ADDR:-127.0.0.1:5573}
case "$API_ADDR" in :*) API_ADDR="127.0.0.1$API_ADDR" ;; esac

# Mounts and binds must be made in the global mount namespace, or only the
# calling app (Magisk app, Termux...) would see them. Re-exec there if needed.
# Usage: ensure_global_ns /abs/path/to/script "$@"
ensure_global_ns() {
  if [ "$(id -u)" != 0 ]; then
    echo "Needs root: run it as  su -c $(basename "$1")" >&2; exit 1
  fi
  [ -n "$RCLONE_NS_OK" ] && return 0
  export RCLONE_NS_OK=1
  [ "$(readlink /proc/self/ns/mnt)" = "$(readlink /proc/1/ns/mnt)" ] && return 0
  if command -v nsenter >/dev/null 2>&1; then
    exec nsenter -t 1 -m -- /system/bin/sh "$@"
  fi
  echo "Warning: not in the global mount namespace and nsenter is missing;" >&2
  echo "         run with 'su -mm -c ...' so other apps can see the mounts." >&2
}

need_root() {
  [ "$(id -u)" = 0 ] && return 0
  echo "Needs root: run it as  su -c $(basename "$0")" >&2; exit 1
}

# True if $1 holds a PID whose command line contains $2
pid_is() {
  [ -f "$1" ] || return 1
  _p=$(cat "$1" 2>/dev/null)
  [ -n "$_p" ] && [ -r "/proc/$_p/cmdline" ] && tr '\0' ' ' <"/proc/$_p/cmdline" | grep -q "$2"
}

# Remote names from rclone.conf. Prints one per line; fails if they can't be read
# (callers must not treat a failure as "no remotes").
list_remotes() {
  [ -f "$RCLONE_CONFIG" ] || return 0
  if head -c 64 "$RCLONE_CONFIG" | grep -q "RCLONE_ENCRYPT"; then
    # Encrypted: needs RCLONE_CONFIG_PASS in conf/env. Check rclone's own exit code
    _out=$("$RCLONE_BIN" --config "$RCLONE_CONFIG" listremotes </dev/null) || return 1
    printf '%s\n' "$_out" | sed -n 's/:$//p'
    return 0
  fi
  # Plain config: read section headers directly (no 88 MB process spawn every minute)
  sed -n 's/\r$//; s/^[[:space:]]*\[\(.*\)\][[:space:]]*$/\1/p' "$RCLONE_CONFIG"
}

# Run "$@" niced, and ioniced too when the device has ionice
run_nice() {
  if command -v ionice >/dev/null 2>&1; then
    nice -n 19 ionice -c3 "$@"
  else
    nice -n 19 "$@"
  fi
}

rc_load_creds() {
  if [ -n "$RCLONE_RC_USER" ] && [ -n "$RCLONE_RC_PASS" ]; then
    RC_USER=$RCLONE_RC_USER; RC_PASS=$RCLONE_RC_PASS; return 0
  fi
  [ -f "$RC_CRED_FILE" ] && . "$RC_CRED_FILE"
  if [ -z "$RC_USER" ] || [ -z "$RC_PASS" ]; then
    # Serialize first-boot generation: two callers must not write different passwords
    take_lock rc-creds.lock 10
    # Another caller may have written the file while we waited; re-read it
    [ -f "$RC_CRED_FILE" ] && . "$RC_CRED_FILE"
    if [ -z "$RC_USER" ] || [ -z "$RC_PASS" ]; then
      RC_USER=admin
      RC_PASS=$(head -c 30 /dev/urandom | base64 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c 20)
      [ ${#RC_PASS} -lt 12 ] && RC_PASS=$(tr -d '-' </proc/sys/kernel/random/uuid)
      mkdir -p "$RCLONE_CONFIG_DIR"
      # Atomic write (temp + rename) so a concurrent reader never sees a half file
      ( umask 077; printf 'RC_USER=%s\nRC_PASS=%s\n' "$RC_USER" "$RC_PASS" >"$RC_CRED_FILE.tmp.$$" ) \
        && mv "$RC_CRED_FILE.tmp.$$" "$RC_CRED_FILE"
      rm -f "$RC_CRED_FILE.tmp.$$"
    fi
    release_lock rc-creds.lock
  fi
}

# RC_TIMEOUT: how long a call may wait for its answer. mount/mount only answers
# once the mount is up, which can take longer than 30s on a slow remote.
rc_call() {
  "$RCLONE_BIN" rc --contimeout 10s --timeout "${RC_TIMEOUT:-30s}" --url "http://$API_ADDR/" --user "$RC_USER" --pass "$RC_PASS" "$@" </dev/null
}

rc_alive() { rc_call core/pid >/dev/null 2>&1; }

# URL-encode $1 (ASCII; a hand-set password may hold URL-special characters)
url_encode() {
  _ue_in=$1; _ue_out=""; _ue_i=1
  while [ "$_ue_i" -le "${#_ue_in}" ]; do
    _ue_c=$(printf '%s' "$_ue_in" | cut -c "$_ue_i")
    case "$_ue_c" in
      [A-Za-z0-9._~-]) _ue_out="$_ue_out$_ue_c" ;;
      *) _ue_out="$_ue_out$(printf '%%%02X' "'$_ue_c")" ;;
    esac
    _ue_i=$((_ue_i + 1))
  done
  printf '%s' "$_ue_out"
}

rc_login_url() {
  echo "http://$GUI_ADDR/login?user=$(url_encode "$RC_USER")&pass=$(url_encode "$RC_PASS")&url=http%3A%2F%2F$(echo "$API_ADDR" | sed 's/:/%3A/')%2F"
}

# Record the server's PID (via the API) when it is already running, so
# kill-all and hung-server recovery can find it even if we didn't start it.
record_rcd_pid() {
  _rec_pid=$(rc_call core/pid 2>/dev/null | sed -n 's/.*"pid": *\([0-9]*\).*/\1/p')
  [ -n "$_rec_pid" ] && echo "$_rec_pid" >"$RCLONE_RCD_PID"
}

# Start the server unless it already answers. Only one caller starts it at a time.
rcd_start() {
  rc_load_creds
  rc_alive && { record_rcd_pid; return 0; }
  _lock="$RCLONE_RUN_DIR/rcd.lock"
  _w=0
  until mkdir "$_lock" 2>/dev/null; do          # someone else is starting it
    sleep 1; _w=$((_w + 1))
    rc_alive && { record_rcd_pid; return 0; }
    [ "$_w" -ge 40 ] && { rmdir "$_lock" 2>/dev/null; break; }
  done
  rc_alive && { record_rcd_pid; rmdir "$_lock"; return 0; }
  # A server process that exists but doesn't answer is hung: replace it
  if pid_is "$RCLONE_RCD_PID" "rclone.* gui "; then
    kill "$(cat "$RCLONE_RCD_PID")" 2>/dev/null; sleep 2
    kill -9 "$(cat "$RCLONE_RCD_PID")" 2>/dev/null
  fi
  _log=$(logpath rclone-rcd.log)
  if [ "$_log" != /dev/null ]; then
    # Keep the previous run's log (it holds the reason a crashed server died)
    [ -s "$_log" ] && mv -f "$_log" "$_log.old"
    : >"$_log"; chmod 600 "$_log"
  fi
  (
    unset RCLONE_RC RCLONE_RC_ADDR RCLONE_RC_NO_AUTH RCLONE_RC_HTPASSWD \
          RCLONE_RC_WEB_GUI_UPDATE RCLONE_RC_WEB_GUI_NO_OPEN_BROWSER \
          RCLONE_RC_USER RCLONE_RC_PASS
    export HOME="$RCLONE_CONFIG_DIR" XDG_CACHE_HOME="$RCLONE_LOG_DIR/.cache"
    mkdir -p "$HOME" "$XDG_CACHE_HOME"
    exec nohup "$RCLONE_BIN" --config "$RCLONE_CONFIG" gui \
      --addr "$GUI_ADDR" --api-addr "$API_ADDR" --no-open-browser \
      --user "$RC_USER" --pass "$RC_PASS" </dev/null >>"$_log" 2>&1
  ) &
  _pid=$!
  _i=0
  while [ "$_i" -lt 30 ]; do
    if rc_alive; then
      echo "$_pid" >"$RCLONE_RCD_PID"; rmdir "$_lock"; return 0
    fi
    kill -0 "$_pid" 2>/dev/null || break
    sleep 1; _i=$((_i + 1))
  done
  rmdir "$_lock"
  rc_alive && { record_rcd_pid; return 0; }
  echo "rclone server failed to start, see $_log" >&2
  return 1
}

# Keep a log file under ~2 MB (works on files other processes append to)
trim_log() {
  [ -f "$1" ] || return 0
  [ "$(wc -c <"$1")" -gt 2097152 ] || return 0
  tail -c 524288 "$1" >"$1.tmp" && cat "$1.tmp" >"$1"; rm -f "$1.tmp"
}

# ---- switches -------------------------------------------------------------
# Re-read conf/env so long-running loops see switches flipped while they run
reload_switches() {
  RCLONE_LOGS=true; RCLONE_DISABLED=""
  if command -v load_conf_env >/dev/null 2>&1; then
    load_conf_env
  elif [ -f "$RCLONE_CONFIG_DIR/env" ]; then
    . "$RCLONE_CONFIG_DIR/env"
  fi
}

# Path for log file $1, or /dev/null when logs are switched off
logpath() {
  if [ "$RCLONE_LOGS" = "false" ]; then echo /dev/null; else echo "$RCLONE_LOG_DIR/$1"; fi
}

is_disabled() {
  case " $RCLONE_DISABLED " in *" $1 "*) return 0 ;; esac
  return 1
}

# Set NAME="VALUE" in conf/env (replacing any earlier NAME= line)
set_conf_var() {
  _f="$RCLONE_CONFIG_DIR/env"
  mkdir -p "$RCLONE_CONFIG_DIR"; touch "$_f"
  take_lock conf.lock 10
  grep -v "^[[:space:]]*$1=" "$_f" >"$_f.tmp.$$"
  printf '%s="%s"\n' "$1" "$2" >>"$_f.tmp.$$"
  # Atomic rename: a reader never sees a half-written conf/env
  mv "$_f.tmp.$$" "$_f"
  release_lock conf.lock
}

# Unmount remote $1 and its /sdcard binds (needs rc_load_creds first)
unmount_remote() {
  _mnt="/mnt/rclone-$1"
  awk -v a="/emulated/0/$1" -v b="/data/media/0/$1" '$3 == "fuse.rclone" &&
      (substr($2, length($2) - length(a) + 1) == a || $2 == b) { print $2 }' /proc/mounts |
    while read -r _b; do umount -l "$_b"; done
  grep -qF " $_mnt fuse.rclone " /proc/mounts || return 0
  rc_call mount/unmount mountPoint="$_mnt" >/dev/null 2>&1
  grep -qF " $_mnt fuse.rclone " /proc/mounts && { fusermount3 -uz "$_mnt" 2>/dev/null || umount -l "$_mnt"; }
  grep -qF " $_mnt fuse.rclone " /proc/mounts && return 1
  return 0
}

# Where /sdcard/<name> has to be bind-mounted on this Android version
bind_targets() {
  if [ -d /mnt/pass_through/0/emulated/0 ]; then        # Android 11+ (FUSE)
    echo "/mnt/pass_through/0/emulated/0/$1"
  else                                                  # Android 10 and older (sdcardfs)
    for _v in default read write; do
      [ -d "/mnt/runtime/$_v/emulated/0" ] && echo "/mnt/runtime/$_v/emulated/0/$1"
    done
  fi
}
