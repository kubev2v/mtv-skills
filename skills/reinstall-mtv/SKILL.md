---
name: reinstall-mtv
description: Clean an existing MTV/Forklift installation from an OpenShift cluster and reinstall it from a build (Konflux FBC) index image. Use when the user wants to wipe MTV and redeploy it from a PR/CI build, reinstall MTV cleanly, remove all MTV resources, or deploy a custom MTV operator build onto a cluster.
---

# Clean and Reinstall MTV from a Build Image

Two phases:

1. **Clean** — if MTV is installed, remove it completely (destructive). Skip if the
   cluster has no MTV.
2. **Reinstall** — deploy MTV from a build index image (e.g. a Konflux FBC `on-pr-*` image).

Konflux build images reference operand images via `ImageDigestMirrorSet`; without it,
operand pods may fail with `ImagePullBackOff`. See "IDMS note" at the end before installing
a Konflux build.

---

## Phase 1 — Remove existing MTV (only if installed)

First check whether MTV is present and CNV is installed:

```bash
oc whoami && oc whoami --show-server
oc get csv -n openshift-cnv            # CNV must be present
oc get csv -A | grep -i forklift       # what MTV is installed, if any
oc get forkliftcontroller -A 2>/dev/null
```

If no forklift CSVs and no ForkliftController CRs are found, the cluster is clean — skip to
Phase 2. Otherwise remove MTV
completely (subscription, ForkliftController CR, CSVs/InstallPlans, forklift CRDs,
the `openshift-mtv` / `konveyor-forklift` namespaces, forklift catalog sources, webhooks,
forklift OAuthClients and ImageDigestMirrorSets). Confirm the target cluster with the user
first. Done right, `oc get csv -A | grep -i forklift` prints nothing
and the namespaces are gone.

Gotchas that generic removal instructions miss:

- **Delete in operator order**: subscription first (stops OLM reinstalling), then the
  ForkliftController CR, then wait for operator-managed pods to terminate, then CSV/InstallPlan,
  then CRDs, then namespaces. Deleting CRDs/namespaces before the operator finishes teardown
  leaves resources stuck.
- **Finalizers**: the ForkliftController CR and its CRD carry finalizers. If the CR/CRD or the
  namespace gets stuck in `Terminating`, patch the finalizers out (`oc patch ... --type=json
  -p='[{"op":"remove","path":"/metadata/finalizers"}]'` for CRDs/CRs, `/spec/finalizers` for a
  stuck namespace).
- **Broken catalog sources block reinstall**: OLM checks ALL catalogs during dependency
  resolution — a single broken catalog (ImagePullBackOff pod or `TRANSIENT_FAILURE`) anywhere
  in `openshift-marketplace` prevents the new subscription from resolving, even if it points at
  a healthy catalog. Detect and delete broken catalogs (keep Red Hat defaults:
  `redhat-operators`, `redhat-marketplace`, `certified-operators`, `community-operators`,
  `hco-catalogsource`, `ocs-catalogsource`).
- **Leftover forklift ImageDigestMirrorSets**: Konflux builds add IDMS entries; stale ones
  pointing at old snapshots can shadow the new build's images. Delete forklift FBC IDMS objects.

---

## Phase 2 — Reinstall from a build image

Set the build image and catalog name:

```bash
NS="${NS:-openshift-mtv}"
INDEX_IMAGE="<registry>/<org>/<catalog-image>:<tag>"   # <-- the full build image path, provided by the user
SOURCE="mtv-build-<tag>"                                # <-- catalog name, arbitrary but must match Subscription
```

### 2.1 CatalogSource for the build image

```bash
oc apply -f - <<EOF
apiVersion: operators.coreos.com/v1alpha1
kind: CatalogSource
metadata:
  name: ${SOURCE}
  namespace: openshift-marketplace
spec:
  displayName: MTV build catalog
  publisher: Red Hat
  sourceType: grpc
  image: ${INDEX_IMAGE}
EOF
```

### 2.2 Wait for the catalog to be READY

```bash
oc get catalogsource "${SOURCE}" -n openshift-marketplace -w   # Ctrl-C when READY
```

If the catalog pod goes `ImagePullBackOff`, the tag is wrong or expired — pick a newer build.

### 2.3 Check which channels the catalog publishes

```bash
CATALOG_POD=$(oc get pods -n openshift-marketplace --no-headers | awk -v s="${SOURCE}" '$1 ~ s {print $1; exit}')
oc exec -n openshift-marketplace "${CATALOG_POD}" -- cat /configs/mtv-operator/catalog.json \
  | grep -A1 '"olm.channel"' | grep '"name"'
# expect e.g. "release-v2.11" (RC builds) or "dev-preview" (devel builds)
```

### 2.4 Namespace + OperatorGroup

```bash
oc apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${NS}
---
apiVersion: operators.coreos.com/v1
kind: OperatorGroup
metadata:
  name: mtv
  namespace: ${NS}
spec:
  targetNamespaces:
    - ${NS}
EOF
```

### 2.5 Subscription (set CHANNEL to what step 2.3 printed)

```bash
CHANNEL="release-v2.11"   # <-- adjust
oc apply -f - <<EOF
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata:
  name: mtv-operator
  namespace: ${NS}
spec:
  channel: ${CHANNEL}
  installPlanApproval: Automatic
  name: mtv-operator
  source: ${SOURCE}
  sourceNamespace: openshift-marketplace
EOF
```

### 2.6 Wait for the operator CSV to succeed

```bash
oc get csv -n "${NS}" -w        # Ctrl-C when forklift-operator CSV shows Succeeded
```

If it sticks in `Installing` with `ImagePullBackOff`, see "IDMS note" below. If OLM resolution
fails, a broken catalog source elsewhere in the cluster can block it — see the "broken catalog
sources" gotcha in Phase 1.

### 2.7 ForkliftController CR

```bash
oc apply -f - <<EOF
apiVersion: forklift.konveyor.io/v1beta1
kind: ForkliftController
metadata:
  name: forklift-controller
  namespace: ${NS}
spec:
  feature_ui_plugin: "true"
  feature_cli_download: "true"
  feature_ocp_live_migration: "true"
  feature_validation: "true"
  feature_volume_populator: "true"
EOF
```

### 2.8 Verify

```bash
oc get forkliftcontroller -n "${NS}"
oc get pods -n "${NS}"
oc get csv -n "${NS}"
```

Expected: `forklift-controller` CR exists, all pods `Running`, CSV phase `Succeeded`.

---

## Using an index image built from source (upstream dev builds)

The same Phase 2 flow works for an index image built from a source checkout of the operator
(e.g. the forklift Makefile). Differences:

- **Push order**: push the bundle image first, then the index image — the index references
  the bundle as a build input, so an index pushed before its bundle installs nothing pullable.
- **Channel**: upstream dev catalogs publish a `development` channel, not `release-vX.Y` —
  step 2.3 prints it; use that.
- **Namespace**: use `NS=konveyor-forklift`, not `openshift-mtv`.
- **Pullability**: the cluster must be able to pull the registry/org used at build time;
  for a private registry, add a pull secret to `openshift-marketplace` (and to the operand
  namespace) before creating the CatalogSource.
- **No IDMS needed**: dev images reference their registry directly; the IDMS note below is
  specific to Konflux builds that digest-pin operand images on internal registries.
- **Version**: dev builds often use a placeholder version (e.g. 99.0.0); judge success by CSV
  phase `Succeeded`, not by the version string.

## IDMS note (Konflux build images)

Konflux FBC images pin operand images by digest on internal registries. OpenShift needs an
`ImageDigestMirrorSet` mapping those repos to a registry the cluster can pull from, otherwise
pods fail with `ImagePullBackOff`. The build pipeline that
produced your Konflux image typically also publishes a matching IDMS manifest — apply the IDMS
that corresponds to your build, or mirror the operand images and add your own IDMS. Do not skip
this for Konflux builds. GA/release images from `redhat-operators` need no IDMS. If you are
unsure whether your build needs one, ask whoever produced the build image.

## Self-Learning Rule

```bash
oc get catalogsource --help
oc create imagedigestmirrorset --help
ocm get clusterversion 2>/dev/null || oc get clusterversion
```
