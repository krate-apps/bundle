route {
	redir {{BASE}} {{BASE_SLASH}} 308
	handle_path {{BASE_SLASH}}* {
		authorize with torrent_apps_policy
		root * {{DOCUMENT_ROOT}}
		php_fastcgi unix//{{PHP_SOCKET}} {
			root {{DOCUMENT_ROOT}}
			split .php
			capture_stderr
			env REMOTE_USER {{USERNAME}}
			env RU_SCGI_PORT 0
			env RU_SCGI_HOST unix:///run/krate/user/{{USERNAME}}.rtorrent.sock
			env RU_PROFILE_PATH /var/lib/krate/rutorrent/{{USERNAME}}
		}
		file_server
	}
}
