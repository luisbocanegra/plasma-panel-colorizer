#!/usr/bin/env bash

# Waits for the first matching signal or for the service to shut down.

# The fallback listener may never see an owner. Give it a private input
# for a stop request without looking up or signalling another process.
if [[ $1 == --stop ]]; then
    [[ -n $XDG_RUNTIME_DIR && $2 =~ ^[a-z0-9]+$ ]] || exit 1
    pipe="$XDG_RUNTIME_DIR/panel-colorizer-$2"
    [[ -p $pipe ]] || exit 1
    # Fail promptly if the reader has not started or has just gone away.
    printf '%s\n' --stop | dd of="$pipe" oflag=nonblock conv=nocreat,notrunc status=none
    exit $?
fi

BUS_TYPE=${1}
SERVICE=${2}
INTERFACE=${3}
DBUS_PATH=${4}
METHOD=${5}
MODE=${6:-}

pipe=
if [[ $MODE == --control && -n $XDG_RUNTIME_DIR && $7 =~ ^[a-z0-9]+$ ]]; then
    pipe="$XDG_RUNTIME_DIR/panel-colorizer-$7"
    if mkfifo -m 600 -- "$pipe"; then
        # Open before forking so neither side can block opening a FIFO
        # whose peer was killed during startup.
        exec {pipe_fd}<>"$pipe"
    else
        pipe=
    fi
fi

coproc MONITOR {
    if [[ -n $pipe ]]; then
        exec >&"$pipe_fd"
        exec {pipe_fd}>&-
    fi
    gdbus monitor --"${BUS_TYPE}" --dest "${SERVICE}" </dev/null &
    gdbus_pid=$!
    exec 1>&-
    # The control pipe closes even if the executable engine kills the wrapper.
    IFS= read -r _ || :
    kill "$gdbus_pid" 2>/dev/null
    wait "$gdbus_pid" 2>/dev/null
    if [[ -n $pipe ]]; then
        rm -f -- "$pipe"
    fi
}
monitor_fd=${MONITOR[0]}
control_fd=${MONITOR[1]}
monitor_pid=$MONITOR_PID
if [[ -n $pipe ]]; then
    exec {monitor_fd}<"$pipe"
    exec {pipe_fd}>&-
fi

cleanup() {
    exec {control_fd}>&-
    wait "$monitor_pid"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

owner_seen=false
while IFS= read -r line <&"$monitor_fd"; do
    if [[ -n $pipe && $line == --stop ]]; then
        exit 2
    elif [[ "$line" == "The name ${SERVICE} is owned by "* ]]; then
        owner_seen=true
    elif [[ "$line" == "The name ${SERVICE} does not have an owner" ]] &&
        [[ "$owner_seen" == true || "$MODE" == "--require-owner" ]]; then
        exit 2
    elif [[ "$line" == *"${INTERFACE}.${METHOD}"* && "$line" == *"${DBUS_PATH}"* ]]; then
        printf '%s\n' "$line"
        exit 0
    fi
done

exit 1
