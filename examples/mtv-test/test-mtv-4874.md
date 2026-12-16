# MTV-4874 — Manual Network Map uses NAD UID instead of namespace name

Jira: https://redhat.atlassian.net/browse/MTV-4874

Verify that when a Network Map is created manually with `oc mtv create mapping network`
(not as part of a migration plan), `spec.map[].destination.namespace` is set to the
namespace **name** — not to the Network Attachment Definition's UID. The bug caused
migrated VMs to fail to start because the system could not locate the NAD via the
incorrect UUID reference. No migration is run; this test only checks the created map.

## Prerequisites

- `oc` with the mtv plugin installed
- MTV installed on the cluster
- Environment variables set: `GOVC_URL`, `GOVC_USERNAME`, `GOVC_PASSWORD`
- A vSphere provider with at least one network (e.g. "VM Network")

## 1. Create the namespace

```bash
oc create namespace mtv-4874
```

Expected: `namespace/mtv-4874 created`.

## 2. Create two L2 Network Attachment Definitions (OVN-Kubernetes overlay)

```bash
cat <<EOF | oc apply -f -
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: test-l2-network-1
  namespace: mtv-4874
spec:
  config: |
    {
      "cniVersion": "0.3.1",
      "name": "test-l2-network-1",
      "type": "ovn-k8s-cni-overlay",
      "topology": "layer2",
      "netAttachDefName": "mtv-4874/test-l2-network-1"
    }
---
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: test-l2-network-2
  namespace: mtv-4874
spec:
  config: |
    {
      "cniVersion": "0.3.1",
      "name": "test-l2-network-2",
      "type": "ovn-k8s-cni-overlay",
      "topology": "layer2",
      "netAttachDefName": "mtv-4874/test-l2-network-2"
    }
EOF
```

Expected: `networkattachmentdefinition.k8s.cni.cncf.io/test-l2-network-1 created` and
`networkattachmentdefinition.k8s.cni.cncf.io/test-l2-network-2 created`.

## 3. Create the vSphere source provider and the OpenShift destination provider

```bash
oc mtv create provider --name vsphere-src --type vsphere \
  --url "https://${GOVC_URL}/sdk" \
  --username "${GOVC_USERNAME}" \
  --password "${GOVC_PASSWORD}" \
  --provider-insecure-skip-tls \
  -n mtv-4874

oc mtv create provider --name host --type openshift -n mtv-4874
```

Expected: both providers are created. Then wait for Ready:

```bash
oc wait provider.forklift.konveyor.io/vsphere-src -n mtv-4874 \
  --for=condition=Ready --timeout=300s
oc wait provider.forklift.konveyor.io/host -n mtv-4874 \
  --for=condition=Ready --timeout=300s
```

Expected: `provider.forklift.konveyor.io/vsphere-src condition met` and
`provider.forklift.konveyor.io/host condition met`.

## 4. List source networks in the vSphere inventory

```bash
oc mtv get inventory network --provider vsphere-src -n mtv-4874
```

Expected: a list of network names. Pick one (e.g. `VM Network`) and use it as
`<SOURCE_NETWORK>` below.

## 5. Create a manual Network Map

```bash
oc mtv create mapping network --name test-networkmap \
  --source vsphere-src \
  --target host \
  --network-pairs "<SOURCE_NETWORK>:test-l2-network-1" \
  -n mtv-4874
```

Expected: `Network map 'test-networkmap' created` (or similar success message).

## 6. Verify the destination namespace is the namespace name, not the NAD UID

```bash
oc get networkmap test-networkmap -n mtv-4874 \
  -o jsonpath='{.spec.map[0].destination.namespace}{"\n"}'
```

Expected output (exactly):

```text
mtv-4874
```

Cross-check against the NAD's UID — the map must NOT contain this value:

```bash
oc get network-attachment-definition test-l2-network-1 -n mtv-4874 \
  -o jsonpath='{.metadata.uid}{"\n"}'
```

Expected output: a UUID (e.g. `e1becbe0-1e4e-4209-9f41-09d60804f5c1`). The two
commands must print **different** values, and the first must print `mtv-4874`.

Optional: inspect the full map and confirm the other fields:

```bash
oc mtv get mapping test-networkmap -n mtv-4874 -o yaml
```

Expected: `destination.name: test-l2-network-1` and `destination.type: multus`.

## Pass criteria

- The Network Map is created successfully
- `spec.map[0].destination.namespace` equals `mtv-4874` (the namespace name)
- `spec.map[0].destination.namespace` does NOT match the NAD's UID
- `destination.name` equals `test-l2-network-1`, `destination.type` equals `multus`

## Fail criteria

- `destination.namespace` is a UUID matching the NAD's UID
- Network Map creation fails

## Cleanup

```bash
oc mtv delete mapping network test-networkmap -n mtv-4874
oc mtv delete provider --name vsphere-src -n mtv-4874
oc mtv delete provider --name host -n mtv-4874
oc delete namespace mtv-4874
```

Deleting the namespace removes the NADs and the map as well.
