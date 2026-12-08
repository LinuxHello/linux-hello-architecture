#!/usr/bin/env bash
# Generate the architecture website with structurizr-site-generatr.
#
#   scripts/build-site.sh OUT     write the website to OUT (created; must not exist or be empty)
#
# Needs: docker or podman, python3. The generator runs in a container from the image pinned below,
# on a staged copy of workspace.dsl, arc42/ and adr/ (scripts/stage-site.py), so it cannot write
# into this repository. It fails when a link inside the site is broken (scripts/check-site-links.py).
# The site has one branch, main; its start page redirects to main/.
set -euo pipefail

# structurizr-site-generatr 1.6.0, pinned by digest. To move the pin, pull the new tag and copy
# its digest here: podman image inspect ghcr.io/avisi-cloud/structurizr-site-generatr:<tag> --format '{{.Digest}}'
GENERATR_IMAGE=ghcr.io/avisi-cloud/structurizr-site-generatr
GENERATR_TAG=1.6.0
GENERATR_DIGEST=sha256:2eebdc64f109b0b308e11a821bf2a8f40dd4e5a777cf8b7a2123342e62cf2d5c

out="${1:?usage: build-site.sh OUT}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if command -v docker >/dev/null 2>&1; then engine=docker
elif command -v podman >/dev/null 2>&1; then engine=podman
else echo "missing prerequisite: docker or podman" >&2; exit 1; fi

if [[ -e "$out" ]] && [[ -n "$(ls -A "$out")" ]]; then echo "$out is not empty" >&2; exit 1; fi
mkdir -p "$out"
out="$(cd "$out" && pwd)"

stage="$(python3 -I "$root/scripts/stage-site.py")"
trap 'rm -rf "$stage"' EXIT

# The container runs as the caller, so it can read the staged files and the output stays theirs.
user_args=(--user "$(id -u):$(id -g)")
[[ "$engine" == podman ]] && user_args=(--userns=keep-id "${user_args[@]}")

"$engine" run --rm "${user_args[@]}" -e HOME=/tmp \
  -v "$stage:/var/model:ro,Z" -v "$out:/out:Z" \
  "$GENERATR_IMAGE@$GENERATR_DIGEST" \
  generate-site --workspace-file /var/model/site.dsl --assets-dir /var/model/assets \
  --default-branch main --branches main \
  --output-dir /out

[[ -f "$out/index.html" && -d "$out/main" ]] || { echo "the generator wrote no site to $out" >&2; exit 1; }
# Every link inside the site leads to a page, and every #anchor to a heading on it.
python3 -I "$root/scripts/check-site-links.py" "$out"
echo "site written to $out (structurizr-site-generatr $GENERATR_TAG)"
