<?php
// Krate shared multi-user overrides (loaded from conf/config.php before util.php caches profilePath).
// forbidUserSettings: Novik must not append /users/{login}/ — profile is /var/lib/krate/rutorrent/{user}/.

// With proxy.portal_auth, Caddy sets REMOTE_USER to the path owner (not the
// portal login id) so profile/SCGI stay tied to /{user}/rutorrent.
$krateRuUser = $_SERVER['REMOTE_USER']
	?? $_ENV['REMOTE_USER']
	?? $_SERVER['REDIRECT_REMOTE_USER']
	?? $_SERVER['PHP_AUTH_USER']
	?? $_ENV['PHP_AUTH_USER']
	?? '';

// Caddy / php-fpm may pass SCGI target via $_SERVER before $_ENV is populated.
$krateScgiHost = $_SERVER['RU_SCGI_HOST'] ?? $_ENV['RU_SCGI_HOST'] ?? '';
$krateProfilePath = $_SERVER['RU_PROFILE_PATH'] ?? $_ENV['RU_PROFILE_PATH'] ?? '';

// Recover username when FPM wiped REMOTE_USER but left RU_* (or only the socket path).
if ($krateRuUser === '' && $krateScgiHost !== ''
	&& preg_match('#/run/krate/user/([A-Za-z_][A-Za-z0-9_-]*)\.rtorrent\.sock#', $krateScgiHost, $krateM)) {
	$krateRuUser = $krateM[1];
}
if ($krateRuUser === '' && $krateProfilePath !== ''
	&& preg_match('#/rutorrent/([A-Za-z_][A-Za-z0-9_-]*)/?$#', $krateProfilePath, $krateM)) {
	$krateRuUser = $krateM[1];
}

// Unix homes and SCGI sockets keep the account spelling. ruTorrent may still
// look up a lowercase login, so resolve the matching /home entry when needed.
$krateUnixUser = $krateRuUser;
if ($krateUnixUser !== '' && !is_dir('/home/' . $krateUnixUser)) {
	foreach (glob('/home/*', GLOB_ONLYDIR) ?: array() as $krateHome) {
		$krateHomeUser = basename($krateHome);
		if (strcasecmp($krateHomeUser, $krateUnixUser) === 0) {
			$krateUnixUser = $krateHomeUser;
			break;
		}
	}
}

if ($krateScgiHost !== '') {
	$scgi_port = (int) ($_SERVER['RU_SCGI_PORT'] ?? $_ENV['RU_SCGI_PORT'] ?? 0);
	$scgi_host = $krateScgiHost;
}

if ($krateUnixUser !== '' && preg_match('/^[a-z_][a-z0-9_-]*$/i', $krateUnixUser)) {
	$forbidUserSettings = true;
	$localHostedMode = true;

	$topDirectory = '/home/' . $krateUnixUser . '/medias/rtorrent/';
	$profilePath = '/var/lib/krate/rutorrent/' . $krateUnixUser;
	$profileMask = 0770;
	$tempDirectory = '/home/' . $krateUnixUser . '/.tmp/rtorrent/';
	$krateLogsDir = '/home/' . $krateUnixUser . '/medias/rtorrent/logs';
	$log_file = $krateLogsDir . '/rutorrent.log';

	$rpcLogCalls = false;
	$rpcLogFaults = true;
	$rpcTimeOut = 60;
	$do_diagnostic = false;

	$scgi_port = 0;
	$scgi_host = 'unix:///run/krate/user/' . $krateUnixUser . '.rtorrent.sock';
	$XMLRPCMountPoint = '/RPC2';

	// Copies in ~/.local/bin (see rtorrent/rutorrent handler); avoid symlinks into ~/.krate/active (www-data cannot traverse).
	$krateLocalBin = '/home/' . $krateUnixUser . '/.local/bin';
	$krateVendorBin = '/home/' . $krateUnixUser . '/.krate/active/rtorrent/usr/bin';
	$pathToExternals = array_merge(
		is_array($pathToExternals ?? null) ? $pathToExternals : [],
		array(
			'python' => '/usr/bin/python3',
			'dumptorrent' => $krateLocalBin . '/dumptorrent',
			'scrapec' => $krateLocalBin . '/scrapec',
			'mktorrent' => $krateLocalBin . '/mktorrent',
			'rblcheck' => $krateLocalBin . '/rblcheck',
			'dnsget' => $krateLocalBin . '/dnsget',
			'zip' => '/usr/bin/zip',
			'unzip' => '/usr/bin/unzip',
			'tar' => '/bin/tar',
			'unrar' => '/usr/bin/unrar',
		)
	);
	// Explicit paths skip ruTorrent's executable lookup.
	$krateSystemTools = array(
		'php' => array('/usr/bin/php', '/usr/bin/php8.5'),
		'curl' => array('/usr/bin/curl'),
		'gzip' => array('/usr/bin/gzip', '/bin/gzip'),
		'id' => array('/usr/bin/id'),
		'stat' => array('/usr/bin/stat'),
	);
	foreach ($krateSystemTools as $krateTool => $krateCandidates) {
		foreach ($krateCandidates as $krateCandidate) {
			if (is_executable($krateCandidate)) {
				$pathToExternals[$krateTool] = $krateCandidate;
				break;
			}
		}
	}
	if (is_executable('/usr/bin/rar')) {
		$pathToExternals['rar'] = '/usr/bin/rar';
	} elseif (is_executable('/usr/bin/unrar')) {
		$pathToExternals['rar'] = '/usr/bin/unrar';
	}
	// Fallback when copies are missing but vendor tree exists (rTorrent RPC runs as the app user).
	foreach (array('dumptorrent', 'scrapec', 'mktorrent', 'rblcheck', 'dnsget') as $krateTool) {
		if (!is_executable($pathToExternals[$krateTool] ?? '') && is_executable($krateVendorBin . '/' . $krateTool)) {
			$pathToExternals[$krateTool] = $krateVendorBin . '/' . $krateTool;
		}
	}
}

// Caddy php_fastcgi may inject these when basic-auth user is mapped per vhost.
// RU_PUBLIC_URL (env) should be https://{host}/{user}/rutorrent when using handle_path;
// otherwise Novik publicBaseURL becomes https://{host}/ and addtorrent iframe redirects break.
if (!empty($_SERVER['RU_PROFILE_PATH'])) {

	$profilePath = $_SERVER['RU_PROFILE_PATH'];
} elseif (!empty($_ENV['RU_PROFILE_PATH'])) {
	$profilePath = $_ENV['RU_PROFILE_PATH'];
}
