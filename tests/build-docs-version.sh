#!/usr/bin/env bash
#
# Regression test: bin/build-docs refuses a terraform-docs whose version is not
# the pinned one, both when regenerating and with --check. CI installs the
# pinned version, so without this test it would never reach the refusal.
#
# Usage: tests/build-docs-version.sh

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

wrong_version="0.0.1"
pinned_version=$(bin/build-docs --pinned-version)

# Stands in for terraform-docs: records its arguments, reports wrong_version.
cat > "$scratch/terraform-docs" <<STUB
#!/usr/bin/env bash
echo "\$*" >> "$scratch/calls"
echo "terraform-docs version v$wrong_version abc1234 linux/amd64"
STUB

chmod +x "$scratch/terraform-docs"

rc=0

fail() {
  echo "FAIL: bin/build-docs $1: $2" >&2
  rc=1
}

for mode in "" --check; do
  : > "$scratch/calls"
  status=0
  output=$(PATH="$scratch:$PATH" bin/build-docs $mode 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "$mode" "exited 0 with version $wrong_version"

  [[ $output == *"$wrong_version"* && $output == *"$pinned_version"* ]] \
    || fail "$mode" "message does not name both versions: $output"

  calls=$(< "$scratch/calls")

  [[ $calls == "--version" ]] \
    || fail "$mode" "expected only a --version call, got: $calls"
done

[[ $rc -ne 0 ]] || echo "ok: bin/build-docs refuses the wrong version"

exit $rc
