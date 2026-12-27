#!/usr/bin/env bash
# Resolve Emby's listen port and wait until /System/Info/Public returns JSON.

emby_resolve_port() {
	local port system_xml="${data_dir}/config/system.xml"
	port="${default_port}"
	if [[ -z "${port}" || "${port}" == "0" ]]; then
		port="$(zenfw::software::port::digits "$(zenfw::fs::env::get "${env_file}" PORT optional)" 2>/dev/null || true)"
	fi
	if [[ -z "${port}" || "${port}" == "0" ]] && [[ -f "${system_xml}" ]]; then
		port="$(sed -n 's:.*<HttpServerPortNumber>\([0-9]*\)</HttpServerPortNumber>.*:\1:p' "${system_xml}" | head -1)"
	fi
	[[ -n "${port}" && "${port}" != "0" ]] || port="${service_default_port}"
	printf '%s' "${port}"
}

emby_wait_api_ready() {
	local url="$1" info start now port
	port="$(emby_resolve_port)"
	if zenfw::vpn::route get "${app_name}" "${username}" >/dev/null 2>&1; then
		zenfw::vpn::route wait-listen "${app_name}" "${username}" "${port}" 120 >/dev/null 2>&1 || true
		url="http://127.0.0.1:${port}"
	fi
	start=$(date +%s)
	info=""
	while :; do
		now=$(date +%s)
		(( now - start < 300 )) || break
		if zenfw::vpn::route get "${app_name}" "${username}" >/dev/null 2>&1; then
			info="$(zenfw::vpn::route exec "${app_name}" "${username}" -- \
				curl -4 -fsS --connect-timeout 2 --max-time 5 \
				"${url}/System/Info/Public" 2>/dev/null || true)"
		else
			info="$(zenfw::request::app::get "${url}/System/Info/Public" false 2>/dev/null || true)"
		fi
		[[ -n "${info}" ]] && grep -qE '"(Version|ServerName)"' <<< "${info}" &&
			! grep -qiE '<html|still starting' <<< "${info}" && break
		info=""
		sleep 2
	done
	[[ -n "${info}" ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.api_not_ready" "${app_name}" "${url}")" >&2
		return 1
	}
	printf '%s' "${info}"
}
