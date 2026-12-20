#!/usr/bin/env bash
# Runs the frame reactivation against a fake adb: tests/test_reactivate.sh
# The fake keeps one server process; a reboot leaves it stuck, and then kill-server hangs on it,
# as a real adb server does while it holds the TCP connection of a frame that is rebooting.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
REAL_SLEEP="$(command -v sleep)"
PORT=15037
FAILED=0

# shellcheck disable=SC2329 # called by the EXIT trap
kill_fake_servers() {
  local PID
  for PID in "${WORK}"/state/server.pid "${WORK}"/other.pid
  do
    [[ -f "${PID}" ]] && kill -9 "$(cat "${PID}")" 2> /dev/null || true
  done
}
trap 'kill_fake_servers; rm -rf "${WORK}"' EXIT

mkdir -p "${WORK}/bin" "${WORK}/state"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/bin/ping"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/bin/nc"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/bin/sleep"
cat > "${WORK}/bin/adb" <<'FAKE'
#!/usr/bin/env bash
S="${FAKE_STATE}"
alive() { [[ -f "${S}/server.pid" ]] && kill -0 "$(cat "${S}/server.pid")" 2> /dev/null; }
start_server() {
  alive && return
  rm -f "${S}/stuck"
  ( exec -a "adb -L tcp:${ANDROID_ADB_SERVER_PORT} fork-server server --reply-fd 4" \
      "${REAL_SLEEP}" 300 ) < /dev/null > /dev/null 2>&1 &
  echo $! > "${S}/server.pid"
}
echo "adb $*" >> "${S}/calls"
case "$*" in
  "connect "*)
    [[ "${FAKE_HANG}" == connect ]] && exec "${REAL_SLEEP}" 300
    start_server
    echo "connected to ${2}:5555" ;;
  *"shell reboot")
    [[ "${FAKE_STUCK}" == true ]] && touch "${S}/stuck" ;;
  kill-server)
    if alive && [[ -f "${S}/stuck" ]]
    then
      while alive; do "${REAL_SLEEP}" 0.2; done
    elif alive
    then
      kill "$(cat "${S}/server.pid")"
    fi ;;
  *)
    alive ;;
esac
FAKE
chmod +x "${WORK}"/bin/*

# An unrelated adb server on the default port must survive every test
( exec -a "adb -L tcp:5037 fork-server server --reply-fd 4" "${REAL_SLEEP}" 300 ) \
  < /dev/null > /dev/null 2>&1 &
echo $! > "${WORK}/other.pid"
disown

cat > "${WORK}/values.env" <<ENV
XORO_HOST=127.0.0.1
XORO_IP=127.0.0.1
ADB_TIMEOUT=2
BOOT_TIMEOUT=5
STATE_FILE=${WORK}/xoro.state
ENV

# run_case <name> <stuck after reboot> <hanging command> <expected exit code> <expected log line>
run_case() {
  local NAME="${1}" OUT RC=0
  kill -9 "$(cat "${WORK}/state/server.pid" 2> /dev/null)" 2> /dev/null || true
  rm -f "${WORK}"/state/*
  OUT="$(PATH="${WORK}/bin:${PATH}" FAKE_STATE="${WORK}/state" FAKE_STUCK="${2}" FAKE_HANG="${3}" \
    REAL_SLEEP="${REAL_SLEEP}" ANDROID_ADB_SERVER_PORT="${PORT}" \
    timeout 30 bash "${ROOT}/xoro_picture_manager.sh" "${WORK}/values.env" 2>&1)" || RC=$?
  if (( RC == 124 ))
  then
    echo "FAIL ${NAME}: the script hung"; FAILED=1
  elif (( RC != ${4} )) || ! grep -q "${5}" <<< "${OUT}"
  then
    echo "FAIL ${NAME}: exit ${RC}, expected ${4} and '${5}'"; echo "${OUT}"; FAILED=1
  elif ! kill -0 "$(cat "${WORK}/other.pid")" 2> /dev/null
  then
    echo "FAIL ${NAME}: the unrelated adb server on tcp:5037 was killed"; FAILED=1
  else
    echo "ok   ${NAME}"
  fi
}

run_case "frame reboots cleanly" false none 0 "Ended"
run_case "kill-server hangs after the reboot" true none 0 "Ended"
run_case "connect hangs" false connect 1 "Failed to connect"

exit "${FAILED}"
