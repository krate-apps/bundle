#!/usr/bin/env bash
# Mix/Hex compile and optional pnpm asset build for Midarr.

midarr_build() {
	local mix_cmd package f
	mkdir -p "/home/${username}/.mix" "/home/${username}/.hex"
	zenfw::permission::read_exec::set "/home/${username}/.mix" "${username}" "${username}"
	zenfw::permission::read_exec::set "/home/${username}/.hex" "${username}" "${username}"
	mix_cmd="export MIX_HOME='/home/${username}/.mix' HEX_HOME='/home/${username}/.hex' MIX_ENV=prod; export PATH=\"\$PATH\";"
	zenfw::workspace::user::run "${username}" "${install_dir}" \
		"${mix_cmd} mix local.hex --force && mix local.rebar --force" || \
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.midarr.mix_local_hex_rebar_failed" "${app_name}")"
	zenfw::workspace::user::run "${username}" "${install_dir}" "${mix_cmd} mix deps.get" || \
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.midarr.mix_deps_get_failed" "${app_name}")"
	if [[ -f "${install_dir}/assets/package.json" ]]; then
		printf '%s\n' 'engine-strict=false' 'fund=false' 'audit=false' \
			'use-node-version=22.19.0' 'manage-package-manager-versions=true' \
			>"${install_dir}/assets/.npmrc"
		package="${install_dir}/assets/package.json"
		if ! grep -q '"krate:ready"' "${package}"; then
			if grep -q '"scripts"[[:space:]]*:' "${package}"; then
				sed -i 's/"scripts"[[:space:]]*:[[:space:]]*{/"scripts": {\n    "krate:ready": "true",/' "${package}"
			else
				sed -i '/"dependencies"[[:space:]]*:/i\  "scripts": {"krate:ready": "true"},' "${package}"
			fi
		fi
		zenfw::workspace::pnpm::prepare "${username}"
		zenfw::workspace::node::build "${install_dir}/assets" "${username}" krate:ready \
			"PNPM_HOME=/home/${username}/.local/share/pnpm CI=true" || true
	fi
	shopt -s nullglob
	for f in "${install_dir}/mix.exs" "${install_dir}/config/"*.exs; do
		[[ -f "${f}" ]] && sed -i -e 's/cmd: "npm"/cmd: "pnpm"/g' -e 's/\bnpm install\b/pnpm install/g' \
			-e 's/\bnpm run\b/pnpm run/g' "${f}" || true
	done
	shopt -u nullglob
	mix_cmd+=" export PATH='/usr/local/bin:/home/${username}/.local/share/pnpm:/usr/bin:/bin';"
	pkill -u "${username}" -f 'mix (deps.compile|compile|assets)' 2>/dev/null || true
	pkill -u "${username}" -f 'rebar3' 2>/dev/null || true
	sleep 1
	rm -f "${install_dir}/_build/.lock" "${install_dir}/_build/prod/.lock" 2>/dev/null || true
	zenfw::workspace::user::run "${username}" "${install_dir}" \
		"set -euo pipefail; ${mix_cmd} mix deps.compile; mix assets.deploy || true; mix compile" || \
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.midarr.mix_compile_failed" "${app_name}")"
	zenfw::permission::read_exec::set "${install_dir}" "${username}" "${username}"
}
