# Dedicated UI host at site root (no path prefix — PMS has no BaseUrl).
{{HOST}} {
	{{TLS_DIRECTIVE}}
	reverse_proxy {{UPSTREAM}} {
		flush_interval -1
		header_up Host {host}
		header_up X-Real-IP {remote_host}
		header_up Accept-Encoding identity
		header_down -x-webkit-csp
		header_down -content-security-policy
	}
}
