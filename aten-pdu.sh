#!/usr/bin/env bash

set -euo pipefail

HOST="${ATEN_PDU_HOST:-192.168.1.169}"
PORT="${ATEN_PDU_PORT:-23}"
USER_NAME="${ATEN_PDU_USER:-teladmin}"
PASSWORD="${ATEN_PDU_PASS:-telpwd}"
TIMEOUT="${ATEN_PDU_TIMEOUT:-8}"

usage() {
  cat <<'EOF'
Usage:
  aten-pdu.sh [options] status OUTLET
  aten-pdu.sh [options] on OUTLET [imme|delay]
  aten-pdu.sh [options] off OUTLET [imme|delay]
  aten-pdu.sh [options] reboot OUTLET
  aten-pdu.sh [options] power
  aten-pdu.sh [options] raw COMMAND...

Options:
  --host HOST         PDU host or IP
  --port PORT         Telnet port (default: 23)
  --user USER         Telnet username
  --pass PASS         Telnet password
  --timeout SECONDS   Expect timeout (default: 8)
  -h, --help          Show help

Environment:
  ATEN_PDU_HOST
  ATEN_PDU_PORT
  ATEN_PDU_USER
  ATEN_PDU_PASS
  ATEN_PDU_TIMEOUT

Examples:
  aten-pdu.sh status 2
  aten-pdu.sh on 2 imme
  aten-pdu.sh off 2 delay
  aten-pdu.sh reboot 2
  aten-pdu.sh power
  aten-pdu.sh raw read status o02 simple
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

require_expect() {
  command -v expect >/dev/null 2>&1 || die "expect is required"
}

format_outlet() {
  local outlet="$1"
  [[ "$outlet" =~ ^[0-9]+$ ]] || die "outlet must be numeric"
  (( outlet >= 1 && outlet <= 99 )) || die "outlet must be between 1 and 99"
  printf 'o%02d' "$outlet"
}

run_expect() {
  local pdu_command="$1"
  PDU_HOST="$HOST" \
  PDU_PORT="$PORT" \
  PDU_USER="$USER_NAME" \
  PDU_PASS="$PASSWORD" \
  PDU_TIMEOUT="$TIMEOUT" \
  PDU_COMMAND="$pdu_command" \
  expect <<'EOF'
set timeout $env(PDU_TIMEOUT)
log_user 0

proc fail {message code} {
  puts stderr $message
  exit $code
}

spawn telnet $env(PDU_HOST) $env(PDU_PORT)

expect {
  -re {[Ll]ogin: *$} {}
  timeout { fail "timed out waiting for login prompt" 2 }
  eof { fail "connection closed before login prompt" 2 }
}

send -- "$env(PDU_USER)\r"

expect {
  -re {[Pp]assword: *$} {}
  timeout { fail "timed out waiting for password prompt" 2 }
  eof { fail "connection closed before password prompt" 2 }
}

send -- "$env(PDU_PASS)\r"

expect {
  -re {Incorrect|Fail|failed|invalid} { fail "login failed" 3 }
  -re {\r\n> } {}
  timeout { fail "timed out waiting for command prompt" 2 }
  eof { fail "connection closed after login" 2 }
}

send -- "$env(PDU_COMMAND)\r"

expect {
  -re {\r\n(.*)\r\n> } {
    set response [string trim $expect_out(1,string)]
    puts $response
  }
  timeout { fail "timed out waiting for command response" 2 }
  eof { fail "connection closed before command response" 2 }
}

close
catch wait
EOF
}

MODE="${ATEN_PDU_DEFAULT_MODE:-delay}"

while (($# > 0)); do
  case "$1" in
    --host)
      (($# >= 2)) || die "--host requires a value"
      HOST="$2"
      shift 2
      ;;
    --port)
      (($# >= 2)) || die "--port requires a value"
      PORT="$2"
      shift 2
      ;;
    --user)
      (($# >= 2)) || die "--user requires a value"
      USER_NAME="$2"
      shift 2
      ;;
    --pass)
      (($# >= 2)) || die "--pass requires a value"
      PASSWORD="$2"
      shift 2
      ;;
    --timeout)
      (($# >= 2)) || die "--timeout requires a value"
      TIMEOUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      die "unknown option: $1"
      ;;
    *)
      break
      ;;
  esac
done

(($# > 0)) || {
  usage
  exit 1
}

require_expect

case "$1" in
  status)
    (($# == 2)) || die "status requires an outlet number"
    outlet="$(format_outlet "$2")"
    run_expect "read status $outlet simple"
    ;;
  on)
    (($# == 2 || $# == 3)) || die "on requires an outlet number and optional mode"
    outlet="$(format_outlet "$2")"
    mode="${3:-$MODE}"
    [[ "$mode" == "imme" || "$mode" == "delay" ]] || die "mode must be imme or delay"
    run_expect "sw $outlet on $mode"
    ;;
  off)
    (($# == 2 || $# == 3)) || die "off requires an outlet number and optional mode"
    outlet="$(format_outlet "$2")"
    mode="${3:-$MODE}"
    [[ "$mode" == "imme" || "$mode" == "delay" ]] || die "mode must be imme or delay"
    run_expect "sw $outlet off $mode"
    ;;
  reboot)
    (($# == 2)) || die "reboot requires an outlet number"
    outlet="$(format_outlet "$2")"
    run_expect "sw $outlet reboot"
    ;;
  power)
    (($# == 1)) || die "power takes no outlet number"
    run_expect "read meter bnk o01 pow simple"
    ;;
  dev-curr)
    (($# == 1)) || die "dev-curr takes no outlet number"
    run_expect "read meter bnk o01 pow simple"
    ;;
  raw)
    (($# >= 2)) || die "raw requires a command"
    shift
    run_expect "$*"
    ;;
  *)
    die "unknown command: $1"
    ;;
esac
