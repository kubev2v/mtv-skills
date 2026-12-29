---
name: mtv-test
description: >-
  Generate human-followable markdown e2e test docs for MTV/Forklift bugs and
  features (numbered steps, oc mtv commands, expected output inline), then run
  them on request and write a run-summary report. Use when the user asks to
  create a test, write a test, verify a bug fix, build an e2e test, or
  mentions an MTV/Forklift Jira ticket (MTV-<number>) together with testing.
---

# MTV Test Doc Generator

Generate **human-followable markdown test docs** for MTV/Forklift bugs and features.

A test is a single self-contained `.md` file a human can follow top to bottom:
numbered sections, one short command block per step, and the expected output shown
inline. No scripts, no `set -euo pipefail`, no traps, no helper functions, no
exit codes. The human (or the agent, when asked to run it) executes the commands
and judges the result against the expected output.

**Reference examples** (in this skill under `examples/`):
- `examples/test-mtv-4874.md` — a complete test doc
- `examples/test-mtv-4874-log-2026-12-16-15-11.md` — a run log produced during a run
- `examples/test-mtv-4874-run-2026-12-16-15-11.md` — a run-summary report produced after a run
- `examples/test-smoke-vmware-migration.md` — a smoke-test doc example (full cold migration of one small VM)
- `examples/test-smoke-vmware-migration-log-2026-12-17-09-50.md` — its run log
- `examples/test-smoke-vmware-migration-run-2026-12-17-09-50.md` — its run summary

---

## Workflow

The user asks for a test; the agent generates the doc. If the trigger message and
fetched references make everything clear, generate the complete doc in one go. If
details are missing and cannot be filled from the defaults below, converse with the
user to fill the gaps — then generate. Either way, do NOT run the test until the
user explicitly asks — the user reviews and iterates on the doc until it is ready
for testing.

### Defaults

| Field | Default |
|-------|---------|
| Namespace | `mtv-<number>-test` |
| Provider name | `<type>-test` |
| Plan name | `mtv-<number>-plan` |
| Doc file | `test-mtv-<number>.md` |
| TLS mode | `--provider-insecure-skip-tls` (lab) |
| VM name | `${VM:-my-test-vm}` |
| Credentials | Environment variable references (never hardcoded) |

All file names are **lowercase**.

---

### Step 1 — Understand what to test

The trigger message tells you what to test. The user may provide a Jira ticket, a
GitHub PR, a free-text description, or any combination.

- **Jira ticket** (e.g. `MTV-4911`) — fetch it: [ref-jira.md](ref-jira.md)
- **GitHub PR** — fetch it: [ref-github.md](ref-github.md)
- **Free text with no reference** — work from the description.

Evaluate sufficiency: a clear description of what to test (bug fix, feature,
regression) plus provider type plus repro steps or acceptance criteria. When
something essential is missing and has no default, ask the user for it — do not
fabricate. When something is unknown but has a sensible default, use the default
and note the assumption in the doc instead of asking.

---

### Step 2 — Gather environment information

If the test needs provider inventory (networks, VMs, storage, ...), prefer what the
ticket/PR already names. Otherwise explore with the provider's native CLI (`govc`
for vSphere, `aws ec2` for EC2, ...) — read-only commands are fine. Do NOT create
temporary namespaces/providers on the cluster just to explore during generation;
that needs the user's explicit go-ahead. When an inventory fact is unknown, write
the doc with a clear placeholder (e.g. `<SOURCE_NETWORK>`) and state the assumption
in Prerequisites — the user resolves these in review or at run time.

Collect only what is needed — an environment variable name is good enough:

| Information | When needed |
|---|---|
| Provider type (vsphere / ovirt / openstack / ova / openshift / hyperv / ec2 / azure / nutanix) | Always |
| Source provider URL | Always (except OVA and EC2) |
| Credentials (username / password / token) | Always (except OVA) |
| VM name(s) to migrate | When the test involves a migration plan |
| TLS mode (insecure-skip-tls or cacert) | Always (except OVA) |
| Any custom image or setting to override | When the ticket references a fix image |

**No sharing between tests.** Each test doc is fully self-contained: its own
namespace, its own providers, its own plan. Do not write tests that depend on
resources another test created.

Tell the user which environment variables they should set:
- vSphere: `GOVC_URL`, `GOVC_USERNAME`, `GOVC_PASSWORD`
- oVirt/RHV: `RHV_URL`, `RHV_USERNAME`, `RHV_PASSWORD`
- OpenStack: `OSP_URL`, `OSP_USERNAME`, `OSP_PASSWORD`, `OSP_DOMAIN_NAME`, `OSP_PROJECT_NAME`, `OSP_REGION_NAME`
- OVA: `OVA_URL`
- Remote OpenShift (source): `SOURCE_OCP_URL`, `SOURCE_OCP_TOKEN`
- HyperV: `HV_URL`, `HV_USERNAME`, `HV_PASSWORD`, `HV_SMB_URL`
- EC2: `EC2_REGION`, `EC2_ACCESS_KEY_ID`, `EC2_SECRET_ACCESS_KEY`, `EC2_TARGET_AZ`, `EC2_TARGET_REGION`
- Azure: `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_RESOURCE_GROUP` (omit to inventory the whole subscription — then a snapshot resource group is required)
- Nutanix: `NUTANIX_URL`, `NUTANIX_USERNAME`, `NUTANIX_PASSWORD`, `NUTANIX_PRISM_TYPE` (`central` or `element`), `NUTANIX_CLUSTER_UUID` (Prism Central only)

**Naming convention for OCP-to-OCP:** the remote OpenShift cluster is the *source*;
the local cluster (running MTV) is the *target*. Use the `SOURCE_` prefix for the
remote cluster's variables.

---

### Step 3 — Write the test doc

The default test directory is `tests/scenarios/` (relative to the repo root). If
`MTV_TESTS_DIR` is set and non-empty, use its value instead. Create the directory
if needed. `tests/scenarios/` is gitignored — test docs are private per developer.

Write `<test-dir>/test-mtv-<number>.md` (all lowercase). The doc **is** the test —
it replaces any separate plan or script. Mandatory structure:

````markdown
# MTV-<number> — <one-line summary>

<2–4 sentences: what this verifies and why. Link the ticket. State the expected
end-to-end outcome. Note any ticket-specific gotchas (fix image, settings overrides).>

## Prerequisites
- `oc` with the mtv plugin installed
- MTV installed on the cluster
- Environment variables set: <list>
- <Anything else: VM name, VDDK image for vSphere sources, fix image, ...>

## 1. <First step — usually: create the namespace>

```bash
<command>
```

Expected: <what the human should see>.

## 2. <Next step>

```bash
<command>
```

Expected: <expected output, shown inline as a ```text block when non-trivial>.

...

## N. Verify <the thing under test>

```bash
<simple, human-readable check command>
```

Expected output:

```text
<exact expected output>
```

## N+1. Cleanup

```bash
<exact delete commands>
```
````

Rules for the doc:

- **One command block per step**, with a one-line "Expected:" underneath. If the
  expected output is more than one line, show it as a ```text block.
- **Pass/fail is judged by a human** against the shown expected output, unless a
  simple human-readable bash command can decide it (e.g.
  `oc get provider … -o jsonpath='{.status.phase}'` — show the expected value).
  Never invent opaque assertion helpers.
- **`oc mtv` commands preferred** (`oc mtv create provider`, `oc mtv create plan`,
  `oc mtv start plan`, ...). Fall back to raw `oc`/YAML only where the CLI has no
  equivalent, and say so inline.
- **Providers**: use the commands in [ref-providers.md](ref-providers.md). Default
  to `--provider-insecure-skip-tls` for lab clusters; show `--cacert <file>` as the
  alternative for verified TLS. Never fetch certificates with helper functions.
  The blocks in ref-providers.md are defaults, not the full flag set — if the test
  scenario requires special provider fields, run `oc mtv create provider --help` to
  discover the additional options and add them to the command, noting why in the doc.
- **No automation scaffolding**: no `set -euo pipefail`, no `trap`, no helper
  functions, no exit codes, no "TEST PASSED/FAILED" banner logic. The doc is read
  and run by a human (or the agent) following it line by line.
- **Each doc is self-contained**: fresh namespace, fresh providers, no shared state
  with other tests. For multi-scenario coverage, use separate docs or clearly
  numbered sections with their own cleanup between scenarios — but never share
  namespaces/providers across tests.
- **Cleanup section last**, with the exact commands to delete everything the test
  created. The human (or agent) runs it when done, not automatically.
- **Never bypass tool safety defaults in cleanup commands**: use the tools'
  default behavior (e.g. `oc mtv delete plan` archives first to preserve
  history — do **not** add `--skip-archive`) unless the user explicitly
  asks for the override.
- **Simple commands only** — if a step needs more than a few lines of shell, it is
  too complex; restructure or split it.
- Number sections sequentially; section titles say what they do ("Create the
  provider", "Verify the secret is rejected", "Cleanup").

---

### Step 4 — Review, iterate, and (on request) run

Present the doc to the user. The user reviews it and iterates — ask what to change,
apply edits, repeat until the user is satisfied. There is no separate approval
ceremony: done means the user is happy with the doc.

**When the user asks the agent to run the test**, follow the doc step by step:

1. **Create a run log** next to the test doc at the start of the run:
   `<test-file-base>-log-<YYYY-MM-DD>-<HH>-<MM>.md`, all lowercase — identical base
   name as the test file plus `-log-<date>-<hour>-<minute>` and a `.md` extension
   (e.g. `test-mtv-4874.md` → `test-mtv-4874-log-2026-12-16-15-11.md`). Use the
   same `<YYYY-MM-DD>-<HH>-<MM>` timestamp as the run-summary report. Append to the
   log **as you go** — do not reconstruct it from memory at the end of the run.
2. Execute each section's commands in order, capturing output, and log every
   command and its output to the run log (see the log format below).
3. Compare actual output to the expected output shown in the doc. For judgment
   calls, apply human judgment and say so explicitly.
4. If a step fails, stop (unless the user asked to continue), report which step
   failed and why, and ask how to proceed. Log the failure and the decision in
   the run log as well.
5. Leave resources in place for inspection unless the user asks to clean up (then
   run the doc's cleanup section).
6. **Write a run-summary report** next to the test doc:
   `<test-file-base>-run-<YYYY-MM-DD>-<HH>-<MM>.md`, all lowercase — identical base name
   as the test file plus `-run-<date>-<hour>-<minute>` (e.g. `test-mtv-4874.md` →
   `test-mtv-4874-run-2026-12-16-15-11.md`). Mandatory structure:

````markdown
# MTV-<number> — <summary> — run summary — <YYYY-MM-DD HH:MM>

Run of `<test-file>` against cluster `<cluster-api-url>` (sanitized). Run window: <start>–<end>.
Full transcript with per-command notes: `<test-file-base>-log-<YYYY-MM-DD>-<HH>-<MM>.md`.

<Environment notes: env var sources, fresh namespaces or not, deviations from the doc.>

## Results

| Step | Expected | Actual | Result |
|---|---|---|---|
| 1 — <step> | <expected> | <actual> | PASS/FAIL |

**Result: PASS|FAIL** — <one-line verdict>.

## Cleanup status

<What was/ wasn't deleted; how to delete what remains.>
````

The run log is a markdown file and a chronological transcript:
one segment per step, with the bash command in a ```bash block, its output in a
```text block, and a short expected-vs-actual text underneath. Mandatory structure:

````markdown
# MTV-<number> — <summary> — run log — <YYYY-MM-DD HH:MM>

Run of `<test-file>` against cluster `<cluster-api-url>`. Run window: <start>–<end>.
(URLs and local file paths are sanitized per the "Sanitize printouts" rule.)

## Step 1 — <step title>

```bash
<exact command as run>
```

```text
<actual output, verbatim — trim to the relevant lines if huge, and note the trim>
```

- expected: <what the doc said to expect>
- actual:   <what actually happened, one line>
- meaning:  <PASS/FAIL + one line on what the result tells us>

## Step 2 — <step title>

```bash
<exact command as run>
```

```text
<actual output>
```

- expected: ...
- actual:   ...
- meaning:  ...
````

Rules for the log:

- **Append as you go** — write each entry right after the command runs, not from
  memory at the end.
- **Commands verbatim** — log the exact command line as executed, with env var
  *names* (never secret *values*).
- **Output verbatim** — paste real output in a ```text block; if it is huge, trim
  to the relevant lines and say so (`> output trimmed: ...`).
- **Sanitize printouts** — before writing any command, output, or note into the
  log or the run summary, strip or replace:
  - URLs and hostnames (cluster API URLs, inventory/route URLs, `*.apps.*`
    domains, vSphere/oVirt/OpenStack endpoints) with a placeholder such as
    `<cluster-api-url>` / `<inventory-url>`.
  - Local file paths (home directories, repo checkouts, kubeconfig paths, temp
    dirs) with a placeholder such as `<path>` / `<repo>`.
  Keep enough context to understand the step — the placeholder should say what
  kind of thing it was, not just that something was removed. Commands are still
  logged exactly as executed; only values pasted into the markdown are
  sanitized. This applies equally to the run-summary report and to any notes
  copied into it.
- **One expected / actual / meaning bullet list per step** — keep each to one
  line. `meaning` states PASS/FAIL and what the result implies
  (e.g. "provider auth works, safe to proceed").
- **Log failures and deviations too** — a failed command, a retry, or a deviation
  from the doc gets an entry, not just the happy path.
- The run log is the raw evidence; the run summary is the verdict. The summary's
  results table should be derivable from the log.

Report results honestly — if a step failed or was skipped, the table says so.
