# Print a qBittorrent WebUI PBKDF2 hash for the given password.
qbt_webui_pbkdf2() {
	local pass="$1" salt_hex salt_b64 pass_hex key_b64 salt_tmp
	salt_tmp=$(mktemp)
	openssl rand 16 >"${salt_tmp}"
	salt_hex=$(od -An -tx1 "${salt_tmp}" | tr -d ' \n')
	salt_b64=$(openssl base64 -A -in "${salt_tmp}")
	rm -f "${salt_tmp}"
	pass_hex=$(printf '%s' "$pass" | od -An -tx1 | tr -d ' \n')
	key_b64=$(openssl kdf -binary -keylen 64 \
		-kdfopt digest:SHA512 \
		-kdfopt "salt:${salt_hex}" \
		-kdfopt iter:100000 \
		-kdfopt "hexpass:${pass_hex}" \
		PBKDF2 | openssl base64 -A)
	printf '@ByteArray(%s:%s)' "${salt_b64}" "${key_b64}"
}
