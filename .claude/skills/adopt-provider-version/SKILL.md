---
name: adopt-provider-version
description: Adopt a new terraform-provider-mxroute release into this fabric's modules — diff the sibling provider repo between the old and new tag, classify each change (schema-affecting vs correctness-fix vs doc-only) from its CHANGELOG, raise the uniform provider.tf floor in every module together when the release requires it, mirror provider doc/validator changes into module variables/outputs (the provider is the source of truth), regenerate READMEs via bin/build-docs, then terraform init -upgrade + plan-only tests. Use when the user says "adopt provider vX.Y.Z", "bump the provider", "pull in the new provider release", "the provider shipped a new version", or when a provider release needs to land in the fabric. Repo-local to mxroute-foundation-fabric.
---

# Adopt provider version

**Version:** v1.1.0

The provider→fabric adoption procedure, reconstructed by hand three times
(PRs #9, #11, #12) before this skill existed. Each adoption re-derives the same
multi-step sequence: diff the provider, classify the changes, raise the
version floor if the release requires it, mirror the doc/validator changes,
regenerate docs, and re-test against the *new* provider. This skill is that
sequence, written once.

The governing principle is the repo's own: **the provider is the source of
truth** (`.claude/CONVENTIONS.md`). A module wraps exactly one `mxroute_*`
resource; its inputs mirror that resource's settable attributes and its
outputs the computed ones. Adoption is the act of re-synchronizing the
wrapping modules with a new provider release — never forking the resource
shape.

## When to use

- The user wants to pull a new `harleypig/mxroute` provider release into the
  fabric: "adopt provider v0.5.0", "bump the provider", "the provider shipped
  a release".
- A provider change (a new validator, a corrected doc, a read/decode fix)
  needs to reach the modules that wrap the affected resources.

**Skip** when nothing in the fabric consumes the changed resource, or when
the change is purely internal to the provider (no schema, doc, or correctness
effect a consumer can observe).

## Prerequisites

- The **sibling provider repo** is checked out at
  `../terraform-provider-mxroute` (siblings of this clone — see
  *Related/Foreign Repositories* in the maintainer's global git conventions).
  If absent, ask before cloning.
- The target release is **published to the Terraform Registry** (this repo
  installs the provider from the Registry, not a local build — see
  `.claude/CONVENTIONS.md` *Toolchain*). Confirm the tag exists upstream.
- A clean working tree on a **working branch** (never `master`).

## The pinning scheme: one uniform floor

Every module's `provider.tf` pins the **same** floor, `>= 1.0.0` since the
provider's v1.0.0 (PR #14). When a release requires a higher floor (step 2
decides), raise it in **every** module together, so the modules never
disagree about the provider they need. When it does not, leave all of them
alone: `>=` already lets consumers and CI use the new release.

Now that the provider is v1+, a breaking module-interface change requires a
**major** fabric bump (`.claude/CONVENTIONS.md` *Versioning & tagging*).

History: before v1.0.0 each module carried its own floor, raised only when
that module needed it (PRs #9, #11, #12). That scheme was retired at v1.0.0.

## Procedure

### 1. Establish old → new

Determine the version currently adopted and the target:

```sh
# The current floor (one line of output; more means the modules disagree):
grep -h ' version = ' modules/*/provider.tf | sort -u

# The target: the new tag upstream.
git -C ../terraform-provider-mxroute tag --sort=-v:refname | head
```

The "old" baseline for the diff is the last release adopted. The floor may be
older than that, because a release that did not require raising it leaves no
trace in the pins; check the adoption commits, and diff from the floor when
in doubt.

### 2. Diff the provider and classify each change

Read the release's **CHANGELOG** section first — it is authored to classify
changes (BREAKING / ENHANCEMENTS / BUG FIXES / NOTES):

```sh
sed -n '/^## <new-version>/,/^## /p' ../terraform-provider-mxroute/CHANGELOG.md
git -C ../terraform-provider-mxroute diff v<old>..v<new> -- internal/ docs/
```

Sort every change into one bucket — the bucket decides what the module needs:

| Change kind | Example | Module action |
|-------------|---------|---------------|
| **Schema-affecting** (settable attr added/changed, validator added/tightened) | forwarder destinations list→set; `password_wo` min length 8 | Mirror into `variables.tf` (new/changed `validation`) **and** add an `expect_failures` regression test; **raise** the floor. |
| **Correctness fix** (read/decode/plan behavior) | v0.4.0 domain `pointers` now decodes the keyed-object API shape | **Raise** the floor (the module needs ≥ this version to behave correctly), even with no interface change. Explain *why* in that module's pin comment. |
| **Doc-only** (description corrected, no behavior change) | `ssl_enabled` is read-only status, not AutoSSL | Mirror the corrected wording into the module's variable/output **description**; the floor stays. |
| **Breaking** (attr removed / becomes read-only) | v1.0.0 `limit` becomes read-only | Update inputs/outputs to match; **raise** the floor; a fabric **major** bump if it changes a module interface. |
| **Irrelevant** (resource the fabric doesn't wrap, internal-only) | — | No action. |

### 3. Raise the floor, if the release requires it

If any change landed in the schema-affecting, correctness-fix, or breaking
buckets, set `version = ">= X.Y.Z"` in **every** module's `provider.tf`, the
modules that change does not touch included. If none did, change no pin.

**Carry the *why* in a comment** above the pin of each module whose change
required the new floor. For example, from the v0.4.0 adoption:

```hcl
    mxroute = {
      source = "harleypig/mxroute"
      # >= 0.4.0: reading a domain with pointers only decodes correctly from
      # this version on (the live API returns pointers as a keyed object, not
      # the documented array of strings), so the pointers output needs it.
      version = ">= 0.4.0"
    }
```

### 4. Mirror doc and validator changes

- **Validator changes** → update the module's `variables.tf` `validation`
  block to mirror the provider's validator, and add a matching
  `expect_failures` case in the module's `tests/*.tftest.hcl` so every
  validator has a failing-input regression (`.claude/TESTS.md`).
- **Doc corrections** → update the affected variable/output **description**
  to the provider's corrected wording. Do not invent wording; copy the intent
  from the provider docs (source of truth).

### 5. Regenerate the READMEs

Any description or variable change makes a module README stale. Regenerate:

```sh
bin/build-docs                 # rewrite every module README in place
bin/build-docs --check         # confirm none are stale (the CI gate)
```

### 6. Re-test against the NEW provider

The lockfile is **gitignored** (`.terraform.lock.hcl`), so a fresh clone or a
plain `terraform init` may resolve an **already-cached older** provider and
silently test against the stale version. Force the upgrade **per touched
module** (every module, when the floor was raised):

```sh
terraform -chdir=modules/<module> init -upgrade   # pull the new provider
terraform -chdir=modules/<module> test            # plan-only, credential-free
```

Confirm each touched module inits the **new** version, validates, and its
plan-only tests (valid path + every `expect_failures`) pass. Terraform still
loads the real provider schema under `mock_provider`, so `init -upgrade` is
what actually exercises the new schema.

### 7. QA and ship

Run the repo's QA (`qa-check`, which composes `terraform-review` for the
Terraform slice) and open the PR (`push-pr`). The commit message should list,
per module, which bucket each change fell into, and say why the floor was or
was not raised.

## Notes

- **Never raise the floor without a reason from step 2.** A higher floor with
  no schema-affecting / correctness / breaking change behind it is noise that
  over-constrains a consumer.
- **Never fork the resource shape.** If a module's inputs/outputs no longer
  mirror the provider resource, the fix is to re-sync the module, not to
  diverge.
- The provider CHANGELOG classification (BREAKING / ENHANCEMENTS / BUG FIXES /
  NOTES) maps directly onto the buckets in step 2 — read it before diffing.
