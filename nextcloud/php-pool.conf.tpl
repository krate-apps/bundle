; KRATE per-user Nextcloud PHP-FPM pool. Managed by zenfw::system::php::pool::ensure.
[{{POOL_NAME}}]
user = {{USERNAME}}
group = {{USERNAME}}
listen = {{LISTEN}}
listen.owner = {{USERNAME}}
listen.group = www-data
listen.mode = 0660
listen.acl_users = caddy
pm = ondemand
pm.max_children = 8
pm.process_idle_timeout = 30s
clear_env = no
catch_workers_output = yes
env[HOME] = /home/{{USERNAME}}
env[TMPDIR] = /home/{{USERNAME}}/.tmp/nextcloud
; Nextcloud-only limits (web/FPM). CLI occ keeps the global 99-krate.ini.
php_admin_value[upload_max_filesize] = 16G
php_admin_value[post_max_size] = 16G
php_admin_value[memory_limit] = 512M
php_admin_value[max_execution_time] = 3600
php_admin_value[max_input_time] = 3600
php_admin_value[output_buffering] = 0
