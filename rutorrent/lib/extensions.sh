#!/usr/bin/env bash
# Download pack plugins and the Krate theme folder, then apply flattened patches.

rutorrent_copy_pack() {
	local src="$1" dest="$2"
	rm -rf "${dest:?}"
	mkdir -p "${dest}"
	zenfw::fs::copy "${src}" "${dest}"
	rm -f "${dest}/meta.yaml"
	rm -rf "${dest}/.git" "${dest}/.github"
}

rutorrent_mark_addon() {
	local id="$1"
	install -d -m 0755 /var/lib/krate/extensions
	printf '%s\n' "${id}" > "/var/lib/krate/extensions/${id}"
}

rutorrent_download_pack() {
	local pack="$1" tmp="$2"
	zenfw::git::folder::download "${tmp}" "krate-apps/extensions" "main" "${pack}"
}

rutorrent_deploy_extensions() {
	local dest="${RUTORRENT_APP}/plugins"
	local themes="${RUTORRENT_APP}/plugins/theme/themes"
	local tmp entry name patch_file plugin pdir candidate best child
	install -d "${dest}" "${themes}"
	tmp="$(mktemp -d /tmp/krate-rt-ext.XXXXXX)"
	if ! rutorrent_download_pack "rutorrent/ext" "${tmp}"; then
		echo "rutorrent: failed to download plugin packs" >&2
		rm -rf "${tmp}"
		return 1
	fi
	for entry in "${tmp}/extensions/rutorrent/ext"/*/; do
		[[ -d "${entry}" ]] || continue
		name="$(basename "${entry}")"
		[[ -f "${entry}plugin.info" || -f "${entry}init.php" || -f "${entry}init.js" ]] || continue
		rutorrent_copy_pack "${entry%/}" "${dest}/${name}"
		rutorrent_mark_addon "ext-rutorrent-${name}"
	done
	rm -rf "${tmp}"
	tmp="$(mktemp -d /tmp/krate-rt-theme.XXXXXX)"
	if rutorrent_download_pack "rutorrent/themes/Krate" "${tmp}"; then
		rutorrent_copy_pack "${tmp}/extensions/rutorrent/themes/Krate" "${themes}/Krate"
		rutorrent_mark_addon "theme-rutorrent-krate"
	else
		echo "rutorrent: Krate theme pack download skipped" >&2
	fi
	rm -rf "${tmp}"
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
