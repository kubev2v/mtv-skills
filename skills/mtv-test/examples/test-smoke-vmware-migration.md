# Smoke test — cold migration from VMware to OpenShift

Minimal end-to-end smoke test for MTV: migrate one small, powered-off VMware
VM from vSphere into the local OpenShift cluster and verify it lands and
converts. No ticket coverage goals — this exists to answer "is the pipeline
fundamentally working?" before running heavier suites.

The VM is hardcoded below via `VM` (a small, powered-off lab VM). Override it
to use a different VM.

## Prerequisites

- `oc` with the `mtv` plugin installed
- MTV installed and running in `konveyor-forklift`
- Environment variables set: `GOVC_URL`, `GOVC_USERNAME`, `GOVC_PASSWORD`, `VDDK_IMAGE`

```bash
export NS=smoke
export VM=smoke-test-vm   # small (~1 GB allocated of 24 GB disk), powered off, 2 vCPU / 2 GB
```

Notes on the example VM: a small powered-off lab VM was used (single 24 GB
disk, ~1 GB committed). Any small powered-off VM works; export a different
`VM` before starting.

## 1. Create the test namespace

```bash
oc create namespace "$NS"
oc project "$NS"
```

## 2. Set the VDDK init image

Sets the global `vddk_image` for all vSphere providers (takes effect for
providers created afterwards, and is used at migration time):

```bash
oc mtv settings set --setting vddk_image --value "${VDDK_IMAGE}"
oc mtv settings get --setting vddk_image
```

Expected: `oc mtv settings get` prints the image you set. If it prints
`(not set)`, stop and fix before continuing.

## 3. Create the local OpenShift (host) target provider

```bash
oc mtv create provider --name host --type openshift -n "$NS"

oc wait provider.forklift.konveyor.io/host -n "$NS" --for=condition=Ready --timeout=300s
```

Expected: provider becomes `Ready` (auto-detects the local cluster API).

## 4. Create the vSphere source provider

```bash
oc mtv create provider --name vsphere --type vsphere \
  --url "https://${GOVC_URL}/sdk" \
  --username "${GOVC_USERNAME}" \
  --password "${GOVC_PASSWORD}" \
  --provider-insecure-skip-tls \
  -n "$NS"

oc wait provider.forklift.konveyor.io/vsphere -n "$NS" --for=condition=Ready --timeout=300s
```

Expected: provider becomes `Ready`. On failure: `oc mtv describe provider --name vsphere -n "$NS"`.

## 5. Verify the VM is visible in the inventory

```bash
oc mtv get inventory vm --provider vsphere -n "$NS" | grep "$VM"
```

Expected: one line for `smoke-test-vm` (or the VM you exported). If it does not
appear, stop — the plan in the next step will fail to reference it.

## 6. Create the migration plan

Cold migration (default), auto network/storage mappings, target defaults to
the local OpenShift provider:

```bash
oc mtv create plan --name smoke-plan --source vsphere \
  --vms "${VM}" \
  -n "$NS"

oc wait plan/smoke-plan -n "$NS" --for=condition=Ready --timeout=300s
```

Expected: plan becomes `Ready`.

## 7. Start the migration

```bash
oc mtv start plan --name smoke-plan -n "$NS"
```

Poll for phase:

```bash
oc get plan smoke-plan -n "$NS" -o jsonpath='{.status.migration.vms[0].phase}{"\n"}'
```

Or optionally loop until the plan completes (prints a dot per timeout, loops forever):

```bash
while ! oc wait plan/smoke-plan -n "$NS" --for=jsonpath='{.status.migration.vms[0].phase}'=Completed --timeout=15s; do
  printf '.'
done
```

Expected VM phases (per `.status.migration.vms[0].phase`): `Started → ... → CopyDisks → ... → Completed`
(intermediate phase names vary by version and migration type). Completion is reported per VM: `.status.migration.vms[0].phase` =
`Completed` plus VM condition `Succeeded=True`.

## 8. Verify the migrated VM

```bash
oc get vm -n "$NS"
oc get vm "${VM}" -n "$NS" -o jsonpath='{.status.printableStatus}{"\n"}' 2>&1
```

Expected: the VM exists in namespace `smoke`. (It is not started by default —
`--target-power-state` defaults to match source, and the source is powered
off.)

## Pass criteria

- Migration plan starts and reaches per-VM phase `Completed`
- The VM's `Succeeded` condition is `True` ("The VM migration has SUCCEEDED.")
- The migrated VM CR exists in namespace `smoke`

## Fail criteria

- Any VM condition `Failed` or `Canceled` is `True`
- Per-VM phase stays below `Completed` (or terminates in an error phase)
- No VM CR appears in `smoke` after plan completion

## Cleanup

```bash
oc mtv delete plan --name smoke-plan -n "$NS"
oc mtv delete provider --name vsphere,host -n "$NS"
oc delete vm "${VM}" -n "$NS"
oc delete pvc --all -n "$NS"
oc delete namespace "$NS"
```

The source VM in vSphere is not modified by a cold migration.
