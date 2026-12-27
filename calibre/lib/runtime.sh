#!/usr/bin/env bash
# Calibre listen port, HTTP wait, and settings-table wait.

calibre_fail() {
	printf '%s\n' "$(zenfw::intl::trans "$1" "${app_name}" "${2:-}")" >&2
}

calibre_listen_port() {
	local port="${default_port}"
	if [[ -z "${port}" || "${port}" == "0" ]]; then
		port="$(zenfw::software::port::digits "$(zenfw::fs::env::get "${env_file}" "CALIBRE_PORT" optional)" 2>/dev/null || true)"
	fi
	printf '%s' "${port}"
}

calibre_wait_http() {
	local port="${1:?}" _i code
	for _i in $(seq 1 30); do
		code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 "http://127.0.0.1:${port}/" || true)"
		[[ -n "${code}" && "${code}" != "000" ]] && return 0
		sleep 1
	done
	return 1
}

calibre_wait_settings() {
	local settings_db="$1" default_port="$2" _i
	for _i in $(seq 1 30); do
		if [[ -f "${settings_db}" ]] && sqlite3 -cmd ".timeout 5000" "${settings_db}" "SELECT 1 FROM settings LIMIT 1;" >/dev/null 2>&1; then
			return 0
		fi
		sleep 1
	done
	calibre_fail "lifecycle.error.calibre.web_ui_did_not_become_ready" "${default_port}"
	return 1
}
