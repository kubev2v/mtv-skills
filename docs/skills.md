# Skills Quick Reference

Short description of each skill — what it does, when it kicks in, and what triggers it.

---

### [cli-tools-setup](../skills/cli-tools-setup/SKILL.md)

Installs and configures the CLI tools (`oc mtv`, `oc metrics`, `oc debug-queries`).

**When used:** CLI tools are missing or the user asks to set up / install the tools.
**Triggered by:** "install the CLI tools", "set up the tools", or when another skill detects a missing dependency.

---

### [check-ocp-health](../skills/check-ocp-health/SKILL.md)

Runs a general OpenShift cluster health check — nodes, operators, pods, etcd, networking, certificates.

**When used:** The cluster is unhealthy, nodes are NotReady, operators are degraded, pods are crashing, or a general diagnosis is needed.
**Triggered by:** "check cluster health", "why are nodes NotReady", "operators degraded", "pods crashing".

---

### [check-ceph-health](../skills/check-ceph-health/SKILL.md)

Diagnoses Ceph/ODF storage health — OSDs, placement groups, capacity, CSI provisioners, PVCs.

**When used:** PVCs are stuck in Pending, storage provisioning fails, Ceph is degraded or full, or storage needs diagnosis.
**Triggered by:** "is Ceph healthy", "PVC stuck Pending", "OSDs full", "storage not provisioning".

---

### [debug-ceph](../skills/debug-ceph/SKILL.md)

Runs live `ceph` / `rbd` CLI inside Rook/ODF mon pods to debug capacity and reclaim stuck storage.

**When used:** Ceph is `HEALTH_ERR` / `OSD_FULL`, PVs are stuck Terminating/Released, CSI cannot provision or delete volumes, or the user wants Ceph shell commands.
**Triggered by:** "run ceph commands", "debug Ceph on the mon", "clean Ceph storage", "PVs stuck Terminating", "raise full ratio".

---

### [troubleshoot-virt](../skills/troubleshoot-virt/SKILL.md)

Troubleshoots stuck VMs and migrations in OpenShift Virtualization and MTV/Forklift.

**When used:** VMs won't start, DataVolumes are stuck, migrations fail, or cluster resources are exhausted.
**Triggered by:** "VM won't start", "DataVolume stuck", "migration failed", "virt-launcher pod error".

---

### [mtv-test](../skills/mtv-test/SKILL.md)

Generates human-followable markdown e2e test docs for MTV/Forklift bugs and features (numbered steps, `oc mtv` commands, expected output inline), then runs them on request, logging each command and its output to a run log and writing a run-summary report.

**When used:** The user wants to create a test, verify a bug fix, or build an e2e verification test.
**Triggered by:** "write a test for MTV-4911", "create a test", "test this bug fix", or any Jira ticket (MTV-NNN) mentioned together with testing.

---

### [observe-metrics](../skills/observe-metrics/SKILL.md)

Queries Prometheus/Thanos metrics — metric discovery, instant queries, range queries, and gnuplot charts.

**When used:** The user wants to check cluster metrics, monitor network traffic, storage I/O, pod resource usage, or VM migration throughput.
**Triggered by:** "show me network traffic", "plot CPU usage", "discover metrics for ceph", "migration throughput chart".

---

### [govc-vsphere](../skills/govc-vsphere/SKILL.md)

Manages VMware vSphere virtual machines using the `govc` CLI — create, clone, snapshot, power on/off, disk and datastore operations.

**When used:** The user wants to create, clone, snapshot, power-manage, or inspect VMs on vSphere/vCenter/ESXi.
**Triggered by:** "create a VM on vSphere", "snapshot this VM", "power off the VM", "list VMs in vCenter".

---

### [reinstall-mtv](../skills/reinstall-mtv/SKILL.md)

Cleans an existing MTV/Forklift installation off an OpenShift cluster and reinstalls it from a build (Konflux FBC `on-pr-*`) index image. Phase 1 checks whether MTV is installed and removes it, with MTV-specific removal gotchas (deletion order, finalizers, broken catalogs blocking OLM); Phase 2 redeploys MTV from the build image via CatalogSource → Subscription → ForkliftController CR. Phase 2 is written as human-followable numbered steps with expected output inline.

**When used:** The user wants to wipe and reinstall MTV, deploy a custom/PR MTV build, or reinstall MTV cleanly on a cluster.
**Triggered by:** "reinstall MTV", "clean and reinstall MTV", "deploy MTV from this build image", "remove MTV completely".


---

### [kubectl-mtv](../skills/kubectl-mtv/SKILL.md)

Runs end-to-end VM migrations from vSphere, oVirt, OpenStack, OVA, EC2, or HyperV into OpenShift Virtualization (KubeVirt) using the `oc mtv` CLI.

**When used:** The user wants to create providers, browse source inventory, create migration plans, start migrations, or monitor progress.
**Triggered by:** "migrate my VMs from vSphere", "create a migration plan", "list inventory VMs", "check migration status".

---

### [kubectl-virt](../skills/kubectl-virt/SKILL.md)

Creates and manages KubeVirt virtual machines on OpenShift/Kubernetes — create, start, stop, SSH, console, live-migrate.

**When used:** The user wants to create, start, stop, or access VMs running on OpenShift Virtualization.
**Triggered by:** "create a Fedora VM", "start the VM", "SSH into my VM", "stop all VMs".
