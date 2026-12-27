#!/usr/bin/env bash
# Claim a Plex server on plex.tv and write the resulting token into Preferences.

plex_extract_claim() {
	local response="$1" key="$2"
	local value=""
	value="$(zenfw::json::extract "${response}" "${key}" 2>/dev/null || true)"
	[[ -n "${value}" ]] && { printf '%s' "${value}"; return 0; }
	printf '%s' "${response}" | sed -n "s/.*${key}=\"\\([^\"]*\\)\".*/\\1/p" | head -n1 || true
}

plex_secure() {
	local public_port response="" auth plex_user plex_mail machine anon custom ip args out rc attempt=0 had_cli=0 msg
	public_port="$(plex_wan_port)"
	: "${config_xml:?plex: missing Preferences path (files.config → config_xml)}"
	[[ -n "${license_key:-}" ]] && had_cli=1
	zenfw::vpn::route get plex "${username}" >/dev/null 2>&1 &&
		{ zenfw::vpn::ensure::route "${app_name}" "${username}" --listen-port "${public_port}" || return 1; }
	[[ -f "${config_xml}" ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.plex.missing_preferences" "${app_name}")" >&2
		return 1
	}
	machine="$(sed -n 's/.*ProcessedMachineIdentifier="\([^"]*\)".*/\1/p' "${config_xml}" | head -n1 || true)"
	anon="$(sed -n 's/.*AnonymousMachineIdentifier="\([^"]*\)".*/\1/p' "${config_xml}" | head -n1 || true)"
	[[ -n "${machine}" ]] || machine="$(command -v uuidgen >/dev/null && uuidgen || cat /proc/sys/kernel/random/uuid 2>/dev/null || true)"
	[[ -n "${anon}" ]] || anon="$(command -v uuidgen >/dev/null && uuidgen || cat /proc/sys/kernel/random/uuid 2>/dev/null || true)"
	for a in ProcessedMachineIdentifier AnonymousMachineIdentifier; do
		grep -q "${a}=" "${config_xml}" || sed -i "s|<Preferences |<Preferences ${a}=\"\" |" "${config_xml}"
	done
	app::update::xml ProcessedMachineIdentifier "${machine}"
	app::update::xml AnonymousMachineIdentifier "${anon}"
	if [[ -z "${license_key:-}" ]]; then
		if [[ "${action:-add}" == "update" ]] ||
			! { [[ -c /dev/tty && -r /dev/tty && -w /dev/tty ]] && tty </dev/tty >/dev/null 2>&1; }; then
			[[ "${action:-add}" != "update" ]] &&
				printf '%s\n' "$(zenfw::intl::trans "lifecycle.hint.plex.claim_deferred" "${app_name}")"
			zenfw::service::manage restart "${service_unit}" 600 || true
			plex_wait_http_ready "${_plex_bind_port}" "/" 120 || true
			return 0
		fi
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.info.plex.claim_prompt" "${app_name}")" >/dev/tty
		while [[ -z "${license_key:-}" ]]; do
			printf 'Plex claim token: ' >/dev/tty
			# shellcheck disable=SC2162
			IFS= read -r license_key </dev/tty || return 1
			license_key="${license_key#"${license_key%%[![:space:]]*}"}"
			license_key="${license_key%"${license_key##*[![:space:]]}"}"
		done
	fi
	while ((attempt < 3)); do
		attempt=$((attempt + 1))
		ip="$(dig +short @1.1.1.1 plex.tv A 2>/dev/null | awk '/^[0-9.]+$/{print; exit}')"
		[[ -z "${ip}" ]] && ip="$(getent ahostsv4 plex.tv 2>/dev/null | awk '{print $1; exit}')"
		args=(-4 -fsS -X POST
			-H "X-Plex-Client-Identifier: ${machine}"
			-H 'X-Plex-Product: Plex Media Server' -H 'X-Plex-Provides: server'
			-H 'X-Plex-Version: 1.1' -H 'X-Plex-Platform: Linux'
			-H 'X-Plex-Device: Linux' -H 'X-Plex-Device-Name: PlexMediaServer')
		[[ -n "${ip}" ]] && args+=(--resolve "plex.tv:443:${ip}" --resolve "plex.tv:80:${ip}")
		set +e
		if zenfw::vpn::route get plex "${username}" >/dev/null 2>&1; then
			out="$(zenfw::vpn::route exec plex "${username}" -- curl "${args[@]}" \
				"https://plex.tv/api/claim/exchange?token=${license_key}" 2>&1)"
		else
			out="$(curl "${args[@]}" "https://plex.tv/api/claim/exchange?token=${license_key}" 2>&1)"
		fi
		rc=$?
		set -e
		response="${out}"
		((rc == 0)) && [[ -n "${response}" ]] && break
		msg="$(zenfw::intl::trans "lifecycle.error.plex.claim_failed" "${app_name}")"
		printf '%s\n%s\n' "${msg}" "${response}" >/dev/tty 2>/dev/null || printf '%s\n%s\n' "${msg}" "${response}" >&2
		((attempt >= 3)) && return 1
		((had_cli)) && ! { [[ -c /dev/tty && -r /dev/tty && -w /dev/tty ]] && tty </dev/tty >/dev/null 2>&1; } && return 1
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.info.plex.claim_retry" "${app_name}")" >/dev/tty
		license_key=""
		while [[ -z "${license_key:-}" ]]; do
			printf 'Plex claim token: ' >/dev/tty
			# shellcheck disable=SC2162
			IFS= read -r license_key </dev/tty || return 1
			license_key="${license_key#"${license_key%%[![:space:]]*}"}"
			license_key="${license_key%"${license_key##*[![:space:]]}"}"
		done
		had_cli=0
	done
	zenfw::vpn::route get plex "${username}" >/dev/null 2>&1 &&
		zenfw::vpn::route reconcile >/dev/null 2>&1 || true
	auth="$(plex_extract_claim "${response}" authToken)"
	[[ -z "${auth}" ]] && auth="$(zenfw::json::extract "${response}" authenticationToken 2>/dev/null || true)"
	[[ -z "${auth}" ]] && auth="$(printf '%s' "${response}" | sed -n 's/.*<authentication-token>\([^<]*\)<\/authentication-token>.*/\1/p' | head -n1 || true)"
	[[ -n "${auth}" ]] || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.plex.claim_failed" "${app_name}")" >&2
		return 1
	}
	plex_user="$(plex_extract_claim "${response}" username)"
	plex_mail="$(plex_extract_claim "${response}" email)"
	plex_user="${plex_user:-${email:-${username}}}"
	plex_mail="${plex_mail:-${email}}"
	for a in PlexOnlineToken PlexOnlineUsername PlexOnlineMail PublishServerOnPlexOnlineKey customConnections; do
		grep -q "${a}=" "${config_xml}" || sed -i "s|<Preferences |<Preferences ${a}=\"\" |" "${config_xml}"
	done
	app::update::xml PlexOnlineToken "${auth}"
	app::update::xml PlexOnlineUsername "${plex_user}"
	[[ -n "${plex_mail}" ]] && app::update::xml PlexOnlineMail "${plex_mail}"
	app::update::xml PublishServerOnPlexOnlineKey "1"
	app::update::xml AcceptedEULA "1"
	custom="$(plex_public_url || true)"
	[[ -n "${custom}" ]] && app::update::xml customConnections "${custom}"
	if printf '%s' "${response}" | grep -Eiq 'subscriptionActive[[:space:]]*:[[:space:]]*true|plex.?pass|"subscription"'; then
		app::update::xml ButlerUpdateChannel "8"
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.success.plex.pass_detected" "${app_name}")"
	fi
	app::update::xml FriendlyName "$(plex_server_name)"
	zenfw::permission::read_exec::set "${config_xml}" "${username}" "${username}"
	printf '%s\n' "$(zenfw::intl::trans "lifecycle.success.plex.claimed" "${app_name}")"
	zenfw::service::manage restart "${service_unit}" 600
	plex_wait_http_ready "${_plex_bind_port}" "/" 120 || true
}
