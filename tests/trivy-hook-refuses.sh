#!/usr/bin/env bash
#
# Regression test: the trivy pre-commit hook fails on a finding. trivy exits 0
# on findings unless told otherwise, and the modules have none, so without
# this test a hook that can no longer fail would still pass CI.
#
# Usage: tests/trivy-hook-refuses.sh   (needs pre-commit and Docker)

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Run from a git hook, this would inherit GIT_DIR, and the git commands below
# would act on this repository instead of the scratch one.
mapfile -t git_vars < <(git rev-parse --local-env-vars)
unset "${git_vars[@]}"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

cp .pre-commit-config.yaml "$scratch/"
cd "$scratch"
git init -q

rc=0

fail() {
  echo "FAIL: trivy hook $1:" >&2
  echo "$output" >&2
  rc=1
}

run_hook() {
  git add -A
  status=0
  output=$(pre-commit run trivy-config-terraform --all-files 2>&1) || status=$?
}

echo 'locals {}' > main.tf
run_hook

# "Passed" rules out a hook that was skipped, which also exits 0.
[[ $status -eq 0 && $output == *Passed* ]] || fail "refused a clean file"

cat > main.tf <<'TF'
resource "aws_security_group_rule" "open" {
  type        = "ingress"
  from_port   = 22
  to_port     = 22
  protocol    = "tcp"
  cidr_blocks = ["0.0.0.0/0"]
}
TF

run_hook

[[ $status -ne 0 ]] || fail "passed with a finding"
[[ $output == *AWS-0107* ]] || fail "did not report AWS-0107, the planted finding"

[[ $rc -ne 0 ]] || echo "ok: the trivy hook refuses a finding"

exit $rc
