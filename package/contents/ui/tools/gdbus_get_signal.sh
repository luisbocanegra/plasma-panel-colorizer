#!/usr/bin/env bash

# Waits for the first matching signal or for the service to shut down.

BUS_TYPE=${1}
SERVICE=${2}
INTERFACE=${3}
DBUS_PATH=${4}
METHOD=${5}
REQUIRE_OWNER=${6:-}

coproc MONITOR {
    gdbus monitor --"${BUS_TYPE}" --dest "${SERVICE}" </dev/null &
    gdbus_pid=$!
    exec 1>&-
    # The control pipe closes even if the executable engine kills the wrapper.
    IFS= read -r _ || :
    kill "$gdbus_pid" 2>/dev/null
    wait "$gdbus_pid" 2>/dev/null
}
monitor_fd=${MONITOR[0]}
control_fd=${MONITOR[1]}
monitor_pid=$MONITOR_PID

cleanup() {
    exec {control_fd}>&-
    wait "$monitor_pid"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

owner_seen=false
while IFS= read -r line <&"$monitor_fd"; do
    if [[ "$line" == "The name ${SERVICE} is owned by "* ]]; then
        owner_seen=true
    elif [[ "$line" == "The name ${SERVICE} does not have an owner" ]] &&
        [[ "$owner_seen" == true || "$REQUIRE_OWNER" == "--require-owner" ]]; then
        exit 2
    elif [[ "$line" == *"${INTERFACE}.${METHOD}"* && "$line" == *"${DBUS_PATH}"* ]]; then
        printf '%s\n' "$line"
        exit 0
    fi
done

exit 1
