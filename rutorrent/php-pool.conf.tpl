; KRATE ruTorrent PHP-FPM pool. Created on first ruTorrent proxy provision (not at platform setup).
; Managed by zenfw::system::php::pool::ensure.
[{{POOL_NAME}}]
user = www-data
group = www-data
listen = {{LISTEN}}
listen.owner = www-data
listen.group = www-data
listen.mode = 0660
listen.acl_users = caddy
pm = ondemand
pm.max_children = 8
pm.process_idle_timeout = 30s
clear_env = no
catch_workers_output = yes
; Do NOT use env[FOO] = $FOO here. When Caddy passes FOO via php_fastcgi env but
; PHP-FPM does not see $FOO as a CGI param yet, FPM writes an empty env[FOO] and
; overwrites $_SERVER['FOO'] — ruTorrent then keeps Novik defaults (127.0.0.1:5000)
; and every plugin call times out (~10s each → multi-minute / 502).
; Caddy already injects REMOTE_USER / RU_SCGI_* ; clear_env=no preserves them.
