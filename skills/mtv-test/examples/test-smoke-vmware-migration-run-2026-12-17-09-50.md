# Smoke test — VMware cold migration — run summary — 2026-12-17 09:50

Run of `test-smoke-vmware-migration.md` against cluster `https://api.cluster.example.com:6443` (context `example-context/api.cluster.example.com:6443/system:admin`). Run window: 2026-12-17T09:50:59Z–2026-12-17T09:56:30Z.
Full transcript with per-command notes: `test-smoke-vmware-migration-log-2026-12-17-09-50.md`.

Environment notes:
- Previous run's artifacts were deleted first (VM `smoke-test-vm`, plan, both providers, PVCs, namespace `smoke`) so the doc could run against a fresh namespace.
- `VDDK_IMAGE` is not exported in this shell; the run exported it from a differently-named pre-existing export of the same image (name withheld). The doc assumes `VDDK_IMAGE` exists.
- Global `vddk_image` was already set from the previous run (it is no longer unset by the doc's cleanup); re-setting it was a no-op.
- VM: `smoke-test-vm` (id `<vm-id>`, <guest-os>, powered off, 2 vCPU / 2 GB, ~0.8 GB committed).
- Migration: cold, default auto network/storage mappings, target = local `host` provider, target namespace = `smoke`.

Observed VM phase sequence (polled, phases between polls may be missed): `ConvertGuest → CopyDisksVirtV2V → CreateVM → Completed`.

## Results

| Step | Expected | Actual | Result |
|---|---|---|---|
| 1 — namespace | `smoke` created | created | PASS |
| 2 — vddk_image setting | `settings get` prints image | prints the image just set | PASS |
| 3 — host provider | Ready | condition met | PASS |
| 4 — vsphere provider | Ready | condition met | PASS |
| 5 — inventory check | VM listed | `smoke-test-vm <vm-id> Off … <guest-os>` | PASS |
| 6 — plan create + Ready | Ready | condition met; defaulted target `host`, namespace `smoke` | PASS |
| 7 — migration | completes | VM phase `Completed`; condition `Succeeded=True` ("The VM migration has SUCCEEDED.") | PASS |
| 8 — verify VM | VM exists in `smoke` | `smoke-test-vm` present, `Stopped` (source off) | PASS |

**Result: PASS** — cold migration of `smoke-test-vm` completed end to end.

## Cleanup status

Not run (left in place for inspection). To clean up:

```bash
oc mtv delete plan --name smoke-plan -n smoke
oc mtv delete provider --name vsphere,host -n smoke
oc delete vm smoke-test-vm -n smoke
oc delete pvc --all -n smoke
oc delete namespace smoke
```

The source VM in vSphere was not modified (cold migration). The global `vddk_image` setting remains set cluster-wide.
