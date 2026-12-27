#!/usr/bin/env bash
# Copy declared ruTorrent plugins and themes, then apply flattened patches.

rutorrent_deploy_extensions() {
	local ext="${KRATE_APPS_EXTENSIONS}/rutorrent" dest="${RUTORRENT_APP}/plugins"
	local themes="${RUTORRENT_APP}/plugins/theme/themes" entry name child patch_file plugin pdir candidate best
	install -d "${dest}" "${themes}"
	for entry in "${ext}/ext"/*/; do
		[[ -d "${entry}" ]] || continue
		name="$(basename "${entry}")"
		if [[ ! -f "${entry}.krate" ]] \
			&& ! grep -qE "^[[:space:]]*target:[[:space:]]*${name}[[:space:]]*$" "${ext}/sources.yaml" 2>/dev/null; then
			echo "rutorrent: skip undeclared extension plugin ${name}" >&2
			continue
		fi
		[[ -f "${entry}plugin.info" || -f "${entry}init.php" || -f "${entry}init.js" ]] || continue
		rm -rf "${dest:?}/${name}"
		zenfw::fs::copy "${entry%/}" "${dest}/${name}"
	done
	for entry in "${ext}/themes"/*/; do
		[[ -d "${entry}" ]] || continue
		if [[ -f "${entry}plugin.info" || -f "${entry}init.js" || -f "${entry}style.css" ]]; then
			name="$(basename "${entry}")"
			rm -rf "${themes:?}/${name}"
			zenfw::fs::copy "${entry%/}" "${themes}/${name}"
			continue
		fi
		for child in "${entry}"*/; do
			[[ -d "${child}" ]] || continue
			name="$(basename "${child}")"
			rm -rf "${themes:?}/${name}"
			zenfw::fs::copy "${child%/}" "${themes}/${name}"
		done
	done
	rm -rf "${dest}/_cloudflare"
	[[ -f "${dest}/diskspace/action.tpl" ]] && zenfw::fs::copy "${dest}/diskspace/action.tpl" "${dest}/diskspace/action.php"
	shopt -s nullglob
	for patch_file in "${app_dir}/patches"/*.patch; do
		name="$(basename "${patch_file}" .patch)"
		plugin=""; best=0
		for candidate in "${dest}"/*/; do
			[[ -d "${candidate}" ]] || continue
			child="$(basename "${candidate}")"
			if [[ "${name}" == "${child}" || "${name}" == "${child}-"* ]] && ((${#child} > best)); then
				plugin="${child}"; best=${#child}
			fi
		done
		[[ -n "${plugin}" ]] || continue
		pdir="${dest}/${plugin}"
		patch -p1 --forward --batch -d "${pdir}" -i "${patch_file}" >/dev/null 2>&1 \
			|| patch -p1 --reverse --dry-run --batch -d "${pdir}" -i "${patch_file}" >/dev/null 2>&1 \
			|| { echo "rutorrent: failed to apply ${patch_file}" >&2; shopt -u nullglob; return 1; }
	done
	shopt -u nullglob
}
