# mtv-skills

AI agent skills for MTV/Forklift migrations on OpenShift and Kubernetes. Works with agents that load skills from `~/.agents/skills`.

## What Can I Do with These Skills?

Just open a chat and ask. Here's one high-impact example per skill:

| Ask the agent to… | Skill used |
|--------------------|------------|
| *"Migrate my 20 VMs from vSphere to OpenShift"* | **kubectl-mtv** |
| *"Check why my cluster nodes are NotReady"* | **check-ocp-health** |
| *"My VM won't start — figure out what's wrong"* | **troubleshoot-virt** |
| *"Show me network traffic by namespace for the last hour"* | **observe-metrics** |
| *"Plot the forklift namespace RX/TX for the last 24h in a chart"* | **observe-metrics** |
| *"Create a Fedora VM with 4 GiB RAM and start it"* | **kubectl-virt** |
| *"Is Ceph healthy? Any OSDs near full?"* | **check-ceph-health** |
| *"Ceph is full — run ceph commands and reclaim stuck PVs"* | **debug-ceph** |
| *"Install the CLI tools so I can use these tools"* | **cli-tools-setup** |
| *"Write a test for MTV-4911"* | **mtv-test** |
| *"Wipe MTV and reinstall it from this PR build image"* | **reinstall-mtv** |

## Quick Start

```bash
curl -sSLO https://raw.githubusercontent.com/kubev2v/mtv-skills/main/install.sh
curl -sSL  https://raw.githubusercontent.com/kubev2v/mtv-skills/main/SHA256SUMS | shasum -a 256 --check --ignore-missing
bash install.sh && rm install.sh
```

The installer opens a menu and links the skills you mark into `~/.agents/skills`,
then asks whether to install or update the CLI tools (answering yes opens a
second menu to install/remove them).

For removal and other options see [docs/install.md](docs/install.md).

## Prerequisites

Several skills use CLI tools that must be installed on your machine. The **cli-tools-setup** skill
can guide you through installation, or install manually using the version-pinned, hash-verified
installer:

```bash
curl -sSLO https://raw.githubusercontent.com/kubev2v/mtv-skills/main/tools/install-tools.sh
curl -sSL  https://raw.githubusercontent.com/kubev2v/mtv-skills/main/SHA256SUMS | shasum -a 256 --check --ignore-missing
bash install-tools.sh && rm install-tools.sh
```

| CLI Tool | CLI command |
|---|---|
| [kubectl-mtv](https://github.com/yaacov/kubectl-mtv) | `oc mtv` |
| [kubectl-debug-queries](https://github.com/yaacov/kubectl-debug-queries) | `oc debug-queries` |
| [kubectl-metrics](https://github.com/yaacov/kubectl-metrics) | `oc metrics` |

Skills that do not require these CLI tools (**govc-vsphere**, **kubectl-virt**) use their own CLIs (`govc` and `oc virt`/virtctl). The **mtv-test** skill also uses the [`jira` CLI](https://github.com/ankitpokhrel/jira-cli) for Jira ticket fetching and `gh` for GitHub PR details.

## Included Skills

See [docs/skills.md](docs/skills.md) for a full list of skills with descriptions, triggers, and dependencies.

## Docs

| Path | Description |
|------|-------------|
| **[docs/skills.md](docs/skills.md)** | Quick reference for every skill (what / when / trigger) |
| **[docs/install.md](docs/install.md)** | Full installation and removal instructions |
| **[docs/create-providers-cli.md](docs/create-providers-cli.md)** | Creating MTV source providers using `oc mtv` |
| **[skills/mtv-test/examples/test-mtv-4874.md](skills/mtv-test/examples/test-mtv-4874.md)** | Human-followable test doc example (with run-log and run-summary examples) |
| **[skills/mtv-test/examples/test-smoke-vmware-migration.md](skills/mtv-test/examples/test-smoke-vmware-migration.md)** | Smoke-test doc example — cold migration of one small VM (with run-log and run-summary examples) |

## License

[Apache-2.0](LICENSE)
