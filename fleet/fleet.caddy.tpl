# Fleet path mode (strip prefix). Upstream listens on loopback; UI is base=/.
# Root /assets, favicons, and /api/v1/* are Referer-bound (HarmonyUI owns /assets otherwise).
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
		header_up X-Forwarded-PathBase {{BASE}}
		header_up X-Forwarded-Proto {scheme}
		header_up Accept-Encoding identity
		header_down -x-webkit-csp
		header_down -content-security-policy
		header_down Location ^/(.*)$ "{{BASE_SLASH}}$1"
	}
}

# UI is base=/ under path mode: absolute /assets and /api/v1/* must follow the page Referer.
@app_route_{{ROUTE_TAG}}_root {
	path /assets /assets/* /api/v1 /api/v1/* /favicon.ico /favicon-32.png /favicon-192.png /apple-touch-icon.png /fleet-logo.png
	header_regexp Referer .*{{BASE}}.*
}
route @app_route_{{ROUTE_TAG}}_root {
	reverse_proxy 127.0.0.1:{{PORT}} {
		flush_interval -1
		header_up Host {host}
		header_up X-Forwarded-Prefix {{BASE}}
		header_up X-Forwarded-PathBase {{BASE}}
		header_up X-Forwarded-Proto {scheme}
		header_up Accept-Encoding identity
		header_down -x-webkit-csp
		header_down -content-security-policy
		header_down Location ^/(.*)$ "{{BASE_SLASH}}$1"
	}
}
