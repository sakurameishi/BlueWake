#!/bin/bash
# Only for a private Simpfun AIO instance. This launcher prints the room key.
set +x
set +a
set -eu
umask 077
cd "$(dirname "$0")"
unset BLUEWAKE_BIND BLUEWAKE_PASSWORD

# Do not rotate credentials into the ordinary startup history.
rm -f -- join-info.log
if [ -f startup.log ]; then mv -f startup.log startup.previous.log; fi
: > startup.log
notice() { printf '%s\n' "$*" | tee -a startup.log; }
fail() { notice "BLUE WAKE ERROR  $*"; exit 1; }
notice "Blue Wake 0.10.0-test.1 | $(date -u '+%F %T UTC') | $(uname -sm)"
case "$(uname -m)" in x86_64|amd64) ;; *) fail "An x86_64 Linux runtime is required";; esac
if command -v getconf >/dev/null 2>&1; then
    notice "System: $(getconf GNU_LIBC_VERSION 2>/dev/null || echo unknown)"
fi
port=${SERVER_PORT:-}
case "$port" in ''|*[!0-9]*) fail "Missing or invalid SERVER_PORT";; esac
[ "$port" -ge 1 ] && [ "$port" -le 65535 ] || fail "Invalid SERVER_PORT range"
notice "Main game port: UDP $port"
[ -f room.key ] && [ ! -L room.key ] || fail "Missing or invalid room.key"
chmod 600 room.key || fail "Cannot protect room.key"
sha256sum -c payload.sha256 >>startup.log 2>&1 || fail "Upload incomplete. Check payload.sha256"
if ! sha256sum -c engine.sha256 >/dev/null 2>&1; then
    notice "Preparing verified engine for first start"
    gzip -dc godot.gz >godot.new || fail "Cannot unpack godot.gz"
    [ "$(sha256sum godot.new | cut -d ' ' -f1)" = "$(cut -d ' ' -f1 engine.sha256)" ] || fail "Engine integrity error"
    chmod 700 godot.new || fail "Cannot make engine executable"
    mv -f godot.new godot
fi
chmod 700 godot || fail "Cannot set engine permissions"
if ! ./godot --headless --audio-driver Dummy --version >>startup.log 2>&1; then
    fail "Cannot start Linux engine. See startup.log for loader and library errors"
fi

BLUEWAKE_PASSWORD=$(<room.key)
BLUEWAKE_PASSWORD=${BLUEWAKE_PASSWORD%$'\r'}
case "$BLUEWAKE_PASSWORD" in *[[:cntrl:]]*) fail "Invalid character in room.key";; esac
[ "${#BLUEWAKE_PASSWORD}" -ge 6 ] && [ "${#BLUEWAKE_PASSWORD}" -le 80 ] || fail "Invalid room.key length"

# Create a new private file before writing any secret. Keep it out of notice(),
# shell tracing, process arguments, and the Godot log stream.
(set -C; : > join-info.log) || fail "Cannot create join-info.log"
chmod 600 join-info.log || fail "Cannot protect join-info.log"
{
    printf '%s\n' '碧海归航 0.10.0-test.1 · 简幻欢联机信息（请勿公开终端截图或此文件）'
    printf '服务器地址  play.simpfun.cn:%s\n' "$port"
    printf '服务器密码  %s\n' "$BLUEWAKE_PASSWORD"
    printf '%s\n' '1. 等待终端显示 BLUE WAKE READY，在同版本客户端的机库按 8 打开联机对战。'
    printf '%s\n' '2. 填写上面的完整地址和密码，与好友选择相同的对战模式。'
    printf '%s\n' '3. 选择阵营偏好，按 Enter 或点击「加入战斗」。'
} > join-info.log
cat join-info.log
notice "Starting dedicated server. See server.log for BLUE WAKE READY"
export BLUEWAKE_PORT="$port"
export BLUEWAKE_PASSWORD
exec ./godot --headless --audio-driver Dummy --path "$PWD" --log-file "$PWD/server.log" --script res://dedicated.gd
