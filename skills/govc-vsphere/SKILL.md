---
name: govc-vsphere
description: Use govc to manage VMware vSphere virtual machines. Use this skill when the user wants to create, clone, snapshot, power on/off, or manage VMs on vSphere/vCenter/ESXi.
---

# govc - vSphere VM Management

`govc` is a CLI built on the govmomi Go library for automating VMware vSphere operations.

## Safety Rule

**State-changing vSphere operations require explicit user approval before you
run them**: removing/creating/reverting snapshots (including `snapshot.remove
'*'`), setting/unsetting VM configuration (`vm.change`, CBT, ExtraConfig,
hardware/disk changes), and power operations. Read-only commands (`vm.info`,
`snapshot.tree`, `find`, `object.collect`, ...) are fine. When following a test
doc, approval covers only the mutating steps written in the doc — anything
improvised beyond it means stop and ask.

## Installation

> Installation methods, PATH setup, and verification: [ref-install.md](ref-install.md)

## Connection Setup

Set environment variables for vCenter/ESXi connectivity:

```bash
export GOVC_URL=vcenter.example.com
export GOVC_USERNAME=admin@vsphere.local
export GOVC_PASSWORD='secret'
export GOVC_INSECURE="${GOVC_INSECURE:-false}"  # set to 'true' only for lab/test environments without valid certificates
```

Optional defaults to avoid repeating `-dc`, `-ds`, `-pool`, `-net` on every command:

```bash
export GOVC_DATACENTER=mydc
export GOVC_DATASTORE=datastore1
export GOVC_NETWORK='VM Network'
export GOVC_RESOURCE_POOL=/mydc/host/mycluster/Resources
```

Verify connectivity:

```bash
govc about
govc datacenter.info
```

## Getting Help

Always check built-in help for flags and usage:

```bash
govc -h                      # list all commands
govc <command> -h            # flags for a specific command
```

## Inventory Browsing

```bash
govc ls                                 # top-level inventory
govc ls /mydc/vm                        # VMs folder
govc ls -l /mydc/network                # networks with types
govc ls -l /mydc/datastore              # datastores with types

govc find / -type m                     # all VMs (managed entities)
govc find / -type m -name 'prod-*'      # VMs matching a name pattern
govc find / -type h                     # all hosts

govc datacenter.info
govc host.info /mydc/host/mycluster/*   # all hosts in a cluster
govc datastore.info datastore1
```

## VM Lifecycle

### Create a VM

```bash
govc vm.create -m 2048 -c 2 -g ubuntu64Guest \
  -net.adapter vmxnet3 -disk.controller pvscsi \
  -disk 20GB -ds datastore1 my-vm
```

### Clone a VM or template

```bash
govc vm.clone -vm template-vm -ds datastore1 new-vm
govc vm.clone -vm template-vm -link new-vm              # linked clone
govc vm.clone -vm template-vm -snapshot base-snap new-vm # clone from snapshot
```

### Power operations

```bash
govc vm.power -on=true my-vm          # power on
govc vm.power -s=true my-vm           # graceful guest shutdown
govc vm.power -off=true my-vm         # force power off
govc vm.power -r=true my-vm           # reset
govc vm.power -suspend=true my-vm     # suspend
```

### VM info and IP

```bash
govc vm.info my-vm
govc vm.info -r my-vm                 # include resource usage
govc vm.info -json my-vm              # JSON output
govc vm.ip my-vm                      # wait for and print guest IP
govc vm.ip -v4 -a my-vm              # IPv4 only, all NICs
```

### Modify a VM

```bash
govc vm.change -vm my-vm -m 4096             # change memory (MB)
govc vm.change -vm my-vm -c 4               # change CPU count
govc vm.change -vm my-vm -e guestinfo.data=value  # set ExtraConfig
```

### Destroy a VM

```bash
govc vm.destroy my-vm
```

> Full flag tables and additional examples: [ref-commands.md](ref-commands.md)

## Snapshots

```bash
govc snapshot.create -vm my-vm before-update   # create snapshot
govc snapshot.tree -vm my-vm                   # list snapshots
govc snapshot.tree -vm my-vm -D -i             # with dates and IDs
govc snapshot.revert -vm my-vm before-update   # revert to snapshot
govc snapshot.remove -vm my-vm before-update   # delete snapshot
govc snapshot.remove -vm my-vm '*'             # remove all snapshots
```

## Changed Block Tracking (CBT)

CBT (`config.changeTrackingEnabled`) is required for vSphere **warm migrations**
(MTV fails plan validation with `VMMissingChangedBlockTracking` without it).

> ⚠️ Per the Safety Rule: enabling CBT is a VM-configuration change — get
> explicit user approval before running the script below.

**1. Check for snapshots.** CBT must be enabled *before* snapshots exist —
enabling it on a VM that already has snapshots can yield incorrect
changed-area data without an error:

```bash
govc snapshot.tree -vm my-vm   # must be empty
```

If any snapshot exists, **stop**: get explicit user approval (**Safety Rule**)
and remove them with `govc snapshot.remove -vm my-vm '*'` **before** enabling
CBT. Do not assume removing snapshots after enablement repairs tracking —
verify the CBT state afterwards and re-check with a fresh warm-migration
validation. Note snapshots also block warm migrations (`VMHasSnapshots`).

**2. Check the current CBT state.** Find the MoRef first, then query it —
use the MoRef the first command returns, and reject an empty/null result:

```bash
MOREF=$(govc vm.info -json my-vm | jq -r '.virtualMachines[0].self.value // .VirtualMachines[0].Self.Value')
[ -n "$MOREF" ] && [ "$MOREF" != "null" ] || { echo "MoRef not found" >&2; exit 1; }
govc object.collect -s "VirtualMachine:$MOREF" config.changeTrackingEnabled
```

**3. Enable CBT with the bundled script** — [enable_cbt.py](enable_cbt.py).
It uses the same `GOVC_*` env vars as govc, is idempotent (prints the current
state and exits without reconfiguring if already enabled), and works on a
powered-on or powered-off VM. Run it with its full path — the skill directory,
the one containing this SKILL.md (e.g. `~/.agents/skills/govc-vsphere`):

```bash
python3 -c "import pyVmomi" 2>/dev/null || python3 -m pip install pyvmomi
# if that fails with "No module named pip": python3 -m ensurepip --default-pip
python3 <skill-dir>/enable_cbt.py my-vm
```

```text
my-vm: config.changeTrackingEnabled = False
CBT enabled on my-vm: config.changeTrackingEnabled = True
```

**4. Verify** with the `object.collect` check from step 2 (must print `true`).

> ⚠️ **Do not use the `cbt.enable` ExtraConfig recipe**
> (`govc vm.change -vm my-vm -e cbt.enable=true` + power cycle) — it does
> **not** flip `config.changeTrackingEnabled` through vCenter (verified on
> vCenter 8 / govc 0.56.2), and `govc vm.change` has no CBT flag.

## Disk Management

```bash
govc vm.disk.create -vm my-vm -name my-vm/data -size 50G
govc vm.disk.attach -vm my-vm -disk my-vm/shared.vmdk -link=false
govc vm.disk.change -vm my-vm -disk.label "Hard disk 2" -size 100G
```

## Datastore Operations

```bash
govc datastore.info datastore1
govc datastore.ls
govc datastore.ls -l path/to/folder
govc datastore.upload local-file.iso remote-path.iso
govc datastore.download remote-path.iso local-file.iso
```

## OVA / OVF Import and Export

```bash
# Import an OVA
govc import.ova -folder=templates my-appliance.ova

# Import with options (thin provisioning, mark as template)
govc import.ova -options - my-appliance.ova <<EOF
{"DiskProvisioning": "thin", "MarkAsTemplate": true}
EOF

# Export a VM as OVF
govc export.ovf -vm my-vm -f=true .
```

## Templates

```bash
govc vm.markastemplate /mydc/vm/my-vm              # convert VM to template
govc vm.markasvm -host=esxi01 /mydc/vm/my-template # convert template back to VM
govc vm.clone -vm my-template -on=true new-vm       # deploy from template
```

## Guest Operations (VMware Tools required)

```bash
govc guest.run -vm my-vm /bin/uname -a
govc guest.upload -vm my-vm local.conf /etc/app.conf
govc guest.download -vm my-vm /var/log/app.log ./app.log
govc guest.ls -vm my-vm /tmp/
govc guest.mkdir -vm my-vm /opt/myapp
```

## JSON Output and Scripting

Most commands support `-json` for machine-readable output:

```bash
govc vm.info -json my-vm | jq '.virtualMachines[].guest.ipAddress'
govc find / -type m -json | jq '.[].name'
govc host.info -json /mydc/host/cluster/* | jq '.hostSystems[].summary.config.product.version'
```

## Self-Learning Rule

When you encounter an unfamiliar `govc` subcommand or need to verify flags, always run:

```bash
govc <command> -h
```

This ensures you use the correct and current syntax.
