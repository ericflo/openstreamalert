#!/usr/bin/env bash
# Buildx can wrap the multi-platform index in a second OCI index. Trivy can
# select its first child twice even with --platform. Pass one manifest per scan
# and check the reported config digest and architecture before accepting it.
set -euo pipefail

layout="$RUNNER_TEMP/openstreamalert-release"
index="$layout/index.json"
blob() {
  [[ "$1" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
  printf '%s/blobs/sha256/%s\n' "$layout" "${1#sha256:}"
}
if jq -e '(.manifests | length) == 1 and .manifests[0].mediaType == "application/vnd.oci.image.index.v1+json"' "$index" >/dev/null; then
  index="$(blob "$(jq -er '.manifests[0].digest' "$index")")"
fi

for arch in amd64 arm64; do
  image="$(mktemp -d "$RUNNER_TEMP/scan-$arch.XXXXXXXX")"
  ln -s "$layout/blobs" "$image/blobs"
  cp "$layout/oci-layout" "$image/oci-layout"
  jq -e --arg arch "$arch" '
    .manifests |= map(select(.platform.os == "linux" and .platform.architecture == $arch))
    | if (.manifests | length) == 1 then . else error("Expected one linux/" + $arch + " manifest") end
  ' "$index" > "$image/index.json"
  manifest="$(blob "$(jq -er '.manifests[0].digest' "$image/index.json")")"
  config="$(jq -er '.config.digest' "$manifest")"
  echo "Scanning linux/$arch ($config)"
  report="$image/report.json"
  if ! "$RUNNER_TEMP/trivy" image --scanners vuln --skip-version-check --ignore-unfixed \
      --severity HIGH,CRITICAL --exit-code 1 --platform "linux/$arch" \
      --format json --output "$report" --input "$image"; then
    if [[ -s "$report" ]]; then
      "$RUNNER_TEMP/trivy" convert --format table "$report"
    fi
    exit 1
  fi
  jq -e --arg arch "$arch" --arg config "$config" '
    .Metadata.ImageID == $config and
    .Metadata.ImageConfig.os == "linux" and .Metadata.ImageConfig.architecture == $arch
  ' "$report"
done
