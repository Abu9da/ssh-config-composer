#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BIN="$ROOT/bin/ssh-config-build"
PASS=0
FAIL=0

pass() { printf 'ok - %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'not ok - %s\n' "$1"; FAIL=$((FAIL + 1)); }

assert_contains() {
  local text=$1
  local needle=$2
  local label=$3
  case "$text" in
    *"$needle"*) pass "$label" ;;
    *) fail "$label" ;;
  esac
}

assert_before() {
  local text=$1
  local first=$2
  local second=$3
  local label=$4
  local first_line second_line
  first_line=$(printf '%s\n' "$text" | grep -n -F "$first" | head -n 1 | cut -d: -f1 || true)
  second_line=$(printf '%s\n' "$text" | grep -n -F "$second" | head -n 1 | cut -d: -f1 || true)
  if [ -n "$first_line" ] && [ -n "$second_line" ] && [ "$first_line" -lt "$second_line" ]; then
    pass "$label"
  else
    fail "$label"
  fi
}

test_order() {
  local dir out
  dir=$(mktemp -d)
  cat > "$dir/20-web.conf" <<'EOF'
Host web
    HostName web.lab
EOF
  cat > "$dir/10-base.conf" <<'EOF'
Host *
    ServerAliveInterval 30
EOF
  if out=$("$BIN" --fragments "$dir" 2>&1); then
    assert_contains "$out" "# fragment: 10-base.conf" "renders first fragment"
    assert_before "$out" "10-base.conf" "20-web.conf" "orders fragments by basename"
  else
    fail "composes ordered fragments"
  fi
  rm -rf "$dir"
}

test_strict_rejects_unmanaged() {
  local dir
  dir=$(mktemp -d)
  printf 'Port 2222\n' > "$dir/50-bad.conf"
  if "$BIN" --fragments "$dir" --strict >/dev/null 2>&1; then
    fail "strict rejects fragment without Host or Match"
  else
    pass "strict rejects fragment without Host or Match"
  fi
  rm -rf "$dir"
}

test_output_file() {
  local dir
  dir=$(mktemp -d)
  cat > "$dir/10-base.conf" <<'EOF'
Host *
    ServerAliveInterval 30
EOF
  if "$BIN" --fragments "$dir" --output "$dir/ssh_config" >/dev/null 2>&1; then
    if grep -q "# fragment: 10-base.conf" "$dir/ssh_config"; then
      pass "writes output file"
    else
      fail "writes output file"
    fi
  else
    fail "writes output file"
  fi
  rm -rf "$dir"
}

test_empty_directory() {
  local dir
  dir=$(mktemp -d)
  if "$BIN" --fragments "$dir" >/dev/null 2>&1; then
    fail "empty fragment directory is an error"
  else
    pass "empty fragment directory is an error"
  fi
  rm -rf "$dir"
}

test_non_strict_skips_unmanaged() {
  local dir out
  dir=$(mktemp -d)
  cat > "$dir/10-base.conf" <<'EOF'
Host *
    ServerAliveInterval 30
EOF
  printf 'Port 2222\n' > "$dir/50-bad.conf"
  if out=$("$BIN" --fragments "$dir" 2>&1); then
    assert_contains "$out" "# fragment: 10-base.conf" "keeps managed fragment"
    case "$out" in
      *"warning: skipped 50-bad.conf"*) pass "warns about skipped fragment" ;;
      *) fail "warns about skipped fragment" ;;
    esac
  else
    fail "non-strict skips unmanaged fragment"
  fi
  rm -rf "$dir"
}

test_order
test_strict_rejects_unmanaged
test_output_file
test_empty_directory
test_non_strict_skips_unmanaged

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
  exit 1
fi
