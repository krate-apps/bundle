#!/usr/bin/env bash
# Start rtorrent SCGI, php-fpm, and plugin init for ruTorrent.

rutorrent_activate() {
	local rt_unit="rtorrent@${username}.service" sock="/run/krate/user/${username}.rtorrent.sock"
	local need_php_restart=0 candidate login_lc tmp i sock_ok=0
	local ver="${php_version:-}" pool tpl changed=0
	local re='^env\[(REMOTE_USER|REDIRECT_REMOTE_USER|RU_SCGI_HOST|RU_SCGI_PORT|RU_PROFILE_PATH)\]'
	local log="/home/${username}/medias/rtorrent/logs/rtorrent.log"

	getent group krate >/dev/null 2>&1 || { echo "rutorrent: krate group missing (run krate setup)" >&2; exit 1; }
	if ! id -nG www-data 2>/dev/null | tr ' ' '\n' | grep -qx krate; then
		usermod -aG krate www-data || { echo "rutorrent: usermod -aG krate www-data failed (run as root)" >&2; exit 1; }
		need_php_restart=1
	fi
	[[ -n "${ver}" ]] || ver="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
	[[ -n "${ver}" ]] || ver="8.5"
	pool="/etc/php/${ver}/fpm/pool.d/rutorrent.conf"
	tpl="/opt/Krate/share/console/extras/templates/php/pool.d/rutorrent.conf.tpl"
	if [[ -f "${pool}" ]] && grep -qE "${re}" "${pool}"; then
		sed -i -E "/${re}/d" "${pool}"; changed=1
		echo "rutorrent: removed wiping env[] lines from ${pool}" >&2
	fi
	if [[ -f "${tpl}" ]] && grep -qE "${re}" "${tpl}"; then
		sed -i -E "/${re}/d" "${tpl}"
		echo "rutorrent: removed wiping env[] lines from ${tpl}" >&2
	fi
	(( changed )) && need_php_restart=1
	zenfw::service::manage start "${rt_unit}" 120 || zenfw::service::manage restart "${rt_unit}" 120 || true
	for ((i = 0; i < 20; i++)); do
		[[ -S "${sock}" ]] && { sock_ok=1; break; }
		sleep 1
	done
	if (( ! sock_ok )); then
		echo "rutorrent: restarting ${rt_unit} (unit active but SCGI socket missing)" >&2
		zenfw::service::manage restart "${rt_unit}" 120 || true
		sock_ok=0
		for ((i = 0; i < 30; i++)); do
			[[ -S "${sock}" ]] && { sock_ok=1; break; }
			sleep 1
		done
		if (( ! sock_ok )); then
			echo "rutorrent: SCGI socket missing at ${sock} (is ${rt_unit} running?)" >&2
			systemctl is-active "${rt_unit}" >&2 || true
			systemctl --no-pager -l status "${rt_unit}" >&2 || true
			if [[ -f "${log}" ]]; then
				echo "rutorrent: tail ${log}" >&2
				tail -n 40 "${log}" >&2 || true
			fi
			journalctl -u "${rt_unit}" -n 30 --no-pager >&2 || true
			exit 1
		fi
	fi
	env REMOTE_USER="${username}" /usr/bin/php "${RUTORRENT_APP}/php/initplugins.php" "${username}" \
		|| echo "rutorrent: initplugins.php reported errors for ${username}" >&2
	login_lc="$(printf '%s' "${username}" | tr '[:upper:]' '[:lower:]')"
	if [[ "${login_lc}" != "${username}" ]]; then
		env REMOTE_USER="${username}" /usr/bin/php "${RUTORRENT_APP}/php/initplugins.php" "${login_lc}" \
			|| echo "rutorrent: initplugins.php reported errors for ${login_lc}" >&2
	fi
	if (( need_php_restart )); then
		local restarted=0
		for candidate in "${php_fpm_unit:-}" php-fpm; do
			[[ -n "${candidate}" ]] || continue
			if zenfw::service::manage restart "${candidate}" 60 2>/dev/null; then restarted=1; break; fi
		done
		(( restarted )) || { echo "rutorrent: php-fpm restart failed after adding www-data to krate" >&2; exit 1; }
	fi
	sudo -u www-data test -r "${sock}" && sudo -u www-data test -w "${sock}" || {
		for candidate in "${php_fpm_unit:-}" php-fpm; do
			[[ -n "${candidate}" ]] || continue
			zenfw::service::manage restart "${candidate}" 60 2>/dev/null && break
		done
		sudo -u www-data test -r "${sock}" && sudo -u www-data test -w "${sock}" || {
			echo "rutorrent: www-data cannot rw ${sock} (group krate + php-fpm restart required)" >&2
			id www-data >&2 || true
			ls -la "${sock}" >&2 || true
			exit 1
		}
	}
	tmp="/home/${username}/.tmp/rtorrent"
	sudo -u www-data test -r "${tmp}" && sudo -u www-data test -w "${tmp}" && sudo -u www-data test -x "${tmp}" || {
		echo "rutorrent: www-data cannot rwx ${tmp} (check home ACL traverse + ${tmp} ${username}:www-data)" >&2
		namei -l "${tmp}" >&2 || true
		exit 1
	}
}
