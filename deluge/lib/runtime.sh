#!/usr/bin/env bash
# Deluge theme deploy, venv deps, WebUI hash, and core.conf bootstrap.

readonly DELUGE_BINARY_FAMILY="${DELUGE_BINARY_FAMILY:-deluge}"

deluge_deploy_theme() {
	local vendor_root="$1"
	local tmp dest="${install_dir}/krate-theme" src
	: "${vendor_root}"
	tmp="$(mktemp -d /tmp/krate-deluge-theme.XXXXXX)"
	if ! zenfw::git::folder::download "${tmp}" "krate-apps/extensions" "main" "deluge/themes"; then
		echo "deluge: Krate theme download skipped" >&2
		rm -rf "${tmp}"
		return 0
	fi
	src="${tmp}/extensions/deluge/themes"
	rm -rf "${dest}"; mkdir -p "${dest}"
	zenfw::fs::copy "${src}" "${dest}"
	rm -f "${dest}/meta.yaml"
	rm -rf "${dest}/.git" "${dest}/.github"
	zenfw::permission::read_exec::set "${dest}" "${username}" "${username}"
	install -d -m 0755 "/home/${username}/.krate/extensions"
	printf '%s\n' "theme-deluge-krate" > "/home/${username}/.krate/extensions/theme-deluge-krate"
	rm -rf "${tmp}"
}

deluge_install_venv_deps() {
	zenfw::workspace::user::run "${username}" "${install_dir}" "uv pip install -r requirements.txt" || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.deluge.uv_pip_install_requirements_txt_failed_in" "${app_name}" "${install_dir}")" >&2
		return 1
	}
	zenfw::workspace::user::run "${username}" "${install_dir}" "uv pip install 'Pillow>=9.0.0' --only-binary :all:" || {
		printf '%s\n' "$(zenfw::intl::trans "lifecycle.error.deluge.uv_pip_install_pillow_failed_in" "${app_name}" "${install_dir}")" >&2
		return 1
	}
}

deluge_webui_sha1() {
	"${install_dir}/.venv/bin/python" - "$2" "$1" <<'PY'
import hashlib, sys
s = hashlib.sha1()
s.update(sys.argv[1].encode())
s.update(sys.argv[2].encode())
print(s.hexdigest())
PY
}

deluge_bootstrap_core_conf() {
	local config_dir="$1" pythonpath="$2" vendor_ld="$3" vendor_root="$4"
	local python_bin="${install_dir}/.venv/bin/python" deluged_bin="${vendor_root}/usr/bin/deluged"
	local log_file bootstrap_pid waited msg
	[[ -f "${config_dir}/core.conf" ]] && return 0
	log_file="$(mktemp "${TMPDIR:-/tmp}/deluge-bootstrap.XXXXXX")"
	setsid runuser -u "${username}" -- env \
		PYTHONPATH="${pythonpath}" LD_LIBRARY_PATH="${vendor_ld}" PYTHONWARNINGS="ignore::UserWarning" \
		"${python_bin}" "${deluged_bin}" -c "${config_dir}" -d </dev/null >"${log_file}" 2>&1 &
	bootstrap_pid=$!
	waited=0
	while [[ ! -f "${config_dir}/core.conf" && waited -lt 45 ]]; do
		kill -0 "${bootstrap_pid}" 2>/dev/null || break
		sleep 1
		waited=$((waited + 1))
	done
	kill -- "-${bootstrap_pid}" 2>/dev/null || true
	kill "${bootstrap_pid}" 2>/dev/null || true
	wait "${bootstrap_pid}" 2>/dev/null || true
	pkill -u "${username}" -f "${deluged_bin}.*-c ${config_dir}" 2>/dev/null || true
	if [[ ! -f "${config_dir}/core.conf" ]]; then
		msg="$(zenfw::intl::trans "lifecycle.error.deluge.core_conf_not_created" "${app_name}" "${config_dir}" || true)"
		[[ -n "${msg}" && "${msg}" != "lifecycle.error.deluge.core_conf_not_created" ]] || msg="${app_name}: deluged did not create ${config_dir}/core.conf."
		printf '%s\n' "${msg}" >&2
		[[ -s "${log_file}" ]] && cat "${log_file}" >&2
		rm -f "${log_file}"
		return 1
	fi
	rm -f "${log_file}"
}
