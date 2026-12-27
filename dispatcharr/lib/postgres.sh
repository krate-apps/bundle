#!/usr/bin/env bash
# Allow the Dispatcharr role over unix sockets and same-machine TCP.

dispatcharr_ensure_pg_hba() {
	local role="${1:?}" hba auth_method tmp marker
	marker="# krate-dispatcharr ${role}"
	hba="$(runuser -u postgres -- psql -tAc 'SHOW hba_file' 2>/dev/null | tr -d '[:space:]')"
	[[ -n "${hba}" && -f "${hba}" ]] || return 0
	auth_method="$(runuser -u postgres -- psql -tAc 'SHOW password_encryption' 2>/dev/null | tr -d '[:space:]')"
	case "${auth_method}" in
	scram-sha-256 | md5) ;;
	*) auth_method="scram-sha-256" ;;
	esac
	grep -qF "${marker}" "${hba}" 2>/dev/null && return 0
	tmp="$(mktemp)"
	{
		printf '%s\n' "${marker}"
		printf 'local\tall\t%s\t%s\n' "${role}" "${auth_method}"
		printf 'host\tall\t%s\t127.0.0.1/32\t%s\n' "${role}" "${auth_method}"
		printf 'host\tall\t%s\t::1/128\t%s\n' "${role}" "${auth_method}"
		printf 'host\tall\t%s\tsamehost\t%s\n' "${role}" "${auth_method}"
		printf '\n'
		cat "${hba}"
	} >"${tmp}"
	cat "${tmp}" >"${hba}"
	rm -f "${tmp}"
	runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q -c 'SELECT pg_reload_conf();' >/dev/null
}

dispatcharr_stamp_version() {
	local installed="" fallback=""
	installed="$(sed -n "s/^__version__ = '\\([^']*\\)'.*/\\1/p" "${install_dir}/version.py" 2>/dev/null | head -n 1 || true)"
	if [[ ! "${installed}" =~ ^v?[0-9]+\.[0-9] ]]; then
		fallback="$(git ls-remote --tags --refs "https://github.com/${app_repo}.git" \
			| awk -F/ '{print $NF}' | grep -E '^v?[0-9]' | sort -V | tail -1 || true)"
		installed="${fallback}"
	fi
	[[ -n "${installed}" ]] || return 0
	app::write_version "${installed}" || true
}
