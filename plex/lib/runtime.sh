#!/usr/bin/env bash
# Plex server name, HTTP wait, WAN port, and public URL helpers.

readonly _plex_bind_port=32400

plex_server_name() {
	local raw="" name=""
	[[ -n "${env_file:-}" && -f "${env_file}" ]] &&
		name="$(sed -n "s/^PLEX_SERVER_NAME=['\"]*\\([^'\"]*\\).*/\\1/p" "${env_file}" | head -n1 || true)"
	if [[ -z "${name}" ]]; then
		raw="$(curl -4 -fsS --connect-timeout 4 \
			'https://pseudorandom.aditsystems.de/containername?separator=-' 2>/dev/null || true)"
		raw="${raw%%$'\n'*}"; raw="${raw//$'\r'/}"
		[[ "${raw}" =~ ^[A-Za-z0-9_-]+$ ]] || raw=""
		[[ -z "${raw}" && -r /etc/krate/environment.d/license.json ]] &&
			raw="$(sed -n 's/.*"friendly_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' /etc/krate/environment.d/license.json | head -n1 || true)"
		raw="${raw:-${instance_name:-Plex}}"
		name="$(printf '%s' "${raw}" | sed 's/[-_]/ /g; s/\b\(.\)/\u\1/g')"
		[[ -n "${env_file:-}" && -n "${name}" ]] &&
			zenfw::fs::env::set "${env_file}" PLEX_SERVER_NAME "${name}" 2>/dev/null || true
	fi
	printf '%s' "${name}"
}

plex_wait_http_ready() {
	local port="$1" path="${2:-/}" timeout_sec="${3:-120}" start now code
	path="${path:-/}"
	[[ "${path}" == /* ]] || path="/${path}"
	if zenfw::vpn::route get plex "${username}" >/dev/null 2>&1; then
		zenfw::vpn::route wait-listen plex "${username}" "${port}" "${timeout_sec}" >/dev/null 2>&1 || true
		start=$(date +%s)
		while :; do
			now=$(date +%s)
			(( now - start < timeout_sec )) || return 1
			code="$(zenfw::vpn::route exec plex "${username}" -- \
				curl -4 -fsS -o /dev/null -w '%{http_code}' --connect-timeout 2 --max-time 5 \
				"http://127.0.0.1:${port}${path}" 2>/dev/null || printf '000')"
			[[ "${code}" =~ ^[23][0-9][0-9]$ ]] && return 0
			sleep 1
		done
	fi
	zenfw::request::wait::ping "http://127.0.0.1:${port}${path}" "${timeout_sec}" 1000 false
}

plex_wan_port() {
	local p="${service_default_port:-${PORT:-}}"
	p="$(zenfw::software::port::digits "${p}" 2>/dev/null || true)"
	if [[ "${p}" =~ ^[1-9][0-9]{0,4}$ ]] && ((p <= 65535)); then
		printf '%s' "${p}"
		return 0
	fi
	printf '%s' "${_plex_bind_port}"
}

plex_public_url() {
	local host="" public_port ph="${proxy_host:-${ZEN_PROXY_HOST:-}}"
	local ub="${url_base:-${ZEN_URL_BASE:-}}"
	public_port="$(plex_wan_port)"
	if [[ -n "${ph}" && "${ub}" == "/" ]]; then
		ph="${ph#https://}"; ph="${ph#http://}"; ph="${ph%%/*}"
		[[ -n "${ph}" ]] && printf 'https://%s' "${ph}" && return 0
	fi
	[[ -r /etc/caddy/environment ]] &&
		host="$(sed -n 's/^[[:space:]]*DOMAIN=//p' /etc/caddy/environment | tail -n1 || true)"
	host="${host//[\"\']/}"
	[[ -n "${host}" ]] || host="$(curl -4 -fsS --connect-timeout 2 https://api.ipify.org 2>/dev/null || true)"
	[[ -n "${host}" ]] || return 0
	printf 'http://%s:%s' "${host}" "${public_port}"
}
