#!/usr/bin/env bash
# CI-only host dependency for tool/screenshots/shot_support.dart.
# Noto Sans CJK 2.004: byte-identical to the known Worker KR OTFs.
set -euo pipefail

readonly revision=523d033d6cb47f4a80c58a35753646f5c3608a78
readonly base="https://raw.githubusercontent.com/notofonts/noto-cjk/$revision"
# Optional destination supports isolated verification without changing host fonts.
readonly destination="${1:-/usr/share/fonts/google-noto-cjk}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

for weight in Regular Medium Bold Black; do
  curl --fail --location --silent --show-error --retry 3 \
    "$base/Sans/OTF/Korean/NotoSansCJKkr-$weight.otf" \
    --output "$tmp/NotoSansCJKkr-$weight.otf"
done
curl --fail --location --silent --show-error --retry 3 \
  "$base/LICENSE" --output "$tmp/LICENSE"
cat > "$tmp/SHA256SUMS" <<'HASHES'
6bcb2a0703aa137e874fc2dffa85f6c21ba9a67fa329e81b8c801663af7e992a  NotoSansCJKkr-Regular.otf
15c12166634936c31307b91bd049d95b4ba30c248e8c389b5388f75ae8ba90d6  NotoSansCJKkr-Medium.otf
26d0c6748500a0444844280b308f5b62c7ae92ac6c6ac88148e502dd211eb52a  NotoSansCJKkr-Bold.otf
dd7b46485c0796583aa1bed3576535af6047cff5b055db9e20a1de2ed027e57a  NotoSansCJKkr-Black.otf
6a73f9541c2de74158c0e7cf6b0a58ef774f5a780bf191f2d7ec9cc53efe2bf2  LICENSE
HASHES
# Verify every download before installing anything; do not fall back to Ahem.
(cd "$tmp" && sha256sum --check --strict SHA256SUMS)
install -d -m 0755 "$destination"
install -m 0644 "$tmp"/*.otf "$tmp/LICENSE" "$tmp/SHA256SUMS" "$destination/"
(cd "$destination" && sha256sum --check --strict SHA256SUMS)
# FontLoader reads these exact files directly; fontconfig/cache is not involved.
