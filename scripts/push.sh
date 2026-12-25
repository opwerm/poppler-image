#!/bin/sh
# Pushes an OCI layout entry under a tag, and never changes what a tag already holds.
# Usage: push.sh <oci-source> <repository> <tag> <digest>
#   oci-source: oci:<dir>:<name> or oci-archive:<file>
# Uses skopeo, which must be logged in. Environment: SKOPEO_FLAGS (for tests).
set -eu

source=$1
image=$2:$3
want=$4

# What the registry holds under the tag now, or nothing.
# Any other error than "there is no such thing" stops the script.
remote_digest() {
	tmp=$(mktemp -d)
	# shellcheck disable=SC2086
	if skopeo inspect ${SKOPEO_FLAGS:-} --raw "docker://$image" >"$tmp/raw" 2>"$tmp/err"; then
		sum=$(sha256sum "$tmp/raw")
		echo "sha256:${sum%% *}"
	elif ! grep -qiE "manifest unknown|name unknown" "$tmp/err"; then
		cat "$tmp/err" >&2
		rm -rf "$tmp"
		return 1
	fi
	rm -rf "$tmp"
}

have=$(remote_digest)
if [ "$have" = "$want" ]; then
	echo "$image is already $want"
	exit 0
fi
if [ -n "$have" ]; then
	echo "$image exists with $have, this run built $want. A published tag is not changed." >&2
	echo "Make the next release (-r<n+1>) instead." >&2
	exit 1
fi
# shellcheck disable=SC2086
skopeo copy ${SKOPEO_FLAGS:-} --all --preserve-digests "$source" "docker://$image"
have=$(remote_digest)
[ "$have" = "$want" ] || {
	echo "$image is $have after the push, expected $want" >&2
	exit 1
}
echo "pushed $image ($want)"
