qbt_resolve_slot() {
	local mode="$1" from_slot current_major requested_major
	if [[ "${mode}" == "add" ]]; then
		zenfw::binary::slot::resolve "${QBITTORRENT_BINARY_FAMILY}" "${username}" 0
		return 0
	fi
	from_slot="$(zenfw::binary::current "${QBITTORRENT_BINARY_FAMILY}" --user "${username}" 2>/dev/null || true)"
	if [[ -n "${ZEN_SOFT_BINARY_SLOT:-}" ]]; then
		zenfw::binary::slot::resolve "${QBITTORRENT_BINARY_FAMILY}" "${username}" 0
		return 0
	fi
	current_major="v2"
	[[ "${from_slot}" == *"-lt-1."* || "${from_slot}" == *"_lt_1."* ]] && current_major="v1"
	requested_major="${ZEN_SOFT_LIBTORRENT:-${current_major}}"
	requested_major="${requested_major,,}"
	[[ "${requested_major}" == "v1" || "${requested_major}" == "1" ]] && requested_major="v1"
	[[ "${requested_major}" == "v1" ]] || requested_major="v2"
	if [[ -n "${from_slot}" && "${requested_major}" != "${current_major}" ]]; then
		zenfw::binary::slot::resolve "${QBITTORRENT_BINARY_FAMILY}" "${username}" 0
		return 0
	fi
	zenfw::binary::slot::resolve "${QBITTORRENT_BINARY_FAMILY}" "${username}" 1
}

qbt_align_conf_layout() {
	local slot="$1" conf version profile layout
	profile="$(app::cfg install.layout.config_dir)"
	conf="${profile}/qBittorrent/config/qBittorrent.conf"
	[[ -f "${conf}" ]] || return 0
	version="${slot}"
	[[ "${slot}" =~ ^([0-9]+\.[0-9]+(\.[0-9]+)?) ]] && version="${BASH_REMATCH[1]}"
	layout="${app_dir}/lib/conf_layout.py"
	[[ -f "${layout}" ]] || layout="${BASH_SOURCE[0]%/*}/conf_layout.py"
	python3 "${layout}" align --conf "${conf}" --qbt-version "${version}"
}

qbt_refuse_incompatible_v1() {
	local from_slot="$1" to_slot="$2" profile names msg rc=0 from_major="v2" to_major="v2" compat
	[[ "${from_slot}" == *"-lt-1."* || "${from_slot}" == *"_lt_1."* ]] && from_major="v1"
	[[ "${to_slot}" == *"-lt-1."* || "${to_slot}" == *"_lt_1."* ]] && to_major="v1"
	[[ "${from_major}" == "v2" ]] || return 0
	[[ "${to_major}" == "v1" ]] || return 0
	profile="$(app::cfg install.layout.config_dir)"
	[[ -d "${profile}" ]] || return 0
	compat="${app_dir}/lib/torrent_compat.py"
	[[ -f "${compat}" ]] || compat="${BASH_SOURCE[0]%/*}/torrent_compat.py"
	names="$(python3 "${compat}" check-v1 --profile "${profile}")" || rc=$?
	if (( rc == 0 )); then
		return 0
	fi
	if (( rc != 2 )); then
		echo "qbittorrent: could not inspect torrents before switching to libtorrent v1" >&2
		return 1
	fi
	msg="$(zenfw::intl::trans "lifecycle.error.qbittorrent.libtorrent_v1_incompatible" "${username}")"
	if [[ -z "${msg}" || "${msg}" == "lifecycle.error.qbittorrent.libtorrent_v1_incompatible" ]]; then
		msg="qbittorrent: cannot switch ${username} to libtorrent v1 while v2-only or hybrid torrents are present."
	fi
	printf '%s\n' "${msg}" >&2
	printf '%s\n' "${names}" >&2
	return 1
}
