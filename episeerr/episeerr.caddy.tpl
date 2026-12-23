# Episeerr (Flask): strip_prefix + X-Forwarded-Prefix; /static and /favicon.ico at site root via Referer.
@app_route_{{ROUTE_TAG}}_slash {
	path {{BASE}}
}
redir @app_route_{{ROUTE_TAG}}_slash {{BASE_SLASH}} 302
@app_route_{{ROUTE_TAG}} {
	path {{BASE}} {{BASE_SLASH}} {{BASE_SLASH}}*
}
route @app_route_{{ROUTE_TAG}} {
	uri strip_prefix {{BASE}}
	reverse_proxy 127.0.0.1:{{PORT}} {
		flush_interval -1
		header_up Host {host}
		header_up X-Forwarded-Prefix {{BASE}}
		header_up Accept-Encoding identity
		header_down -x-webkit-csp
		header_down -content-security-policy
	}
}
@app_route_{{ROUTE_TAG}}_root {
	path /static /static/* /favicon.ico /api /api/*
	header_regexp Referer ^https?://[^/]+{{BASE}}(?:/|$)
}
route @app_route_{{ROUTE_TAG}}_root {
	rewrite /favicon.ico /static/logo.png
	reverse_proxy 127.0.0.1:{{PORT}} {
		flush_interval -1
		header_up Host {host}
		header_up X-Forwarded-Prefix {{BASE}}
		header_up Accept-Encoding identity
		header_down -x-webkit-csp
		header_down -content-security-policy
	}
}
