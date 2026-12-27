nextcloud_fetch_archive() {
	local tmpdir="$1" extract_var="$2" base asset archive_url listing name found
	base="$(app::cfg install.release.base)"
	asset="$(app::cfg install.release.asset)"
	if [[ "$(app::release::effective_prerelease)" == "true" ]]; then
		listing="$(curl -fsSL "https://download.nextcloud.com/server/prereleases/")" || {
			rm -rf "${tmpdir}"
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.failed_to_list_nextcloud_prereleases" "${app_name}")"
		}
		name="$(printf '%s\n' "${listing}" | grep -oE 'nextcloud-[0-9]+\.[0-9]+\.[0-9]+(rc|beta|alpha)[0-9]*\.tar\.bz2' | sort -V | tail -n1)"
		[[ -n "${name}" ]] || {
			rm -rf "${tmpdir}"
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.no_nextcloud_prerelease_archive_found" "${app_name}")"
		}
		archive_url="https://download.nextcloud.com/server/prereleases/${name}"
		curl -fsSL -L -o "${tmpdir}/nextcloud.tar.bz2" "${archive_url}" || {
			rm -rf "${tmpdir}"
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.failed_to_download" "${app_name}" "${archive_url}")"
		}
		zenfw::fs::archive::extract "${tmpdir}/nextcloud.tar.bz2" "${tmpdir}/extract" || {
			rm -rf "${tmpdir}"
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.extract_of_nextcloud_prerelease_failed" "${app_name}")"
		}
	else
		[[ -n "${base}" ]] || base="https://download.nextcloud.com/server/releases/"
		[[ -n "${asset}" ]] || asset="latest.tar.bz2"
		app::release::get "${tmpdir}/extract" "url:${base%/}/" "${asset}" >/dev/null || {
			rm -rf "${tmpdir}"
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.failed_to_fetch_nextcloud_stable_release" "${app_name}" "${asset}")"
		}
	fi
	found="${tmpdir}/extract"
	if [[ -f "${found}/occ" ]]; then
		:
	elif [[ -d "${found}/nextcloud" && -f "${found}/nextcloud/occ" ]]; then
		found="${found}/nextcloud"
	else
		found="$(find "${found}" -mindepth 1 -maxdepth 2 -type f -name occ -printf '%h\n' -quit 2>/dev/null || true)"
	fi
	[[ -n "${found}" && -f "${found}/occ" ]] || {
		rm -rf "${tmpdir}"
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.nextcloud.nextcloud_tree_occ_missing_after_extract" "${app_name}")"
	}
	printf -v "${extract_var}" '%s' "${found}"
}
