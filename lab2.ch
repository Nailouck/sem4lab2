#!/bin/bash

if [ $# -ne 1 ]; then
    echo "Usage: $0 <pid>"
    exit 1
fi

pid="$1"

if [ ! -d "/proc/$pid" ]; then
    echo "Error: Process with PID $pid not found."
    exit 1
fi

if ! command -v readelf &> /dev/null; then
    echo "Error: readelf not found. Please install binutils."
    exit 1
fi

get_ppid() {
    local pid=$1
    awk '/^PPid:/ {print $2}' "/proc/$pid/status" 2>/dev/null
}

get_comm() {
    local pid=$1
    cat "/proc/$pid/comm" 2>/dev/null
}

get_cmdline() {
    local pid=$1
    local cmdline_file="/proc/$pid/cmdline"
    if [ -r "$cmdline_file" ] && [ -s "$cmdline_file" ]; then
        tr '\0' ' ' < "$cmdline_file" | sed 's/ $//'
    else
        get_comm "$pid"
    fi
}

get_pid_tgid() {
    local pid=$1
    local status_file="/proc/$pid/status"
    if [ -r "$status_file" ]; then
        local pid_val=$(awk '/^Pid:/ {print $2}' "$status_file")
        local tgid_val=$(awk '/^Tgid:/ {print $2}' "$status_file")
        echo "$pid_val $tgid_val"
    else
        echo "$pid $pid"
    fi
}

count_symbols() {
    local exe="$1"
    local section="$2"
    if [ ! -r "$exe" ]; then
        echo "0"
        return
    fi
    local num=$(readelf -s "$exe" 2>/dev/null | grep -F "Symbol table '$section' contains" | sed -E 's/.*contains ([0-9]+).*/\1/')
    if [ -n "$num" ]; then
        echo "$num"
    else
        echo "0"
    fi
}

print_info() {
    local pid="$1"
    local cmdline=$(get_cmdline "$pid")
    local pid_tgid=($(get_pid_tgid "$pid"))
    local pid_val="${pid_tgid[0]}"
    local tgid_val="${pid_tgid[1]}"

    local dyn_count=0
    local sym_count=0
    local exe_link="/proc/$pid/exe"
    if [ -L "$exe_link" ] && [ -r "$exe_link" ]; then
        local exe_path=$(readlink -f "$exe_link" 2>/dev/null)
        if [ -n "$exe_path" ] && [ -f "$exe_path" ] && [ -r "$exe_path" ]; then
            dyn_count=$(count_symbols "$exe_path" ".dynsym")
            sym_count=$(count_symbols "$exe_path" ".symtab")
        fi
    fi

    echo "Command: $cmdline"
    echo "PID: $pid_val, TGID: $tgid_val"
    echo "dynsym: $dyn_count, symtab: $sym_count"
    echo "---"
}

current_pid="$pid"
while true; do
    if [ ! -d "/proc/$current_pid" ]; then
        echo "Process $current_pid disappeared, stopping."
        break
    fi

    print_info "$current_pid"

    comm=$(get_comm "$current_pid")
    if [ "$comm" == "systemd" ] || [ "$current_pid" -eq 1 ]; then
        break
    fi

    ppid=$(get_ppid "$current_pid")
    if [ -z "$ppid" ] || [ "$ppid" -eq 0 ] || [ "$ppid" -eq "$current_pid" ]; then
        break
    fi
    current_pid="$ppid"
done
