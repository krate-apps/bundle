#!/usr/bin/env bash
# Complete the Jellyfin startup wizard and store a playback API key.

jellyfin_wizard() {
	local url="${1:-http://127.0.0.1:${service_default_port}${url_base}}"
	local system_xml="${data_dir}/config/system.xml"
	local info config_json user_json remote_json playback_key app_label="krate-${app_name}-${username}"
	local jellyfin_db="${data_dir}/data/jellyfin.db" admin_token auth_response deadline wizard_rc keys_response
	info="$(jellyfin_wait_api "${url}")" || return 1
	if [[ ! -f "${system_xml}" ]] || ! grep -q '<IsStartupWizardCompleted>true</IsStartupWizardCompleted>' "${system_xml}" 2>/dev/null; then
		if ! grep -Eq '"StartupWizardCompleted"[[:space:]]*:[[:space:]]*true' <<< "${info:-}"; then
			config_json="$(zenfw::json::build \
				ServerName "${instance_name}" \
				UICulture "${ZEN_LOCALE_TAG:-en-US}" \
				MetadataCountryCode "${ZEN_LOCALE_COUNTRY_CODE:-US}" \
				PreferredMetadataLanguage "${ZEN_LOCALE_SHORT_CODE:-en}")"
			user_json="$(zenfw::json::build Name "${username}" Password "${user_password}")"
			remote_json='{"EnableRemoteAccess":true,"EnableAutomaticPortMapping":false}'
			wizard_rc=0
			set +e
			zenfw::request::app::save "${url}/Startup/Configuration" "POST" "${config_json}" false || wizard_rc=1
			zenfw::request::app::get "${url}/Startup/User" false || wizard_rc=1
			zenfw::request::app::save "${url}/Startup/User" "POST" "${user_json}" false || wizard_rc=1
			zenfw::request::app::save "${url}/Startup/Configuration" "POST" "${config_json}" false || wizard_rc=1
			info="$(zenfw::request::app::get "${url}/Startup/User" false 2>/dev/null)" || wizard_rc=1
			zenfw::request::app::save "${url}/Startup/RemoteAccess" "POST" "${remote_json}" false || wizard_rc=1
			zenfw::request::app::save "${url}/Startup/Complete" "POST" '{}' false || wizard_rc=1
			set -e
			if (( wizard_rc != 0 )); then
				printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.wizard_request_failed" "${app_name}")" >&2
				return 1
			fi
			if [[ "${info:-}" != *"\"Name\":\"${username}\""* && "${info:-}" != *"\"name\":\"${username}\""* ]]; then
				printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.admin_user_not_configured" "${app_name}" "${username}")" >&2
				return 1
			fi
			[[ -f "${system_xml}" ]] && grep -q '<IsStartupWizardCompleted>true</IsStartupWizardCompleted>' "${system_xml}" 2>/dev/null || {
				printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.startup_wizard_flag_missing" "${app_name}")" >&2
				return 1
			}
		fi
	fi
	jellyfin_verify_users_api "${url}" || return 1
	playback_key=""
	for _pass in 1 2; do
		deadline=$(( $(date +%s) + 30 ))
		while (( $(date +%s) < deadline )); do
			playback_key="$(KRATE_DATABASE="${jellyfin_db}" zenfw::database::select "AccessToken" ApiKeys "Name = '${app_label}'" "ORDER BY Id DESC LIMIT 1" 2>/dev/null | tr -d '[:space:]' || true)"
			[[ "${playback_key}" =~ ^[a-fA-F0-9]{32}$ ]] && break 2
			playback_key=""
			sleep 2
		done
		(( _pass == 2 )) && break
		auth_response="$(curl -sS -X POST "${url}/Users/AuthenticateByName" \
			-H "Content-Type: application/json" -H "Accept: application/json" \
			-H "Authorization: MediaBrowser Client=\"Krate\", Device=\"Krate\", DeviceId=\"${app_label}\", Version=\"10.0.0\"" \
			-d "$(zenfw::json::build Username "${username}" Pw "${user_password}" | tr -d '\n')" 2>/dev/null || true)"
		admin_token="$(zenfw::json::extract "${auth_response}" AccessToken 2>/dev/null | tr -d '[:space:]' || true)"
		[[ -n "${admin_token}" ]] || {
			printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.admin_auth_failed" "${app_name}")" >&2
			return 1
		}
		keys_response="$(curl -sS -X POST "${url}/Auth/Keys?app=${app_label}" \
			-H "Content-Type: application/json" -H "Accept: application/json" \
			-H "Authorization: MediaBrowser Token=\"${admin_token}\"" -d '{}' 2>/dev/null || true)"
		playback_key="$(zenfw::json::extract "${keys_response}" AccessToken 2>/dev/null | tr -d '[:space:]' || true)"
		[[ "${playback_key}" =~ ^[a-fA-F0-9]{32}$ ]] || {
			keys_response="$(curl -sS "${url}/Auth/Keys" -H "Accept: application/json" \
				-H "Authorization: MediaBrowser Token=\"${admin_token}\"" 2>/dev/null || true)"
			playback_key="$(jellyfin_playback_key_from_list "${keys_response}" "${app_label}" | tr -d '[:space:]')"
		}
		[[ "${playback_key}" =~ ^[a-fA-F0-9]{32}$ ]] && break
		set +e
		API_SERVICE_APIKEY="MediaBrowser Token=\"${admin_token}\"" \
			zenfw::request::app::save "${url}/Auth/Keys?app=${app_label}" "POST" '{}' true "Authorization"
		wizard_rc=$?
		set -e
		(( wizard_rc == 0 )) || {
			printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.playback_api_key_failed" "${app_name}" "${app_label}")" >&2
			sleep 3
			keys_response="$(curl -sS "${url}/Auth/Keys" -H "Accept: application/json" \
				-H "Authorization: MediaBrowser Token=\"${admin_token}\"" 2>/dev/null || true)"
			playback_key="$(jellyfin_playback_key_from_list "${keys_response}" "${app_label}" | tr -d '[:space:]')"
			[[ "${playback_key}" =~ ^[a-fA-F0-9]{32}$ ]] && break
			continue
		}
	done
	[[ -n "${playback_key}" ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.playback_api_key_failed" "${app_name}" "${app_label}")" >&2
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.jellyfin.install_completed_without_playback_api_key_create_69ef77a3" "${app_name}")" >&2
		return 0
	}
	zenfw::vault::save "${username}.${app_name}.playback" "${playback_key}" application
}
