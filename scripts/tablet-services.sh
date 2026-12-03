#!/bin/bash
# Run from a Mac on the tablet's Wi-Fi. Ctrl-C stops both services.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
umask 077
host=${TABLET_HOST:-$(ipconfig getifaddr en0 2>/dev/null || ifconfig en0 | awk '$1=="inet" {print $2; exit}')}
: "${host:?Set TABLET_HOST to the Mac Wi-Fi IPv4 address}"
port=${TABLET_PORT:-8000}
if ! [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] || ((port > 65535 || port == 8001)); then
  echo 'TABLET_PORT 应为 1–65535，8001 已用于 Agent。' >&2
  exit 1
fi
py="$root/backend/.venv/bin/python"
agent_py="$root/agent/.venv/bin/python"
export APP_DB="${APP_DB:-$root/backend/instance/tablet.sqlite3}"
# A service from the previous Wi-Fi can still own port 8001 after a hotspot switch.
agent_port=$("$agent_py" - <<'PYPORT'
import socket
with socket.socket() as sock:
    try:
        sock.bind(("127.0.0.1", 8001))
    except OSError:
        sock.bind(("127.0.0.1", 0))
    print(sock.getsockname()[1])
PYPORT
)
export AI_MODE=agent AI_AGENT_STATEFUL=1 AI_AGENT_URL="http://127.0.0.1:$agent_port/teaching"
export AI_AGENT_API_KEY="$("$agent_py" -c 'import secrets; print(secrets.token_urlsafe(32))')"
"$agent_py" -c 'from agent.llm import LLMConfig; LLMConfig.from_env()'
(cd backend && "$py" -m flask --app app seed-demo)
"$agent_py" -m agent.service --port "$agent_port" &
agent_pid=$!
flask_pid=''
discovery_pid=''
cleanup() {
  if [[ -n "$discovery_pid" ]]; then kill "$discovery_pid" 2>/dev/null || true; fi
  if [[ -n "$flask_pid" ]]; then kill "$flask_pid" 2>/dev/null || true; fi
  kill "$agent_pid" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM
# Wait for this Agent to bind before exposing Flask. An unauthenticated POST returns 401.
ready=0
for ((i=0; i<40; i++)); do
  sleep 0.1
  kill -0 "$agent_pid" 2>/dev/null || exit 1
  if [[ $(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' -X POST "$AI_AGENT_URL") == 401 ]]; then ready=1; break; fi
done
[[ "$ready" == 1 ]] || { echo 'Agent 启动超时' >&2; exit 1; }
(cd backend && exec "$py" -m flask --app app run --no-debugger --no-reload --host "$host" --port "$port") &
flask_pid=$!
for ((i=0; i<50; i++)); do
  kill -0 "$flask_pid" 2>/dev/null || exit 1
  if curl --noproxy '*' -fs --max-time 1 "http://$host:$port/api/v1/health" >/dev/null; then break; fi
  sleep 0.1
done
curl --noproxy '*' -fs --max-time 2 "http://$host:$port/api/v1/health" >/dev/null
echo "平板连接：$host:$port"
# Publish exactly the IPv4 address Flask bound, even if the Mac also has VPN interfaces.
dns-sd -P "不懂同学 $host" _budong-teach._tcp local. "$port" "budong-${host//./-}.local." "$host" &
discovery_pid=$!
wait "$flask_pid"
