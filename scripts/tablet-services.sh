#!/bin/bash
# Local development on a Mac. Select another mode with AGENT_EXPERIMENT_MODE=A/B/C.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
umask 077
port=${TABLET_PORT:-8000}
mode=${AGENT_EXPERIMENT_MODE:-C}
if ! [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] || ((port > 65535 || port == 8001)); then
  echo 'TABLET_PORT 应为 1–65535，8001 留给本机 Agent。' >&2
  exit 1
fi
case "$mode" in A|B|C) ;; *) echo 'AGENT_EXPERIMENT_MODE 只能为 A、B 或 C。' >&2; exit 1 ;; esac
runtime="$root/backend/instance/services-$port"
lock="$runtime/running"
pidfile="$lock/supervisor.pid"
log="$runtime/services.log"
backend_py="$root/backend/.venv/bin/python"
agent_py="$root/agent/.venv/bin/python"
export APP_DB="${APP_DB:-$root/backend/instance/tablet.sqlite3}"
if [[ "$APP_DB" != /* ]]; then export APP_DB="$root/$APP_DB"; fi

tracked() {
  [[ -r "$pidfile" ]] || return 1
  read -r pid < "$pidfile" || return 1
  [[ "$pid" =~ ^[1-9][0-9]*$ ]] &&
    lsof -a -p "$pid" "$pidfile" >/dev/null 2>&1
}

clear_stale_lock() {
  [[ -s "$pidfile" ]] || return 0
  if tracked; then return 0; fi
  local owner
  read -r owner < "$pidfile" || return 0
  if [[ "$owner" =~ ^[1-9][0-9]*$ ]] && ! kill -0 "$owner" 2>/dev/null &&
     ! lsof -p "$owner" >/dev/null 2>&1; then
    rm -f "$pidfile" "$lock/address" "$lock/stop"
    rmdir "$lock"
  fi
}

status() {
  if ! tracked; then echo "V0.3 服务未运行（端口 ${port}）。"; return 1; fi
  if [[ ! -s "$lock/address" ]]; then echo "服务正在启动（PID $pid）。"; return 1; fi
  read -r address actual_mode < "$lock/address"
  echo "平板连接 $address · Agent $actual_mode · PID $pid"
  curl --noproxy '*' -fsS --max-time 2 "http://$address/api/v1/health" || return 1
  printf '\n'
  if [[ -f "$log" ]]; then printf '后台运行日志 %s\n' "$log"; fi
}

stop() {
  if ! tracked; then echo "此脚本没有在管理端口 $port 上的服务。"; return 0; fi
  touch "$lock/stop"
  for ((i=0; i<100; i++)); do
    if ! tracked; then echo "服务已停止（端口 ${port}）。"; return 0; fi
    sleep 0.1
  done
  echo '服务未在预期时间内停止，检查日志。' >&2
  return 1
}

start() {
  if tracked; then status; return; fi
  mkdir -p "$runtime"
  clear_stale_lock
  if [[ -d "$lock" ]]; then
    echo "启动锁仍存在：$lock。请先检查是否有另一条启动命令正在执行。" >&2
    return 1
  fi
  local child
  child=$("$agent_py" - "$root/scripts/tablet-services.sh" "$log" <<'PYRUN'
import subprocess
import sys
with open(sys.argv[2], "ab") as log:
    process = subprocess.Popen([sys.argv[1], "run"], stdin=subprocess.DEVNULL,
                               stdout=log, stderr=log, start_new_session=True)
    print(process.pid)
PYRUN
)
  for ((i=0; i<150; i++)); do
    if [[ -s "$lock/address" ]]; then status; return; fi
    if ! kill -0 "$child" 2>/dev/null; then tail -20 "$log" >&2; return 1; fi
    sleep 0.1
  done
  tail -20 "$log" >&2
  return 1
}

run() {
  local host agent_port agent_pid='' flask_pid='' discovery_pid=''
  host=${TABLET_HOST:-$(ipconfig getifaddr en0 2>/dev/null || ifconfig en0 | awk '$1=="inet" {print $2; exit}')}
  [[ -n "$host" ]] || { echo '请先连接 Wi-Fi，或用 TABLET_HOST 指定 Mac 的局域网地址。' >&2; return 1; }
  "$agent_py" -c 'from agent.llm import LLMConfig; LLMConfig.from_env()'
  if "$backend_py" -c 'import edge_tts' >/dev/null 2>&1; then
    echo 'Flask 语音服务已启用，供应方为 Edge TTS。'
  else
    echo '语音依赖未安装。文字服务可用，请安装 backend/requirements.txt 启用合成。' >&2
  fi
  # Check the target interface before touching the database or starting an Agent.
  agent_port=$("$agent_py" - "$host" "$port" <<'PYPORT'
import ipaddress
import socket
import sys
host, port = sys.argv[1], int(sys.argv[2])
addr = ipaddress.IPv4Address(host)
if not (addr.is_private or addr.is_link_local) or addr.is_unspecified:
    raise SystemExit("Flask 仅监听 Mac 的局域网 IPv4 地址。")
try:
    with socket.socket() as check:
        check.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        check.bind((host, port))
except OSError as error:
    raise SystemExit(f"无法监听 {host}:{port}，请检查旧服务或网络：{error}") from None
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    print(sock.getsockname()[1])
PYPORT
)
  mkdir -p "$runtime"
  clear_stale_lock
  mkdir "$lock" || return 1
  printf '%s\n' "$$" > "$pidfile"
  exec 8< "$pidfile"
  cleanup() {
    for child in "$discovery_pid" "$flask_pid" "$agent_pid"; do
      if [[ -n "$child" ]]; then kill "$child" 2>/dev/null || true; fi
    done
    wait 2>/dev/null || true
    rm -f "$pidfile" "$lock/address" "$lock/stop"
    rmdir "$lock"
  }
  trap 'cleanup' EXIT
  trap 'exit 130' INT TERM

  export AI_MODE=agent AI_AGENT_STATEFUL=1 AI_AGENT_URL="http://127.0.0.1:$agent_port/teaching"
  export AI_AGENT_API_KEY="$("$agent_py" -c 'import secrets; print(secrets.token_urlsafe(32))')"
  (cd backend && "$backend_py" -m flask --app app seed-demo)
  "$agent_py" -m agent.service --port "$agent_port" --mode "$mode" &
  agent_pid=$!
  local ready=0
  for ((i=0; i<50; i++)); do
    kill -0 "$agent_pid" 2>/dev/null || exit 1
    if [[ $(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' -X POST "$AI_AGENT_URL") == 401 ]]; then ready=1; break; fi
    sleep 0.1
  done
  [[ "$ready" == 1 ]] || { echo 'Agent 启动超时' >&2; exit 1; }
  (cd backend && PYTHONPATH="$root${PYTHONPATH:+:$PYTHONPATH}" exec "$backend_py" -m flask --app app run --no-debugger --no-reload --host "$host" --port "$port") &
  flask_pid=$!
  for ((i=0; i<50; i++)); do
    kill -0 "$flask_pid" 2>/dev/null || exit 1
    if curl --noproxy '*' -fs --max-time 1 "http://$host:$port/api/v1/health" >/dev/null; then break; fi
    sleep 0.1
  done
  curl --noproxy '*' -fs --max-time 2 "http://$host:$port/api/v1/health" >/dev/null
  if [[ "$host" != 127.* ]] && command -v dns-sd >/dev/null; then
    dns-sd -P "不懂同学 $host $port" _budong-teach._tcp local. "$port" "budong-${host//./-}.local." "$host" &
    discovery_pid=$!
  fi
  printf '%s %s\n' "$host:$port" "$mode" > "$lock/address"
  echo "平板连接 $host:$port · Agent $mode"
  # Keep the two services under the same lifecycle.
  while kill -0 "$agent_pid" 2>/dev/null && kill -0 "$flask_pid" 2>/dev/null; do
    if [[ -f "$lock/stop" ]]; then exit 0; fi
    sleep 1
  done
  echo 'Flask 或 Agent 已退出。' >&2
  exit 1
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  restart) stop && start ;;
  status) status ;;
  run) run ;;
  *) echo "用法：$0 {start|stop|restart|status|run}" >&2; exit 2 ;;
esac
