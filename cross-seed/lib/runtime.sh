#!/usr/bin/env bash
# Node runtime link, CLI wrapper, and version stamp for cross-seed.

cross_seed_cli() {
	local node_bin
	node_bin="${install_dir}/node_modules/node/bin/node"
	zenfw::workspace::user::run "${username}" "${install_dir}" \
		"CONFIG_DIR='${data_dir}' HOME='/home/${username}' '${node_bin}' '${install_dir}/node_modules/cross-seed/dist/cmd.js' $*"
}

cross_seed_materialize_node() {
	local candidate resolved dest
	resolved=""
	for candidate in \
		"${install_dir}/node_modules/.bin/node" \
		"${install_dir}/node_modules/node/bin/node" \
		"/home/${username}/.local/share/pnpm/nodejs/current/bin/node" \
		"/home/${username}/.local/share/pnpm/bin/node"
	do
		[[ -e "${candidate}" ]] || continue
		resolved="$(readlink -f "${candidate}" 2>/dev/null || true)"
		[[ -n "${resolved}" && -x "${resolved}" ]] && break
		resolved=""
	done
	[[ -n "${resolved}" ]] || return 1
	dest="${install_dir}/node_modules/node/bin/node"
	mkdir -p "$(dirname "${dest}")"
	zenfw::permission::read_exec::set "${install_dir}/node_modules/node" "${username}" "${username}"
	if [[ "$(readlink -f "${dest}" 2>/dev/null || true)" != "${resolved}" ]]; then
		ln -sfn "${resolved}" "${dest}"
	fi
	zenfw::permission::exec_exec::set "${dest}" "${username}" "${username}"
	zenfw::permission::exec_exec::set "${resolved}" "${username}" "${username}"
}

cross_seed_reclaim_home_cfg() {
	local home_cfg="/home/${username}/.cross-seed" item base
	[[ -d "${home_cfg}" ]] || return 0
	/usr/bin/install -d -m 0755 -o "${username}" -g "${username}" "${data_dir}"
	if [[ ! -f "${data_dir}/config.js" && -f "${home_cfg}/config.js" ]]; then
		while IFS= read -r -d '' item; do
			base="$(basename "${item}")"
			[[ -e "${data_dir}/${base}" ]] && continue
			mv "${item}" "${data_dir}/${base}"
			chown -R "${username}:${username}" "${data_dir}/${base}"
		done < <(find "${home_cfg}" -mindepth 1 -maxdepth 1 -print0)
	fi
	rm -rf "${home_cfg}"
}

cross_seed_write_version() {
	local ver="" pkg="${install_dir}/node_modules/cross-seed/package.json" node_bin
	if [[ -f "${pkg}" ]] && command -v python3 >/dev/null; then
		ver="$(zenfw::json::file::get "${pkg}" version)"
		ver="${ver//$'\r'/}"
	fi
	if [[ -z "${ver}" ]]; then
		node_bin="${install_dir}/node_modules/node/bin/node"
		if [[ -x "${node_bin}" && -f "${install_dir}/node_modules/cross-seed/dist/cmd.js" ]]; then
			ver="$(cross_seed_cli -V 2>/dev/null | head -n1 || true)"
			ver="${ver//$'\r'/}"
		fi
	fi
	app::write_version "${ver}" || true
	cross_seed_reclaim_home_cfg
}
