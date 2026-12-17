# Provider Creation Commands

Use these `oc mtv create provider` command blocks in test docs. Pick the block that
matches the provider type. Default to `--provider-insecure-skip-tls` for lab clusters.

These blocks are sensible defaults, not an exhaustive flag list. If the test
scenario requires fields not shown here (e.g. `--esxi-clone-method` for vSphere,
`--hyperv-management-type` or `--smb-user`/`--smb-password` for HyperV,
`--azure-snapshot-resource-group` / `--azure-snapshot-sku` for Azure,
`--secret` to reference an existing credentials
secret, ...), run `oc mtv create provider --help`
to discover the full set of flags for the provider type, and add the needed flags to
the command in the doc. When you add non-default flags, note why in the doc (a
one-line comment or a sentence in Prerequisites) so the human reviewer knows it is
intentional.
For verified TLS, pass `--cacert @<file>` instead (note the `@` prefix — the CLI
loads the certificate from the file). Obtain the CA certificate out-of-band, e.g.
from the vCenter UI or the RHV engine PKI page — never fetch and trust it blindly
inside the doc.

## vSphere (insecure — lab default)

```bash
oc mtv create provider --name "${PROVIDER}" --type vsphere \
  --url "https://${GOVC_URL}/sdk" \
  --username "${GOVC_USERNAME}" \
  --password "${GOVC_PASSWORD}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

## vSphere (with CA cert)

```bash
oc mtv create provider --name "${PROVIDER}" --type vsphere \
  --url "https://${GOVC_URL}/sdk" \
  --username "${GOVC_USERNAME}" \
  --password "${GOVC_PASSWORD}" \
  --cacert @/path/to/ca.pem \
  -n "${NS}"
```

## oVirt / RHV

```bash
oc mtv create provider --name "${PROVIDER}" --type ovirt \
  --url "${RHV_URL}" \
  --username "${RHV_USERNAME}" \
  --password "${RHV_PASSWORD}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

## OpenStack

```bash
oc mtv create provider --name "${PROVIDER}" --type openstack \
  --url "${OSP_URL}" \
  --username "${OSP_USERNAME}" \
  --password "${OSP_PASSWORD}" \
  --provider-domain-name "${OSP_DOMAIN_NAME}" \
  --provider-project-name "${OSP_PROJECT_NAME}" \
  --provider-region-name "${OSP_REGION_NAME}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

## OVA

```bash
oc mtv create provider --name "${PROVIDER}" --type ova \
  --url "${OVA_URL}" \
  -n "${NS}"
```

## Remote OpenShift (source)

```bash
oc mtv create provider --name "${PROVIDER}" --type openshift \
  --url "${SOURCE_OCP_URL}" \
  --provider-token "${SOURCE_OCP_TOKEN}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

The remote OpenShift cluster is typically the **source** (where VMs live). Use the
`SOURCE_` prefix for its env vars. Pair with the local OpenShift provider below as
the target.

## HyperV

```bash
oc mtv create provider --name "${PROVIDER}" --type hyperv \
  --url "${HV_URL}" \
  --username "${HV_USERNAME}" \
  --password "${HV_PASSWORD}" \
  --smb-url "${HV_SMB_URL}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

## Azure

Service-principal credentials. Omit `--azure-resource-group` to inventory the whole
subscription — then `--azure-snapshot-resource-group` is required.

```bash
oc mtv create provider --name "${PROVIDER}" --type azure \
  --azure-tenant-id "${AZURE_TENANT_ID}" \
  --azure-subscription-id "${AZURE_SUBSCRIPTION_ID}" \
  --azure-client-id "${AZURE_CLIENT_ID}" \
  --azure-client-secret "${AZURE_CLIENT_SECRET}" \
  --azure-resource-group "${AZURE_RESOURCE_GROUP}" \
  -n "${NS}"
```

## Nutanix

Prism Central or Prism Element. For Prism Central, pass `--nutanix-cluster-uuid`.

```bash
oc mtv create provider --name "${PROVIDER}" --type nutanix \
  --url "${NUTANIX_URL}" \
  --username "${NUTANIX_USERNAME}" \
  --password "${NUTANIX_PASSWORD}" \
  --nutanix-prism-type "${NUTANIX_PRISM_TYPE:-central}" \
  --nutanix-cluster-uuid "${NUTANIX_CLUSTER_UUID}" \
  --provider-insecure-skip-tls \
  -n "${NS}"
```

## EC2

```bash
oc mtv create provider --name "${PROVIDER}" --type ec2 \
  --ec2-region "${EC2_REGION}" \
  --target-access-key-id "${EC2_ACCESS_KEY_ID}" \
  --target-secret-access-key "${EC2_SECRET_ACCESS_KEY}" \
  --target-az "${EC2_TARGET_AZ}" \
  --target-region "${EC2_TARGET_REGION}" \
  -n "${NS}"
```

## OpenShift (local cluster)

```bash
oc mtv create provider --name host --type openshift -n "${NS}"
```

The local OpenShift provider auto-detects the current cluster and needs no URL or
token. It is typically the target but can serve as the source.
