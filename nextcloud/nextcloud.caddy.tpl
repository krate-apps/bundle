route {
	redir {{BASE}} {{BASE_SLASH}} 308
	handle_path {{BASE_SLASH}}* {
		root * {{DOCUMENT_ROOT}}
		php_fastcgi unix//{{PHP_SOCKET}} {
			root {{DOCUMENT_ROOT}}
			split .php
			capture_stderr
			env SCRIPT_NAME {{BASE}}{http.request.uri.path}
		}
		file_server
	}
}
