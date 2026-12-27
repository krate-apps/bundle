#!/usr/bin/env bash
# Complete the Emby startup wizard and register a Premiere key when present.

emby_auth_header() {
	printf 'MediaBrowser Client="Krate", Device="Krate", DeviceId="%s", Version="4.10.0"' "$1"
}

emby_auth() {
	local url="$1" app_label="$2" auth_response
	auth_response="$(
		curl -sS -X POST "${url}/Users/AuthenticateByName" \
			-H 'Content-Type: application/json' -H 'Accept: application/json' \
			-H "Authorization: $(emby_auth_header "${app_label}")" \
			-d "$(zenfw::json::build Username "${username}" Pw "${user_password}" | tr -d '\n')" 2>/dev/null || true
	)"
	zenfw::json::extract "${auth_response}" AccessToken 2>/dev/null | tr -d '[:space:]'
}

emby_secure() {
	local url info port system_xml config_json user_json remote_json wizard_rc app_label token
	local code payload security_info
	port="$(emby_resolve_port)"
	url="http://127.0.0.1:${port}"
	system_xml="${data_dir}/config/system.xml"
	info="$(emby_wait_api_ready "${url}")" || return 1

	if ! { [[ -f "${system_xml}" ]] &&
		grep -q '<IsStartupWizardCompleted>true</IsStartupWizardCompleted>' "${system_xml}" 2>/dev/null; } &&
		! grep -Eq '"StartupWizardCompleted"[[:space:]]*:[[:space:]]*true' <<< "${info}"; then
		config_json="$(zenfw::json::build \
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
		info="$(zenfw::request::app::get "${url}/Startup/User" false 2>/dev/null)" || wizard_rc=1
		zenfw::request::app::save "${url}/Startup/RemoteAccess" "POST" "${remote_json}" false || wizard_rc=1
		zenfw::request::app::save "${url}/Startup/Complete" "POST" '{}' false || wizard_rc=1
		set -e
		(( wizard_rc == 0 )) || {
			printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.wizard_request_failed" "${app_name}")" >&2
			return 1
		}
		if [[ "${info:-}" != *"\"Name\":\"${username}\""* && "${info:-}" != *"\"name\":\"${username}\""* ]]; then
			app_label="krate-${app_name}-${username}"
			token="$(emby_auth "${url}" "${app_label}")"
			[[ -n "${token}" ]] || {
				printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.admin_user_not_configured" "${app_name}" "${username}")" >&2
				return 1
			}
		fi
		[[ -f "${system_xml}" ]] &&
			grep -q '<IsStartupWizardCompleted>true</IsStartupWizardCompleted>' "${system_xml}" 2>/dev/null || {
			printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.startup_wizard_flag_missing" "${app_name}")" >&2
			return 1
		}
	fi

	if [[ -z "${license_key:-}" ]]; then
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.hint.emby.premiere_not_configured" "${app_name}")"
		_protect
		return 0
	fi

	app_label="krate-${app_name}-${username}"
	token="$(emby_auth "${url}" "${app_label}")"
	[[ -n "${token}" ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.admin_auth_failed" "${app_name}")" >&2
		return 1
	}

	security_info="$(
		curl -sS -H 'Accept: */*' -H "X-Emby-Token: ${token}" \
			"${url}/Plugins/SecurityInfo?reqformat=json" 2>/dev/null || true
	)"
	if [[ "${security_info:-}" == *"\"SupporterKey\":\"${license_key}\""* ]]; then
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.success.emby.premiere_already_configured" "${app_name}")"
		_protect
		return 0
	fi

	payload="$(zenfw::json::build SupporterKey "${license_key}" | tr -d '\n')"
	code="$(
		curl -sS -o /dev/null -w '%{http_code}' -X POST \
			-H 'Content-Type: text/plain' -H 'Accept: */*' -H "X-Emby-Token: ${token}" \
			-d "${payload}" "${url}/Plugins/SecurityInfo?reqformat=json" 2>/dev/null || printf '000'
	)"
	[[ "${code}" =~ ^(200|204)$ ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.emby.premiere_register_failed" "${app_name}" "${code}")" >&2
		return 1
	}
	printf '%s\n' "$(zenfw::intl::trans "lifecycle.success.emby.premiere_configured" "${app_name}")"
	_protect
}
