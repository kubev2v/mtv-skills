# Smoke test — VMware cold migration — run log — 2026-12-17 09:50

Run of `test-smoke-vmware-migration.md` against cluster `https://api.cluster.example.com:6443` (context `example-context/api.cluster.example.com:6443/system:admin`). Run window: 2026-12-17T09:50:59Z–2026-12-17T09:56:30Z.

> Sanitized copy for the shared skills repo: cluster URL/context, VM id/guest OS/name, image reference, and secret suffix are placeholders.


Deviations from the doc:
- `VDDK_IMAGE` is not exported in this shell; the run exported it from a differently-named pre-existing export of the same image (name withheld). The doc assumes `VDDK_IMAGE` exists.
- The Step 7 wait loop additionally prints the current phase each iteration (doc's optional loop only prints dots).
- Previous run's artifacts (VM, plan, providers, PVCs, namespace) were deleted before this run; global `vddk_image` was already set from the previous run and remains set.

## Step 1 — Namespace

```bash
oc create namespace "$NS" && oc project "$NS"
```

```text
namespace/smoke created
Now using project "smoke" on server "https://api.cluster.example.com:6443".
```

- expected: namespace created
- actual:   created; project set to `smoke`
- meaning:  PASS — fresh namespace

## Step 2 — Set the VDDK init image

```bash
oc mtv settings set --setting vddk_image --value "${VDDK_IMAGE}"
oc mtv settings get --setting vddk_image
```

```text
Setting 'vddk_image' updated to '<vddk-image>'
<vddk-image>
```

- expected: `settings get` prints the image just set
- actual:   prints it
- meaning:  PASS — setting applied

## Step 3 — host provider

```bash
oc mtv create provider --name host --type openshift -n "$NS"
oc wait provider.forklift.konveyor.io/host -n "$NS" --for=condition=Ready --timeout=300s
```

```text
provider/host created
provider.forklift.konveyor.io/host condition met
```

- expected: provider Ready
- actual:   condition met
- meaning:  PASS — local cluster auto-detected as target

## Step 4 — vSphere provider

```bash
oc mtv create provider --name vsphere --type vsphere \
  --url "https://${GOVC_URL}/sdk" \
  --username "${GOVC_USERNAME}" \
  --password "${GOVC_PASSWORD}" \
  --provider-insecure-skip-tls \
  -n "$NS"
oc wait provider.forklift.konveyor.io/vsphere -n "$NS" --for=condition=Ready --timeout=300s
```

```text
provider/vsphere created
Created secret 'vsphere-vsphere-<suffix>' for provider authentication
provider.forklift.konveyor.io/vsphere condition met
```

- expected: provider Ready
- actual:   condition met
- meaning:  PASS — provider auth works

## Step 5 — inventory check

```bash
oc mtv get inventory vm --provider vsphere -n "$NS" | grep -i "$VM"
```

```text
smoke-test-vm                                  <vm-id>  Off    2    2.0 GB   0.8 GB      <guest-os>              0/4/0             
```

- expected: one line for the VM
- actual:   one line, powered off
- meaning:  PASS — VM present in inventory

## Step 6 — plan

```bash
oc mtv create plan --name smoke-plan --source vsphere --vms "${VM}" -n "$NS"
oc wait plan/smoke-plan -n "$NS" --for=condition=Ready --timeout=300s
```

```text
No target provider specified, using default OpenShift provider: host
No target namespace specified, using plan namespace: smoke
plan/smoke-plan created
plan.forklift.konveyor.io/smoke-plan condition met
```

- expected: plan Ready
- actual:   condition met
- meaning:  PASS — default target/namespace accepted

## Step 7 — start migration and wait

```bash
oc mtv start plan --name smoke-plan -n "$NS"
```

```text
Migration started for plan 'smoke-plan' in namespace 'smoke'
```

```bash
while ! oc wait plan/smoke-plan -n "$NS" --for=jsonpath='{.status.migration.vms[0].phase}'=Completed --timeout=30s 2>/dev/null; do
  printf '.'
  oc get plan smoke-plan -n "$NS" -o jsonpath='{.status.migration.vms[0].phase}{"\n"}'
  sleep 20
done
```

```text
.ConvertGuest
.ConvertGuest
.ConvertGuest
.CopyDisksVirtV2V
.CreateVM
plan.forklift.konveyor.io/smoke-plan condition met
DONE (09:56:30Z)
```

- expected: per-VM phase reaches `Completed`
- actual:   sequence `ConvertGuest → CopyDisksVirtV2V → CreateVM → Completed`; `oc wait` jsonpath condition met (this wait loop differs from the doc's example loop only by printing the current phase each iteration)
- meaning:  PASS — migration succeeded

## Step 8 — verify migrated VM

```bash
oc get vm -n "$NS"
oc get plan smoke-plan -n "$NS" -o jsonpath='{.status.migration.vms[0].phase}{"\n"}'
oc get plan smoke-plan -n "$NS" -o jsonpath='{.status.migration.vms[0].conditions}' | python3 -m json.tool
oc get vm "${VM}" -n "$NS" -o jsonpath='{.status.printableStatus}{"\n"}'
```

```text
NAME        AGE   STATUS    READY
smoke-test-vm   24s   Stopped   False
Completed
[
    {
        "category": "Advisory",
        "durable": true,
        "lastTransitionTime": "2026-12-17T09:56:11Z",
        "message": "The VM migration has SUCCEEDED.",
        "status": "True",
        "type": "Succeeded"
    }
]
Stopped
```

- expected: VM exists in `smoke`; phase `Completed`; `Succeeded=True`
- actual:   VM present; phase `Completed`; condition `Succeeded=True`
- meaning:  PASS — smoke test goal met

## Cleanup status

Not run (left in place for inspection). See the run summary for the commands.
