#!/usr/bin/env bash
# Install a portable ffmpeg 8.1+ next to Muxarr when the current copy is older.

muxarr_ffmpeg_ready() {
	local bin="$1" line major minor
	[[ -x "${bin}" && -x "$(dirname "${bin}")/ffprobe" ]] || return 1
	line="$("${bin}" -version 2>/dev/null | head -n1 || true)"
	[[ "${line}" =~ ffmpeg\ version\ n?([0-9]+)\.([0-9]+) ]] || return 1
	major="${BASH_REMATCH[1]}"
	minor="${BASH_REMATCH[2]}"
	[[ "${major}" -gt 8 || ( "${major}" -eq 8 && "${minor}" -ge 1 ) ]]
}

muxarr_ensure_ffmpeg() {
	local dir="$1" file
	muxarr_ffmpeg_ready "${dir}/ffmpeg" && return 0
	rm -rf "${dir}"
	mkdir -p "${dir}"
	zenfw::git::release::get "${dir}" "jellyfin/jellyfin-ffmpeg" "false" "portable_linux64-gpl.tar.xz" || \
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.muxarr.ffmpeg_portable_install_failed" "${app_name}")"
	for file in "${dir}/ffmpeg" "${dir}/ffprobe"; do
		[[ -f "${file}" ]] || \
			zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.muxarr.ffmpeg_portable_install_failed" "${app_name}")"
		zenfw::permission::exec_exec::set "${file}" "${username}" "${username}"
	done
	muxarr_ffmpeg_ready "${dir}/ffmpeg" || \
		zenfw::status::error "$(zenfw::intl::trans "lifecycle.error.muxarr.ffmpeg_8_1_or_newer_is_required" "${app_name}")"
}
