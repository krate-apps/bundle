#!/usr/bin/env bash
# Post-release smoke checklist for rTorrent vendor packages + rc conversion.
# Run after publishing krate-rtorrent_0.16.31-*.deb (does not require a live install).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BINARIES_RT="${BINARIES_RTORRENT_DIR:-/home/thomas/Dev/GitHub/Organizations/Krate/krate-apps/binaries/rtorrent}"

echo "== 1) Unit: rc conversion =="
bash "${SCRIPT_DIR}/test_rc_convert.sh"

echo "== 2) Template has no legacy directives =="
if grep -nE 'encoding\.add|trackers\.use_udp|schedule2|execute2|network\.port_range\.set|network\.http\.max_open' \
	"${APP_DIR}/.rtorrent.rc.tpl"; then
	echo "FAIL: legacy directives in template" >&2
	exit 1
fi
echo "OK: template clean"

echo "== 3) Matrix / workflow pin 0.16.31 (not 0.16.11) =="
python3 "${BINARIES_RT}/matrix.py" | grep -q '0.16.31'
python3 "${BINARIES_RT}/matrix.py" | grep -q '0.16.23'
! python3 "${BINARIES_RT}/matrix.py" | grep -q '0.16.11'
grep -q '0.16.31' "${BINARIES_RT}/.github/workflows/build.yaml"
grep -q '0.16.23' "${BINARIES_RT}/.github/workflows/build.yaml"
! grep -q '0.16.11' "${BINARIES_RT}/.github/workflows/build.yaml"
echo "OK: CI matrix"

echo "== 4) LimitNOFILE / socket floors / SCGI-safe defaults =="
grep -q 'LimitNOFILE: "16384"' "${APP_DIR}/manifest.yaml"
grep -q 'files.min_alloc.set = 2048' "${APP_DIR}/.rtorrent.rc.tpl"
grep -qE '^pieces\.preload\.type\.set = 0$' "${APP_DIR}/.rtorrent.rc.tpl"
! grep -qE '^[[:space:]]*log\.add_output[[:space:]]*=[[:space:]]*"(debug|debug_trace|connection|info|warn|error|critical)"' "${APP_DIR}/.rtorrent.rc.tpl"
grep -qE '^log\.add_output = "errors", "log"$' "${APP_DIR}/.rtorrent.rc.tpl"
grep -qE '^log\.add_output = "events", "log"$' "${APP_DIR}/.rtorrent.rc.tpl"
echo "OK: LimitNOFILE + files.min_alloc + preload/log defaults"

echo "== 4b) Unit stays active only while rtorrent-run.sh is up =="
grep -q 'Type: notify' "${APP_DIR}/manifest.yaml"
grep -q 'rtorrent-run.sh' "${APP_DIR}/manifest.yaml"
if grep -q 'RemainAfterExit' "${APP_DIR}/manifest.yaml"; then
	echo "FAIL: RemainAfterExit keeps the unit active after rtorrent exits" >&2
	exit 1
fi
test -f "${APP_DIR}/bin/rtorrent-run.sh"
echo "OK: notify supervisor"

echo "== 5) Manual host checklist (print only) =="
cat <<'EOF'
After installing krate-rtorrent_0.16.31 on a Trixie host:
  [ ] dpkg -i krate-rtorrent_0.16.31-1_amd64.deb
  [ ] zen update rtorrent --user <u>   (or install path)
  [ ] systemctl is-active rtorrent@<u>
  [ ] test -S /run/krate/user/<u>.rtorrent.sock
  [ ] ruTorrent loads plugins (SCGI / m_trusted)
  [ ] Flood connects if installed
  [ ] watch/load and watch/start pick up a .torrent
  [ ] ~/.config/rtorrent/.rtorrent.rc has schedule= / listen.port / system.sockets.*
  [ ] Optional: bin/rtorrent-rc-convert.sh <u> 0.16.31 --dry-run
  [ ] After a 0.15.7 → 0.16.31 switch, rc uses schedule= and log groups errors/events
EOF

echo "validate_release.sh: static checks passed."
