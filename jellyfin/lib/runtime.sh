#!/usr/bin/env bash
# Jellyfin Caddy fragment, API wait, wizard, and playback key.

jellyfin_proxy_generate() {
	local caddy_fragment_path port base route_tag
	port="${default_port}"
	base="${url_base%/}"
	route_tag="${username}_${app_name}"
	caddy_fragment_path="$(proxy_caddy_fragment_path)"
	mkdir -p "$(dirname "${caddy_fragment_path}")"
	[[ -f "${app_dir}/jellyfin.caddy.tpl" ]] || {
		zenfw::proxy::generate "${app_name}" "${port}" "${url_base}" true "${username}"
		return
	}
	sed \
		-e "s|{{BASE}}|${base}|g" \
		-e "s|{{PORT}}|${port}|g" \
		-e "s|{{ROUTE_TAG}}|${route_tag}|g" \
		"${app_dir}/jellyfin.caddy.tpl" >"${caddy_fragment_path}"
	chmod 644 "${caddy_fragment_path}"
	if zenfw::verify::command caddy; then
		caddy fmt --overwrite "${caddy_fragment_path}" >/dev/null 2>&1 || true
		chmod 644 "${caddy_fragment_path}"
		caddy validate -c /etc/caddy/Caddyfile >/dev/null 2>&1 || true
		caddy reload -c /etc/caddy/Caddyfile >/dev/null 2>&1 || true
	fi
}

jellyfin_playback_key_from_list() {
	KEYS_JSON="$1" APP_LABEL="$2" python3 "${app_dir}/lib/playback_key.py"
}

jellyfin_verify_users_api() {
	local url="$1" users_public deadline
	deadline=$(( $(date +%s) + 60 ))
	while (( $(date +%s) < deadline )); do
		users_public="$(zenfw::request::app::get "${url}/Users/Public" false 2>/dev/null || true)"
		if [[ -n "${users_public}" ]] && grep -qE '^\[|"Id"|"Name"' <<< "${users_public}" &&
			! grep -qiE '<html|error|exception' <<< "${users_public}"; then
			return 0
		fi
		sleep 3
	done
	printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.admin_user_not_configured" "${app_name}" "${username}")" >&2
	return 1
}

jellyfin_wait_api() {
	local url="$1" info deadline
	deadline=$(( $(date +%s) + 120 ))
	while (( $(date +%s) < deadline )); do
		info="$(zenfw::request::app::get "${url}/System/Info/Public" false 2>/dev/null || true)"
		if [[ -n "${info}" ]] && grep -qE '"(Version|ServerName)"' <<< "${info}" && ! grep -qiE '<html|still starting' <<< "${info}"; then
			printf '%s' "${info}"
			return 0
		fi
		sleep 5
	done
	printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.api_not_ready" "${app_name}" "${url}")" >&2
	return 1
}
