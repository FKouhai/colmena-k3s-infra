# colmena

NixOS + [Colmena](https://github.com/zhaofengli/colmena) configuration for a mixed-architecture k3s cluster on a home network.

## Cluster overview

| Node | IP | Arch | Role | Host |
|------|-----|------|------|------|
| worker05 | 192.168.0.101 | aarch64 | k3s server (control plane, etcd) | bare-metal |
| worker01 | 192.168.0.102 | aarch64 | k3s agent | bare-metal |
| worker02 | 192.168.0.103 | aarch64 | k3s agent | bare-metal |
| epsylon | 192.168.0.106 | x86_64 | k3s agent | microvm on copernico |
| worker03 | 192.168.0.104 | x86_64 | k3s agent | microvm on copernico |
| worker04 | 192.168.0.105 | x86_64 | k3s agent | microvm on copernico |
| copernico | 192.168.0.19 | x86_64 | microvm hypervisor host | bare-metal |
| oci-builder | 143.47.50.249 | aarch64 | remote builder + Circus CI head | OCI VM.Standard.A1.Flex (EU-MADRID-1), `vulkan.fkouhailabs.net` |

aarch64 nodes are ARM single-board computers (Raspberry Pi class, SD-backed).
x86_64 nodes are QEMU microvms managed by [microvm.nix](https://github.com/astro/microvm.nix)
on copernico (aphelion-managed lifecycle, bridged via `br0`).

## Stack

- **NixOS** (nixos-unstable) — declarative OS configuration
- **Colmena** — multi-host NixOS deployment (hive: copernico + the three Pis + oci-builder; microVM guests deploy via the copernico host)
- **k3s** — lightweight Kubernetes (single control plane on worker05, embedded etcd; S3 etcd snapshots to Cloudflare R2)
- **Cilium** — CNI (no kube-proxy, no Flannel; WireGuard encryption)
- **MetalLB** — bare-metal load balancer
- **agenix** — age-encrypted secrets management
- **microvm.nix** — NixOS-native QEMU microvm management on copernico
- **disko** — declarative disk partitioning (copernico)
- **SeaweedFS mini** — S3-compatible object storage on copernico (`:9000`, data under `/var/lib/seaweedfs`)
- **PostgreSQL** — on copernico
- **Caddy** — reverse proxy on copernico (Cloudflare DNS-01, forward-auth via tinyauth)
- **Tailscale** — copernico as exit node / subnet router for the LAN; oci-builder as tailnet client (LAN routes accepted)
- **Circus CI** (manic-systems/circus) — all-in-one on oci-builder (`modules/circus/`): evaluator + queue-runner (aarch64 local, x86_64 offloaded to kraken as SSH remote builder), Pocket ID OIDC dashboard served tailnet-only via Tailscale Serve, public signed binary cache at `https://cache.fkouhailabs.net/nix-cache` (Caddy bound to the VNIC IP behind the Cloudflare proxy)
- **Observability agents** — Alloy journal shipping to Loki, Prometheus node-exporter + smartctl exporter (`modules/observability/`)
- **Aphelion** — VM agent + log daemon on copernico and guests
- **Storage maintenance** (ARM nodes) — weekly automatic GC (14d retention), `auto-optimise-store`, size-capped journald (logs ship to Loki)
- **NFS** — `/mnt/NAS` from the Unraid NAS (192.168.0.33) on epsylon/worker04

## Repository structure

```
.
├── flake.nix                      # Hive definition (colmena outputs + copernico devshell)
├── hosts/                         # Colmena node configs (deploy targets)
│   ├── copernico.nix              # Hypervisor host (microvm.vms registrations via modules/hypervisor)
│   ├── copernico-disk.nix         # disko disk layout for copernico
│   ├── worker05.nix               # k3s master (aarch64)
│   ├── worker01.nix / worker02.nix
│   ├── oci-builder.nix              # OCI A1 remote builder + Circus head (aarch64, systemd-boot)
│   ├── oci-builder-disk.nix         # disko layout (single disk + ESP)
│   └── *-hardware-configuration.nix
├── modules/
│   ├── common.nix                 # Generic base (users, ssh, nix settings, networking basics)
│   ├── storage-maintenance.nix    # Auto-GC + journal caps (ARM nodes)
│   ├── hardware/                  # Platform-gated bootloader config (arm: extlinux)
│   ├── k3s/                       # default (role enum worker|master) + shared/master/worker/microvm
│   ├── microvm/                   # default (guest profile + options) + guest + x86 (kernel)
│   │   └── guests/                # epsylon, worker03, worker04 guest definitions
│   ├── hypervisor/                # Generates microvm.host/vms entries from a guest name list
│   ├── observability/             # default + alloy + node-exporter + smartmon
│   ├── circus/                      # default (daemons, public cache Caddy, kraken builder) + projects (declarative projects/jobsets)
│   ├── caddy.nix                  # Reverse proxy (s3/filer/seaweed-admin vhosts)
│   ├── postgresql.nix             # PostgreSQL server (copernico)
│   └── seaweed.nix                # SeaweedFS mini S3 service (copernico)
└── secrets/                       # secrets.nix + *.age (cluster token, S3 creds, OIDC, SeaweedFS, Caddy, Tailscale, ...)
```

## Usage

Enter the dev shell (provides `colmena`):

```bash
nix develop
# or with direnv: direnv allow
```

Validate the whole hive evaluates before applying:

```bash
colmena eval -E '{ nodes, lib, ... }: lib.attrNames nodes'
```

Deploy everything (copernico + Pis; microVM guests ride along via the copernico host):

```bash
colmena apply
```

Deploy by tag or node:

```bash
colmena apply --on @arm        # ARM Pis (worker01/02/05)
colmena apply --on @hypervisor # copernico only (restarts guests whose images changed)
colmena apply --on worker01
```

## Secrets

Secrets are managed with [agenix](https://github.com/ryantm/agenix). Each `.age` file is encrypted to the host SSH keys of the nodes that need it, plus the `franky` personal key.

To re-key after adding a new node, update `secrets/secrets.nix` with the node's host public key, then:

```bash
cd secrets && agenix --rekey
```

MicroVM guests generate their post-quantum age identity on first boot
(`pq-identity` service in `modules/microvm/guest.nix`; pubkey at
`/var/lib/age/pq-identity.pub`). Harvest it, add the guest to
`secrets/keys.nix`, create the guest's `.age` files, then rekey and rebuild:

```bash
scp nixos@<guest-ip>:/var/lib/age/pq-identity.pub .   # add contents to keys.nix as pq.<guest>
cd secrets && agenix --rekey
```

## Networking

All nodes are on `192.168.0.0/24`. Firewall ports are opened by the owning module:

- **k3s nodes** (`modules/k3s/shared.nix`): 6443 (k3s API), 2379–2380 (etcd), 10250 (kubelet), 4240/4244 + 9962–9963 (Cilium), 8472 UDP (VXLAN), 51871 UDP (WireGuard), 7946 (MetalLB), 5001 (Spegel), 80/443 (ingress)
- **copernico**: 80/443 (Caddy), 9000 (SeaweedFS S3), 9633 (smartctl exporter, `br0` only)
- **oci-builder**: 22 (SSH key-only + fail2ban), 443 on the VNIC IP (Caddy public cache via Cloudflare proxy), `tailscale0` (dashboard/API tailnet-only)
- **everywhere**: 22 (SSH)
