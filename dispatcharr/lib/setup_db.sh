#!/usr/bin/env bash
# Create the Dispatcharr PostgreSQL role, database, and env keys.

dispatcharr_setup_db() {
	local app_env="$1" postgres_name postgres_password postgres_password_sql postgres_host env_pair
	postgres_name="dispatcharr_$(printf '%s' "${username}" | tr -cd 'a-z0-9_')"
	[[ "${postgres_name}" != "dispatcharr_" ]]
	zenfw::service::manage start postgresql.service 2>/dev/null || zenfw::service::manage start postgresql 2>/dev/null || true
	runuser -u postgres -- psql -tAc 'SELECT 1' >/dev/null
	postgres_password="$(zenfw::fs::env::get "${env_file}" POSTGRES_PASSWORD optional)"
	[[ -n "${postgres_password}" ]] || postgres_password="$(zenfw::fs::env::get "${app_env}" POSTGRES_PASSWORD optional)"
	[[ -n "${postgres_password}" ]] || postgres_password="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
	postgres_password_sql="${postgres_password//\'/\'\'}"
	zenfw::fs::env::set "${app_env}" POSTGRES_PASSWORD "${postgres_password}"
	if [[ "$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='${postgres_name}'" 2>/dev/null | tr -d '[:space:]')" == "1" ]]; then
		runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q -c "ALTER ROLE \"${postgres_name}\" PASSWORD '${postgres_password_sql}';" >/dev/null
	else
		runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q -c "CREATE ROLE \"${postgres_name}\" LOGIN PASSWORD '${postgres_password_sql}';" >/dev/null
	fi
	if [[ "$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${postgres_name}'" 2>/dev/null | tr -d '[:space:]')" != "1" ]]; then
		runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q -c "CREATE DATABASE \"${postgres_name}\" OWNER \"${postgres_name}\";" >/dev/null
	fi
	dispatcharr_ensure_pg_hba "${postgres_name}"
	postgres_host="/var/run/postgresql"
	[[ -d "${postgres_host}" ]] || postgres_host="127.0.0.1"
	zenfw::fs::env::set "${app_env}" POSTGRES_HOST "${postgres_host}"
	zenfw::fs::env::set "${app_env}" POSTGRES_PORT 5432
	zenfw::fs::env::set "${app_env}" POSTGRES_DB "${postgres_name}"
	zenfw::fs::env::set "${app_env}" POSTGRES_USER "${postgres_name}"
	for env_pair in POSTGRES_HOST:"${postgres_host}" POSTGRES_PORT:5432 POSTGRES_DB:"${postgres_name}" POSTGRES_USER:"${postgres_name}" POSTGRES_PASSWORD:"${postgres_password}"; do
		zenfw::fs::env::set "${env_file}" "${env_pair%%:*}" "${env_pair#*:}"
	done
}

dispatcharr_ensure_secret() {
	local app_env="$1" secret=""
	if ! grep -q '^SECRET_KEY=' "${app_env}" 2>/dev/null && ! grep -q '^DJANGO_SECRET_KEY=' "${app_env}" 2>/dev/null; then
		secret="$(python3 -c 'import secrets; print(secrets.token_urlsafe(64))')"
		zenfw::fs::env::set "${app_env}" SECRET_KEY "${secret}"
		zenfw::fs::env::set "${app_env}" DJANGO_SECRET_KEY "${secret}"
	elif ! grep -q '^SECRET_KEY=' "${app_env}" 2>/dev/null; then
		secret="$(zenfw::fs::env::get "${app_env}" DJANGO_SECRET_KEY optional)"
		zenfw::fs::env::set "${app_env}" SECRET_KEY "${secret}"
	elif ! grep -q '^DJANGO_SECRET_KEY=' "${app_env}" 2>/dev/null; then
		secret="$(zenfw::fs::env::get "${app_env}" SECRET_KEY optional)"
		zenfw::fs::env::set "${app_env}" DJANGO_SECRET_KEY "${secret}"
	fi
}
