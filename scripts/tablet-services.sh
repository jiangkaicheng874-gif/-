#!/bin/bash
# Run from a Mac on the tablet's Wi-Fi. Ctrl-C stops both services.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
umask 077
host=${TABLET_HOST:-$(ipconfig getifaddr en0 2>/dev/null || ifconfig en0 | awk '$1=="inet" {print $2; exit}')}
: "${host:?Set TABLET_HOST to the Mac Wi-Fi IPv4 address}"
py="$root/backend/.venv/bin/python"
agent_py="$root/agent/.venv/bin/python"
export APP_DB="${APP_DB:-$root/backend/instance/tablet.sqlite3}"
export AI_MODE=agent AI_AGENT_STATEFUL=1 AI_AGENT_URL=http://127.0.0.1:8001/teaching
export AI_AGENT_API_KEY="$("$agent_py" -c 'import secrets; print(secrets.token_urlsafe(32))')"
"$agent_py" -c 'from agent.llm import LLMConfig; LLMConfig.from_env()'
(cd backend && "$py" -m flask --app app seed-demo)
"$agent_py" -m agent.service --port 8001 &
agent_pid=$!
flask_pid=''
cleanup() {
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
  if [[ $(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:8001/teaching) == 401 ]]; then ready=1; break; fi
done
[[ "$ready" == 1 ]] || { echo 'Agent 启动超时' >&2; exit 1; }
(cd backend && exec "$py" -m flask --app app run --no-debugger --no-reload --host "$host" --port 8000) &
flask_pid=$!
wait "$flask_pid"
