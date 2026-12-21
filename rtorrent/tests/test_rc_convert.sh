#!/usr/bin/env bash
# Smoke tests for rtorrent .rtorrent.rc conversion (forward / reverse / floor / port sync).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# Prefer krate-tools assert if present; else minimal inline.
ASSERT_SH=""
for candidate in \
	"${APP_DIR}/../../../../krate-tools/scripts/tests/lib/assert.sh" \
	"/home/thomas/Dev/GitHub/Organizations/Krate/krate-tools/scripts/tests/lib/assert.sh"; do
	[[ -f "${candidate}" ]] && ASSERT_SH="${candidate}" && break
done
if [[ -n "${ASSERT_SH}" ]]; then
	# shellcheck source=/dev/null
	. "${ASSERT_SH}"
else
	assert_equals() {
		[[ "$1" == "$2" ]] || {
			echo "ASSERT FAILED: expected '$1', got '$2'${3:+ — $3}" >&2
			return 1
		}
	}
	assert_contains() {
		[[ "$1" == *"$2"* ]] || {
			echo "ASSERT FAILED: missing '$2'${3:+ — $3}" >&2
			return 1
		}
	}
	assert_status_code() {
		local expected="$1"
		shift
		local status=0
		"$@" >/dev/null 2>&1 || status=$?
		[[ "${status}" -eq "${expected}" ]] || {
			echo "ASSERT FAILED: expected exit ${expected}, got ${status}" >&2
			return 1
		}
	}
fi

# shellcheck source=../lib/rc.sh
. "${APP_DIR}/lib/rc.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

_ok() { echo "OK: $*"; }
_fail() {
	echo "FAIL: $*" >&2
	FAILS=$((FAILS + 1))
}

test_rc_is_modern_success() {
	_rc_is_modern "0.16.14" || {
		_fail "0.16.14 should be modern"
		return
	}
	_rc_is_modern "0.16.23" || {
		_fail "0.16.23 should be modern"
		return
	}
	_rc_is_modern "0.16.31" || {
		_fail "0.16.31 should be modern"
		return
	}
	_ok "rc_is_modern success"
}

test_rc_is_modern_failure() {
	if _rc_is_modern "0.15.7"; then
		_fail "0.15.7 should not be modern"
		return
	fi
	if _rc_is_modern "0.16.11"; then
		_fail "0.16.11 should not be modern"
		return
	fi
	_ok "rc_is_modern failure"
}

test_patch_forward_success() {
	local rc="${TMP}/fwd.rc"
	cat >"${rc}" <<'RC'
encoding.add = utf8
trackers.use_udp.set = yes
network.port_range.set = 50000-50010
network.port_random.set = yes
network.http.max_open.set = 250
network.max_open_files.set = 100
network.max_open_sockets.set = 200
schedule2 = watch_load, 11, 10, ((load.verbose, ./watch/*.torrent))
RC
	_rc_patch_forward "${rc}"
	grep -q encoding.add "${rc}" && {
		_fail "encoding.add still present"
		return
	}
	grep -q 'schedule = watch_load' "${rc}" || {
		_fail "schedule not converted"
		return
	}
	grep -q 'network.listen.port.range.set = 50000-50010' "${rc}" || {
		_fail "listen.port.range missing"
		return
	}
	grep -q 'system.sockets.http.min_alloc.set = 250' "${rc}" || {
		_fail "http min_alloc missing"
		return
	}
	grep -qE 'network\.max_open_sockets\.set' "${rc}" && {
		_fail "legacy network.max_open_sockets still present"
		return
	}
	grep -qE 'system\.sockets\.adjust_alloc' "${rc}" && {
		_fail "adjust_alloc should be removed"
		return
	}
	grep -qE '^system\.sockets\.max_size\.set = 16384$' "${rc}" || {
		_fail "system.sockets.max_size.set = 16384 missing"
		return
	}
	grep -qE '^system\.sockets\.files\.min_alloc\.set = 2048$' "${rc}" || {
		_fail "files.min_alloc not normalized to 2048"
		return
	}
	_ok "patch_forward success"
}

test_patch_forward_idempotent() {
	local rc="${TMP}/fwd2.rc" a b
	cat >"${rc}" <<'RC'
network.listen.port.range.set = 50000-50010
system.sockets.http.min_alloc.set = 250
system.sockets.files.min_alloc.set = 4096
system.sockets.adjust_alloc =
schedule = watch_load, 11, 10, ((load.verbose, ./watch/*.torrent))
RC
	_rc_patch_forward "${rc}"
	b="$(md5sum "${rc}" | awk '{print $1}')"
	_rc_patch_forward "${rc}"
	c="$(md5sum "${rc}" | awk '{print $1}')"
	[[ "${b}" == "${c}" ]] || {
		_fail "forward not idempotent"
		return
	}
	grep -qE 'system\.sockets\.adjust_alloc' "${rc}" && {
		_fail "adjust_alloc still present after forward"
		return
	}
	grep -qE '^system\.sockets\.max_size\.set = 16384$' "${rc}" || {
		_fail "max_size not ensured"
		return
	}
	_ok "patch_forward idempotent"
}

test_patch_forward_failure_missing_file() {
	if _rc_patch_forward "${TMP}/does-not-exist.rc"; then
		_ok "patch_forward missing file is no-op"
	else
		_fail "patch_forward should no-op on missing file"
	fi
}

test_patch_reverse_success() {
	local rc="${TMP}/rev.rc"
	cp "${APP_DIR}/.rtorrent.rc.tpl" "${rc}"
	sed -i \
		-e 's|{{USERNAME}}|alice|g' \
		-e 's|{{PORT_RANGE}}|50000-50010|g' \
		-e 's|{{DATA_DIR}}|/d|g' \
		-e 's|{{DOWNLOADS_DIR}}|/dl|g' \
		-e 's|{{LOGS_DIR}}|/l|g' \
		-e 's|{{SESSION_DIR}}|/s|g' \
		-e 's|{{WATCH_DIR}}|/w|g' \
		"${rc}"
	_rc_patch_reverse "${rc}"
	grep -qE '^encoding\.add = utf8$' "${rc}" || {
		_fail "encoding.add not reinjected"
		return
	}
	grep -qE '^trackers\.use_udp\.set = yes$' "${rc}" || {
		_fail "use_udp not reinjected"
		return
	}
	grep -qE '^schedule2 = watch_load' "${rc}" || {
		_fail "schedule2 missing"
		return
	}
	grep -q 'network.port_range.set' "${rc}" || {
		_fail "port_range missing"
		return
	}
	grep -q 'system.sockets' "${rc}" && {
		_fail "system.sockets still present"
		return
	}
	grep -qE "^network\.max_open_sockets\.set = ${_RC_LEGACY_MAX_OPEN_SOCKETS}$" "${rc}" || {
		_fail "max_open_sockets default missing"
		return
	}
	grep -qF "${_RC_FDATASYNC_MARKER}" "${rc}" || {
		_fail "fdatasync marker missing"
		return
	}
	grep -qE '^system\.files\.session\.fdatasync\.set = 0$' "${rc}" || {
		_fail "fdatasync=0 missing on 0.15 dialect"
		return
	}
	_ok "patch_reverse success"
}

test_patch_reverse_idempotent() {
	local rc="${TMP}/rev2.rc" enc udp
	cp "${APP_DIR}/.rtorrent.rc.tpl" "${rc}"
	sed -i -e 's|{{USERNAME}}|alice|g' -e 's|{{PORT_RANGE}}|1-1|g' \
		-e 's|{{DATA_DIR}}|/d|g' -e 's|{{DOWNLOADS_DIR}}|/dl|g' \
		-e 's|{{LOGS_DIR}}|/l|g' -e 's|{{SESSION_DIR}}|/s|g' -e 's|{{WATCH_DIR}}|/w|g' "${rc}"
	_rc_patch_reverse "${rc}"
	_rc_patch_reverse "${rc}"
	enc="$(grep -cE '^[[:space:]]*encoding\.add' "${rc}" || true)"
	udp="$(grep -cE '^[[:space:]]*trackers\.use_udp' "${rc}" || true)"
	[[ "${enc}" -eq 1 && "${udp}" -eq 1 ]] || {
		_fail "reverse reinject duplicated (enc=${enc} udp=${udp})"
		return
	}
	_ok "patch_reverse idempotent"
}

test_floor_max_open_success() {
	local rc="${TMP}/floor.rc"
	printf 'network.max_open_sockets.set = 200\nnetwork.max_open_files.set = 100\n' >"${rc}"
	_rc_floor_max_open "${rc}"
	grep -q 'network.max_open_sockets.set = 512' "${rc}" || {
		_fail "sockets not floored"
		return
	}
	grep -q 'network.max_open_files.set = 512' "${rc}" || {
		_fail "files not floored"
		return
	}
	_ok "floor_max_open success"
}

test_floor_max_open_failure_leaves_http() {
	local rc="${TMP}/floor_http.rc"
	printf 'system.sockets.http.min_alloc.set = 250\n' >"${rc}"
	_rc_floor_max_open "${rc}"
	grep -q 'system.sockets.http.min_alloc.set = 250' "${rc}" || {
		_fail "http min_alloc should stay 250"
		return
	}
	_ok "floor_max_open leaves http alone"
}

test_port_range_from_rc_success() {
	local rc="${TMP}/from_rc.rc" got
	printf 'network.port_range.set = 22000-22010\n' >"${rc}"
	got="$(_port_range_from_rc "${rc}")"
	[[ "${got}" == "22000-22010" ]] || {
		_fail "expected 22000-22010 got '${got}'"
		return
	}
	_ok "port_range_from_rc success"
}

test_port_range_from_rc_failure_missing() {
	local rc="${TMP}/from_rc_missing.rc" got
	printf '# no port line\n' >"${rc}"
	got="$(_port_range_from_rc "${rc}")"
	[[ -z "${got}" ]] || {
		_fail "expected empty got '${got}'"
		return
	}
	_ok "port_range_from_rc missing empty"
}

test_sync_port_range_success() {
	local rc="${TMP}/port.rc"
	printf 'network.listen.port.range.set = 1000-1001\n' >"${rc}"
	_rc_sync_port_range "${rc}" "55555-55560"
	grep -q 'network.listen.port.range.set = 55555-55560' "${rc}" || {
		_fail "port not synced"
		return
	}
	_ok "sync_port_range success"
}

test_sync_port_range_failure_empty() {
	local rc="${TMP}/port2.rc"
	printf 'network.port_range.set = 1-2\n' >"${rc}"
	_rc_sync_port_range "${rc}" "" || true
	grep -q 'network.port_range.set = 1-2' "${rc}" || {
		_fail "empty port should leave file unchanged"
		return
	}
	_ok "sync_port_range empty no-op"
}

test_dialect_changed() {
	_rc_dialect_changed "0.16.11" "0.16.23" || {
		_fail "0.16.11→0.16.23 should change dialect"
		return
	}
	if _rc_dialect_changed "0.16.23" "0.16.23"; then
		_fail "same modern slot should not change dialect"
		return
	fi
	if _rc_dialect_changed "0.15.7" "0.15.7"; then
		_fail "same 0.15.x slot should not change dialect"
		return
	fi
	_ok "dialect_changed"
}

test_log_dialect_changed() {
	_rc_uses_new_logs "0.16.26" || {
		_fail "0.16.26 should use new log groups"
		return
	}
	_rc_uses_new_logs "0.16.31" || {
		_fail "0.16.31 should use new log groups"
		return
	}
	if _rc_uses_new_logs "0.16.25"; then
		_fail "0.16.25 should keep old log groups"
		return
	fi
	_rc_log_dialect_changed "0.16.25" "0.16.31" || {
		_fail "0.16.25→0.16.31 should change log groups"
		return
	}
	_rc_config_changed "0.16.25" "0.16.31" || {
		_fail "0.16.25→0.16.31 should rewrite rc"
		return
	}
	if _rc_log_dialect_changed "0.16.30" "0.16.31"; then
		_fail "same new-log slots should not change log groups"
		return
	fi
	_ok "log_dialect_changed"
}

test_sync_log_groups_forward() {
	local rc="${TMP}/logs_fwd.rc"
	cat >"${rc}" <<'EOF'
log.add_output = "info", "log"
log.add_output = "warn", "log"
log.add_output = "error", "log"
log.add_output = "critical", "log"
log.add_output = "debug", "log"
EOF
	_rc_patch "${rc}" "0.16.31"
	grep -qE '^log\.add_output = "events", "log"$' "${rc}" || {
		_fail "info was not rewritten to events"
		return
	}
	grep -qE '^log\.add_output = "errors", "log"$' "${rc}" || {
		_fail "error/warn/critical were not rewritten to errors"
		return
	}
	grep -qE 'log\.add_output = "(info|warn|error|critical|debug|debug_trace)"' "${rc}" && {
		_fail "old or noisy log groups still present"
		return
	}
	local n
	n="$(grep -cE '^log\.add_output = "errors"' "${rc}" || true)"
	[[ "${n}" -eq 1 ]] || {
		_fail "errors log group duplicated (n=${n})"
		return
	}
	_ok "sync_log_groups forward"
}

test_sync_log_groups_reverse() {
	local rc="${TMP}/logs_rev.rc"
	cp "${APP_DIR}/.rtorrent.rc.tpl" "${rc}"
	sed -i -e 's|{{USERNAME}}|alice|g' -e 's|{{PORT_RANGE}}|1-1|g' \
		-e 's|{{DATA_DIR}}|/d|g' -e 's|{{DOWNLOADS_DIR}}|/dl|g' \
		-e 's|{{LOGS_DIR}}|/l|g' -e 's|{{SESSION_DIR}}|/s|g' -e 's|{{WATCH_DIR}}|/w|g' "${rc}"
	_rc_patch "${rc}" "0.15.7"
	grep -qE '^log\.add_output = "error", "log"$' "${rc}" || {
		_fail "errors was not rewritten to error"
		return
	}
	grep -qE '^log\.add_output = "info", "log"$' "${rc}" || {
		_fail "events was not rewritten to info"
		return
	}
	grep -qE 'log\.add_output = "(errors|events|debug_trace)"' "${rc}" && {
		_fail "new log groups still present on 0.15.7"
		return
	}
	_rc_patch "${rc}" "0.16.23"
	grep -qE '^log\.add_output = "info", "log"$' "${rc}" || {
		_fail "0.16.23 should keep old log groups"
		return
	}
	_ok "sync_log_groups reverse"
}

test_forward_deprecated_aliases() {
	local rc="${TMP}/aliases.rc"
	cat >"${rc}" <<'EOF'
bind = 127.0.0.1
ip = 127.0.0.1
dht = disable
max_memory_usage = 512M
dht.port.set = 6881
network.port_open.set = yes
throttle.ip = 1
EOF
	_rc_patch_forward "${rc}"
	grep -qE '^network\.bind_address\.set = 127\.0\.0\.1$' "${rc}" || {
		_fail "bind not converted"
		return
	}
	grep -qE '^network\.local_address\.set = 127\.0\.0\.1$' "${rc}" || {
		_fail "ip not converted"
		return
	}
	grep -qE '^dht\.mode\.set = disable$' "${rc}" || {
		_fail "dht not converted"
		return
	}
	grep -qE '^pieces\.memory\.max\.set = 512M$' "${rc}" || {
		_fail "max_memory_usage not converted"
		return
	}
	grep -qE '^dht\.override_port\.set = 6881$' "${rc}" || {
		_fail "dht.port.set not converted"
		return
	}
	grep -qE 'network\.port_open\.set|throttle\.ip' "${rc}" && {
		_fail "removed commands still present"
		return
	}
	_ok "forward deprecated aliases"
}

test_fdatasync_inject_on_reverse() {
	local rc="${TMP}/fda.rc"
	printf 'session.path.set = /s\nsession.use_lock.set = yes\n' >"${rc}"
	_rc_ensure_session_fdatasync "${rc}"
	grep -qF "${_RC_FDATASYNC_MARKER}" "${rc}" || {
		_fail "marker not injected"
		return
	}
	grep -qE '^system\.files\.session\.fdatasync\.set = 0$' "${rc}" || {
		_fail "fdatasync line not injected"
		return
	}
	# After session.path.set
	awk '
		/session\.path\.set/ { saw=1; next }
		saw && /fdatasync\.set/ { ok=1 }
		END { exit ok ? 0 : 1 }
	' "${rc}" || {
		_fail "fdatasync not after session.path.set"
		return
	}
	_rc_ensure_session_fdatasync "${rc}"
	local n
	n="$(grep -cE '^[[:space:]]*system\.files\.session\.fdatasync\.set' "${rc}" || true)"
	[[ "${n}" -eq 1 ]] || {
		_fail "ensure duplicated fdatasync (n=${n})"
		return
	}
	_ok "fdatasync inject on reverse"
}

test_fdatasync_preserves_user_value() {
	local rc="${TMP}/fda_user.rc"
	printf 'session.path.set = /s\nsystem.files.session.fdatasync.set = 1\n' >"${rc}"
	_rc_ensure_session_fdatasync "${rc}"
	grep -qE '^system\.files\.session\.fdatasync\.set = 1$' "${rc}" || {
		_fail "user fdatasync=1 was overwritten"
		return
	}
	! grep -qF "${_RC_FDATASYNC_MARKER}" "${rc}" || {
		_fail "marker should not be added when user already set fdatasync"
		return
	}
	_ok "fdatasync preserves user value"
}

test_fdatasync_drop_on_forward() {
	local rc="${TMP}/fda_fwd.rc"
	printf 'session.path.set = /s\n%s\n%s\nsystem.daemon.set = false\n' \
		"${_RC_FDATASYNC_MARKER}" "${_RC_FDATASYNC_LINE}" >"${rc}"
	_rc_drop_managed_fdatasync "${rc}"
	! grep -qF "${_RC_FDATASYNC_MARKER}" "${rc}" || {
		_fail "marker still present after drop"
		return
	}
	! grep -q 'fdatasync' "${rc}" || {
		_fail "managed fdatasync still present after drop"
		return
	}
	grep -q 'system.daemon.set = false' "${rc}" || {
		_fail "unrelated line removed"
		return
	}
	_ok "fdatasync drop on forward"
}

test_fdatasync_roundtrip() {
	local rc="${TMP}/fda_rt.rc"
	cp "${APP_DIR}/.rtorrent.rc.tpl" "${rc}"
	sed -i -e 's|{{USERNAME}}|alice|g' -e 's|{{PORT_RANGE}}|1-1|g' \
		-e 's|{{DATA_DIR}}|/d|g' -e 's|{{DOWNLOADS_DIR}}|/dl|g' \
		-e 's|{{LOGS_DIR}}|/l|g' -e 's|{{SESSION_DIR}}|/s|g' -e 's|{{WATCH_DIR}}|/w|g' "${rc}"
	_rc_patch_reverse "${rc}"
	grep -qE '^system\.files\.session\.fdatasync\.set = 0$' "${rc}" || {
		_fail "reverse did not inject fdatasync"
		return
	}
	_rc_patch_forward "${rc}"
	! grep -q 'fdatasync' "${rc}" || {
		_fail "forward left managed fdatasync behind"
		return
	}
	_ok "fdatasync roundtrip"
}

test_harden_scgi_downgrades_preload_and_drops_noisy_logs() {
	local rc="${TMP}/harden.rc"
	cat >"${rc}" <<'EOF'
pieces.preload.type.set = 2
log.add_output = "info", "log"
log.add_output = "debug", "log"
log.add_output = "warn", "log"
log.add_output = "connection", "log"
pieces.preload.type.set = 1
EOF
	_rc_harden_scgi_responsiveness "${rc}"
	grep -qE '^pieces\.preload\.type\.set = 0$' "${rc}" || {
		_fail "preload 2 was not downgraded to 0"
		return
	}
	grep -qE '^pieces\.preload\.type\.set = 1$' "${rc}" || {
		_fail "preload 1 should be left alone"
		return
	}
	grep -qE 'log\.add_output = "debug"' "${rc}" && {
		_fail "debug log channel should be removed"
		return
	}
	grep -qE 'log\.add_output = "connection"' "${rc}" && {
		_fail "connection log channel should be removed"
		return
	}
	grep -qE 'log\.add_output = "info"' "${rc}" || {
		_fail "info log channel should remain"
		return
	}
	_ok "harden scgi responsiveness"
}

test_template_scgi_safe_defaults() {
	grep -qE '^pieces\.preload\.type\.set = 0$' "${APP_DIR}/.rtorrent.rc.tpl" || {
		_fail "template preload must be 0"
		return
	}
	grep -qE '^[[:space:]]*log\.add_output[[:space:]]*=[[:space:]]*"(debug|debug_trace|connection)"' \
		"${APP_DIR}/.rtorrent.rc.tpl" && {
		_fail "template must not enable debug/connection logs"
		return
	}
	grep -qE '^log\.add_output = "errors", "log"$' "${APP_DIR}/.rtorrent.rc.tpl" || {
		_fail "template must log errors"
		return
	}
	grep -qE '^log\.add_output = "events", "log"$' "${APP_DIR}/.rtorrent.rc.tpl" || {
		_fail "template must log events"
		return
	}
	grep -qE 'log\.add_output = "(info|warn|error|critical)"' "${APP_DIR}/.rtorrent.rc.tpl" && {
		_fail "template must not use pre-0.16.26 log groups"
		return
	}
	_ok "template scgi-safe defaults"
}

test_rc_is_modern_success
test_rc_is_modern_failure
test_patch_forward_success
test_patch_forward_idempotent
test_patch_forward_failure_missing_file
test_patch_reverse_success
test_patch_reverse_idempotent
test_floor_max_open_success
test_floor_max_open_failure_leaves_http
test_port_range_from_rc_success
test_port_range_from_rc_failure_missing
test_sync_port_range_success
test_sync_port_range_failure_empty
test_dialect_changed
test_log_dialect_changed
test_sync_log_groups_forward
test_sync_log_groups_reverse
test_forward_deprecated_aliases
test_fdatasync_inject_on_reverse
test_fdatasync_preserves_user_value
test_fdatasync_drop_on_forward
test_fdatasync_roundtrip
test_harden_scgi_downgrades_preload_and_drops_noisy_logs
test_template_scgi_safe_defaults

if [[ "${FAILS}" -ne 0 ]]; then
	echo "${FAILS} test(s) failed" >&2
	exit 1
fi
echo "All rtorrent rc conversion tests passed."
