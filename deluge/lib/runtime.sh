#!/usr/bin/env bash
# Deluge theme deploy, venv deps, WebUI hash, and core.conf bootstrap.

readonly DELUGE_BINARY_FAMILY="${DELUGE_BINARY_FAMILY:-deluge}"
readonly KRATE_APPS_EXTENSIONS="${KRATE_APPS_EXTENSIONS:-/opt/Krate/share/applications/apps-extensions}"

deluge_find_themes_css() {
	local vendor_root="$1" d
	for d in \
		"${vendor_root}/usr/lib/python3/dist-packages/deluge/ui/web/themes/css" \
		"${vendor_root}/usr/lib/python3.13/site-packages/deluge/ui/web/themes/css" \
		"${vendor_root}/usr/lib/python3.12/site-packages/deluge/ui/web/themes/css" \
		"${vendor_root}/usr/lib/python3.11/site-packages/deluge/ui/web/themes/css"; do
		[[ -d "${d}" ]] && { printf '%s\n' "${d}"; return 0; }
	done
	find "${vendor_root}" -type d -path '*/deluge/ui/web/themes/css' 2>/dev/null | head -n1
}

deluge_deploy_theme() {
	local vendor_root="$1"
	local src="${KRATE_APPS_EXTENSIONS}/deluge/themes"
	local dest="${install_dir}/krate-theme" themes_css xtheme web_index
	[[ -f "${src}/plugin.info" || -f "${src}/init.js" ]] || src="${KRATE_APPS_EXTENSIONS}/deluge/theme"
	[[ -f "${src}/plugin.info" || -f "${src}/init.js" ]] || src="${KRATE_APPS_EXTENSIONS}/deluge/themes/Krate"
	[[ -f "${src}/plugin.info" || -f "${src}/init.js" ]] || {
		echo "deluge: Krate theme not found under ${KRATE_APPS_EXTENSIONS}/deluge/themes (skip)" >&2
		return 0
	}
	rm -rf "${dest}"; mkdir -p "${dest}"
	zenfw::fs::copy "${src}" "${dest}"
	zenfw::permission::read_exec::set "${dest}" "${username}" "${username}"
	themes_css="$(deluge_find_themes_css "${vendor_root}")"
	xtheme="${src}/themes/css/xtheme-krate.css"
	[[ -f "${xtheme}" ]] || xtheme="${dest}/themes/css/xtheme-krate.css"
	if [[ -n "${themes_css}" && -f "${xtheme}" ]]; then
		install -d -m 0755 "${themes_css}"
		cp -f "${xtheme}" "${themes_css}/xtheme-krate.css"
	else
		echo "deluge: could not install xtheme-krate.css into vendor WebUI" >&2
	fi
	web_index="$(find "${vendor_root}" -type f -path '*/deluge/ui/web/index.html' 2>/dev/null | head -n1 || true)"
	if [[ -n "${web_index}" && -f "${web_index}" ]] && ! grep -q 'krate-theme/init.js' "${web_index}"; then
		zenfw::fs::copy "${web_index}" "${web_index}.kr-bak"
		# shellcheck disable=SC2016
		sed -i 's|</head>|        <!-- Krate theme -->\n        <link rel="stylesheet" type="text/css" href="${base}krate-theme/style.css"/>\n        <script defer type="text/javascript" src="${base}krate-theme/init.js"></script>\n    </head>|' "${web_index}" \
			|| echo "deluge: could not patch index.html for Krate init" >&2
	fi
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
