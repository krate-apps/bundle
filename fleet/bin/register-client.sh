#!/usr/bin/env bash
# register-client.sh — register a downloader as a native Fleet client (Settings → Clients).
# Sibling of the Fleet handler. Does not install or start Fleet. Best-effort: exits 0 on soft failures.
#
# Usage: register-client.sh <username> <kind>
# kind: qbittorrent|deluge|transmission|rtorrent|jdownloader|pyload|nzbget|sabnzbd
set -euo pipefail

username="${1:-}"
kind="${2:-}"
[[ -n "${username}" && -n "${kind}" ]] || exit 0

case "${kind}" in
qbittorrent | deluge | transmission | rtorrent | jdownloader | pyload | nzbget | sabnzbd) ;;
*) exit 0 ;;
esac

fleet_env="/home/${username}/.krate/applications/fleet.env"
client_env="/home/${username}/.krate/applications/${kind}.env"
fleet_unit="fleet@${username}.service"
fleet_config="/home/${username}/.config/fleet/config.yaml"
jar=""
url=""
csrf=""

[[ -f "${fleet_env}" ]] || exit 0
systemctl is-active --quiet "${fleet_unit}" || exit 0

export ZENFW_IPC_QUIET=true
systemctl reset-failed krate-zenfw.socket krate-zenfw.service >/dev/null 2>&1 || true
systemctl start krate-zenfw.socket >/dev/null 2>&1 || true
# shellcheck disable=SC1090
source <(zenfw introspect 2>/dev/null) || exit 0

trap 'rm -f "${jar}"' EXIT

port_from_env() {
	local key="${1:?}" val=""
	[[ -f "${client_env}" ]] || return 1
	val="$(zenfw::fs::env::get "${client_env}" "${key}" optional)"
	val="$(zenfw::software::port::digits "${val}" 2>/dev/null || true)"
	[[ -n "${val}" ]] || return 1
	printf '%s' "${val}"
}

client_port() {
	case "${kind}" in
	transmission) port_from_env RPC_PORT ;;
	jdownloader) port_from_env JD_API_PORT ;;
	*) port_from_env PORT ;;
	esac
}

deluge_daemon_port() {
	local conf="/home/${username}/.config/deluge/core.conf" port=""
	if [[ -f "${conf}" ]]; then
		port="$(python3 -c '
import re,sys
text=open(sys.argv[1],encoding="utf-8",errors="ignore").read()
m=re.search(r"[\"'\'']daemon_port[\"'\'']\s*:\s*(\d+)", text)
print(m.group(1) if m else "")
' "${conf}" 2>/dev/null || true)"
	fi
	port="$(zenfw::software::port::digits "${port}" 2>/dev/null || true)"
	[[ -n "${port}" ]] || port="58846"
	printf '%s' "${port}"
}

deluge_localclient_password() {
	local auth="/home/${username}/.config/deluge/auth" line user pass
	[[ -f "${auth}" ]] || return 1
	while IFS= read -r line || [[ -n "${line}" ]]; do
		line="${line%%#*}"
		line="$(printf '%s' "${line}" | tr -d '\r')"
		[[ -n "${line}" ]] || continue
		user="${line%%:*}"
		rest="${line#*:}"
		pass="${rest%%:*}"
		if [[ "${user}" == "localclient" && -n "${pass}" ]]; then
			printf '%s' "${pass}"
			return 0
		fi
	done < "${auth}"
	return 1
}

client_base_url() {
	local port base prefix
	case "${kind}" in
	jdownloader)
		base="$(zenfw::fs::env::get "${client_env}" "JD_API_URL" optional)"
		if [[ -z "${base}" ]]; then
			port="$(client_port)" || return 1
			base="http://127.0.0.1:${port}"
		fi
		printf '%s' "${base}"
		;;
	pyload)
		port="$(client_port)" || return 1
		prefix="/${username}/pyload"
		printf 'http://127.0.0.1:%s%s' "${port}" "${prefix}"
		;;
	deluge)
		# Fleet talks to deluged (daemon RPC), so WebUI can be disabled without breaking Clients.
		port="$(deluge_daemon_port)"
		printf 'deluge://127.0.0.1:%s' "${port}"
		;;
	*)
		port="$(client_port)" || return 1
		printf 'http://127.0.0.1:%s' "${port}"
		;;
	esac
}

fleet_port() {
	local port=""
	[[ -f "${fleet_config}" ]] && port="$(zenfw::yaml::get_key "${fleet_config}" 'listen.port' 2>/dev/null || true)"
	[[ -z "${port}" && -f "${fleet_env}" ]] && port="$(zenfw::fs::env::get "${fleet_env}" "PORT" optional)"
	port="$(zenfw::software::port::digits "${port}" 2>/dev/null || true)"
	[[ -n "${port}" ]] || return 1
	printf '%s' "${port}"
}

api() {
	local method="${1:?}" path="${2:?}" body="${3:-}"
	if [[ -n "${body}" ]]; then
		curl -fsS -c "${jar}" -b "${jar}" -H 'Content-Type: application/json' \
			-H "X-CSRF-Token: ${csrf}" -X "${method}" -d "${body}" "${url}${path}"
	else
		curl -fsS -c "${jar}" -b "${jar}" -H 'Content-Type: application/json' \
			-H "X-CSRF-Token: ${csrf}" -X "${method}" "${url}${path}"
	fi
}

login() {
	local listen_port pass
	listen_port="$(fleet_port)" || return 1
	pass="$(zenfw::vault::reveal "${username}.fleet" application 2>/dev/null || true)"
	[[ -n "${pass}" ]] || return 1
	url="http://127.0.0.1:${listen_port}"
	zenfw::request::wait::ping "${url}/api/v1/health" 30 500 false || return 1
	jar="$(mktemp)"
	curl -fsS -c "${jar}" -b "${jar}" -H 'Content-Type: application/json' \
		-X POST -d "$(zenfw::json::build username "${username}" password "${pass}")" \
		"${url}/api/v1/auth/login" >/dev/null || return 1
	csrf="$(awk '$6 == "fleet_csrf" { print $7; exit }' "${jar}")"
	[[ -n "${csrf}" ]]
}

register_rtorrent() {
	[[ -f "${fleet_config}" ]] || return 0
	zenfw::yaml::update_key "${fleet_config}" 'rtorrent.address' \
		"unix:///run/krate/user/${username}.rtorrent.sock" || return 0
	zenfw::service::manage restart "${fleet_unit}" || true
}

# All families use the same native gateways API (Settings → Clients).
register_gateway() {
	local base pass payload id="krate-${kind}" display gw_user
	[[ -f "${client_env}" ]] || return 0
	base="$(client_base_url)" || return 0
	pass="$(zenfw::vault::reveal "${username}.${kind}" application 2>/dev/null || true)"
	gw_user="${username}"
	if [[ "${kind}" == "deluge" ]]; then
		gw_user="localclient"
		pass="$(deluge_localclient_password || true)"
		[[ -n "${pass}" ]] || return 0
	fi
	case "${kind}" in
	qbittorrent) display="qBittorrent" ;;
	nzbget) display="NZBGet" ;;
	sabnzbd) display="SABnzbd" ;;
	jdownloader) display="JDownloader" ;;
	pyload) display="pyLoad" ;;
	*) display="${kind^}" ;;
	esac
	payload="$(python3 -c '
import json,sys
kind, name, url, user, password = sys.argv[1:6]
body = {"id":"krate-"+kind,"kind":kind,"name":name,"url":url,"username":user,"enabled":True}
if password:
  body["password"] = password
print(json.dumps(body))
' "${kind}" "${display}" "${base}" "${gw_user}" "${pass}")"
	if api GET "/api/v1/gateways" 2>/dev/null | grep -q "\"id\":\"${id}\""; then
		api PUT "/api/v1/gateways/${id}" "${payload}" >/dev/null || true
	else
		api POST "/api/v1/gateways" "${payload}" >/dev/null || true
	fi
	api POST "/api/v1/gateways/${id}/default" >/dev/null || true
}

# --- main ---
if [[ "${kind}" == "rtorrent" ]]; then
	register_rtorrent
	exit 0
fi

login || exit 0
register_gateway
exit 0
