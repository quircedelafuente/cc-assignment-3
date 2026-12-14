# Assignment 3 — Reproducible infrastructure

**Name:** Quirce de la Fuente
**Campus:** Segovia

## What this is

The Flask service from Assignment 1 (`app/app.py`: a greeting, a counter kept on disk and
a health check), now running on a virtual machine that is described entirely in code:

- **`terraform/`** creates the resource group, a virtual network and subnet, a network
  security group that lets in only SSH (from one address) and HTTP, a static public IP,
  a small Linux VM that accepts only an SSH key (`Standard_B1s` in `denmarkeast`, chosen
  with the brief's three checks), and a managed data disk for the
  application's state. It also writes the Ansible inventory from its own values.
- **`ansible/`** takes the bare Ubuntu VM and makes it serve the application: it mounts
  the data disk, creates an unprivileged service account, installs the app into a virtual
  environment, runs it under gunicorn as a systemd service, and puts nginx in front.

The test of the whole thing is in Part C: everything was destroyed, rebuilt from the
repository alone, and the playbook was run twice more to show that the second run changes
nothing.

```
terraform apply  ──►  RG, VNet/subnet, NSG (22 from one /32, 80), public IP, NIC,
                      VM (key only), managed data disk  ──►  ansible/inventory.ini
ansible-playbook ──►  apt (nginx, python3-venv) → service user → filesystem + mount on the
                      data disk → app + venv (pip) → env file + systemd unit (templates)
                      → nginx site (template) → services enabled and running
```

## Run it

Prerequisites: Terraform ≥ 1.6, ansible-core 2.18 (the evidence runs used 2.18.20) with
the collections in `ansible/requirements.yml`, the Azure CLI logged in (`az login`) to a subscription
with vCPU quota for the size you choose, and an SSH key pair.

```bash
git clone https://github.com/quircedelafuente/cc-assignment-3.git cc-assignment-3 && cd cc-assignment-3
ssh-keygen -t ed25519 -f ~/.ssh/cc-a3 -N ""          # skip if you already have it
ansible-galaxy collection install -r ansible/requirements.yml

cd terraform
terraform init
export TF_VAR_owner=<yourname>                       # lowercase; goes into every name
export TF_VAR_ssh_source_cidr="$(curl -s https://api.ipify.org)/32"   # SSH from you only
terraform apply                                       # writes ../ansible/inventory.ini
cd ../ansible
ansible-playbook site.yml                             # first run: configures everything
ansible-playbook site.yml                             # second run: changed=0
curl "$(terraform -chdir=../terraform output -raw app_url)"

terraform -chdir=../terraform destroy                 # when finished
```

Every value that differs between people or subscriptions is a variable in
`terraform/variables.tf`. Two have no default on purpose and must be set: `owner` (your
name, so nobody deploys under mine) and `ssh_source_cidr` (validated, so it cannot be `*`).
The full list: `owner` (goes into every name and tag), `location`, `vm_size`,
`admin_username`, `ssh_public_key_path`, `ssh_source_cidr`, the network ranges and the
data disk size. Override them with `-var`, `TF_VAR_…` or a `terraform.tfvars` file (which
`.gitignore` keeps out of the repository). The playbook's own variables are at the top of
`ansible/site.yml`.

### Region and size

The brief asks for the smallest **B-series** size that passes three checks: allowed by the
region policy, offered to the subscription in that region, and within the vCPU quota. The
output of all three is in [`evidence/a0-checks.txt`](evidence/a0-checks.txt), run on
14 December 2026:

| Check | Result |
|:--|:--|
| Region policy | `az policy assignment list` returns no allowed-locations list: no region policy is assigned to my subscription |
| Offered | `denmarkeast` offers the v1 B-series, including `Standard_B1s` (1 vCPU, 1 GiB), the smallest |
| Quota | `Standard BS Family vCPUs` (the family of `B1s`): limit 10, 0 used |

So the defaults are **`denmarkeast`** and **`Standard_B1s`**, the course's own choice, and
the evidence in Part C was captured with them. I got there the long way: I first worked in
`swedencentral` and neighbouring regions, where only the v2 B-series is offered and its
families (`Basv2`, `Bsv2`, `Bpsv2`) have a quota of 0. The two failed applies from that
attempt are kept ([`a0-quota-basv2.txt`](evidence/a0-quota-basv2.txt) with
`Standard_B2ats_v2`, [`a0-quota-bpsv2.txt`](evidence/a0-quota-bpsv2.txt) with
`Standard_B2pts_v2`): both stop at the VM with `exceeding approved …v2Family Cores quota …
Current Limit: 0`. That is the quota check doing its job, and why it is worth running the
checks before writing any Terraform. Region and size are variables, so another
subscription changes them with `-var location=… -var vm_size=…` and nothing else.

The image follows the size: sizes with a `p` after the vCPU count are Arm64, and a local
value in `main.tf` picks the `server-arm64` image for them and `server` (x86) otherwise, so
no other change is needed when the size changes architecture.

## Part A — Terraform

| File | What it holds |
|:--|:--|
| `versions.tf` | Terraform and provider versions (`azurerm ~> 4.0`, `local ~> 2.5`); the lock file pins the exact builds |
| `variables.tf` | Every input, with a description; `owner` and `ssh_source_cidr` have no default and are validated |
| `main.tf` | The resources, named `<type>-cc-a3-<owner>` and tagged from one `locals` block |
| `outputs.tf` | `public_ip`, `app_url`, `ssh` and `resource_group` |

Choices worth defending:

- **Nothing hardcoded that varies.** Region, size, user, key path, SSH source range,
  address spaces and disk size are variables. Names are built from `owner`, so two
  students can apply the same code into one subscription without colliding.
- **The NSG lets in exactly two ports.** SSH is restricted to `ssh_source_cidr` (I applied
  with my machine's `/32` through `TF_VAR_ssh_source_cidr`; the variable has no default and
  rejects `*`), HTTP is open. Everything else
  inbound falls to the NSG's default deny. The NSG is attached to the subnet, so a second
  VM in it inherits the same rules.
- **Key only.** `disable_password_authentication = true` and an `admin_ssh_key` block read
  from the public key file. The private key never enters Terraform or the repository.
- **Storage the application needs: a managed data disk.** The app writes its counter to a
  directory. On the OS disk it would be lost whenever the VM is replaced (a change of
  `admin_username` or image forces that — Session 11); on the temporary disk `/mnt` it
  would be lost at the first deallocation (Session 9). A separate `azurerm_managed_disk`
  with its own attachment survives both, and is a resource with its own lifecycle.
- **Terraform writes Ansible's inventory.** The public IP only exists after `apply`.
  Rather than copying it by hand, a `local_file` renders `ansible/inventory.tftpl` with the IP,
  the admin user, the key path and the data disk's LUN. A rebuild with a new IP needs no
  edit, which is what makes Part C a single sequence of commands. The generated file is in
  `.gitignore`; the template is committed.
- `terraform fmt -check -recursive` is clean and `terraform validate` passes.

## Part B — Ansible

`ansible/site.yml` is one play with 14 tasks and two handlers (the recap's `ok=15` on the
second run is those 14 plus fact gathering; the first run's `ok=17` adds the two handlers). Every task uses a module;
there is no `shell:` or `command:` in the playbook.

| Requirement | Where |
|:--|:--|
| Modules over `shell:` | `apt`, `user`, `community.general.filesystem`, `ansible.posix.mount`, `file`, `copy`, `pip`, `template`, `systemd_service`, `service` |
| Variables | `app_name`, `app_user`, `app_port`, `data_mount`, `greeting`, `gunicorn_workers`, the package lists, and `data_disk_lun`, which comes from the inventory Terraform wrote |
| Jinja2 templates | `templates/app.env.j2` (the app's environment file), `templates/app.service.j2` (the systemd unit), `templates/nginx-site.conf.j2` (the reverse proxy) |
| Control structure | A `loop` that links our nginx site and removes the default one, using `default(omit)` so one task handles both a `link` and an `absent` item |
| Handlers | `Restart the application` (notified by the code, the virtual environment, the env file and the unit) and `Reload nginx` (notified by the site config and the links) |

What the play does, in order: installs `nginx` and `python3-venv`; creates a system user
`ccdemo` with no login shell; creates an ext4 filesystem on the data disk **only if it has
none**, mounts it at `/srv/cc-demo-data` (and writes it to `/etc/fstab` with `nofail`) and
gives it to `ccdemo`; copies `app/app.py`; installs pinned `flask` and `gunicorn` into a
virtual environment; renders the environment file and the systemd unit; starts and enables
the service; renders the nginx site, links it, removes the default site, and keeps nginx
enabled. The unit runs gunicorn as `ccdemo` on `127.0.0.1:8000`, so only nginx is exposed,
with `RequiresMountsFor=` so the service never starts against an empty mount point, and
`ProtectSystem=full` with the data directory as the only writable path it needs.

The Flask development server from Assignment 1 is replaced by gunicorn here because this
is a long-running service on a VM, not a container I restart at will.

## Part C — Reproducibility

### What I did, and the evidence

| Step | Evidence | Result |
|:--|:--|:--|
| 1. Destroy everything I had built while developing | `c1-destroy.txt` | `Destroy complete! Resources: 11 destroyed.`, including the inventory file |
| 2. Rebuild from code alone: a **fresh `git clone`** of this repository, `terraform init`, `terraform apply` | `c2-terraform-apply.txt` | `Apply complete! Resources: 11 added` — `Standard_B1s` in `denmarkeast`, the VM took 49 s; new IP |
| 3. First playbook run on the bare VM | `c3-playbook-first-run.txt` | `ok=17 changed=15 failed=0`; both handlers ran |
| 4. Second playbook run, nothing touched in between | `c4-playbook-second-run.txt` | **`ok=15 changed=0`**; no handler ran |
| 5. The rebuilt system works | `c5-working-app.txt` | `200` on `/`, `/count` and `/healthz` through nginx; `/count` stores its counter on the data disk at `/srv/cc-demo-data`; `cc-demo` and `nginx` both `active` |
| 6. Terraform agrees with reality | `c6-plan-no-changes.txt` | `No changes. Your infrastructure matches the configuration.` |
| 7. Destroy after capturing the evidence | `c7-final-destroy.txt` | 11 destroyed; `az group exists` → `false` |

The rebuild was done from a clean clone on purpose: no state file, no `.terraform/`, no
inventory and no leftover files from development. If the repository were missing anything
— a template, a variable without a default, a manual step — step 2 or 3 would have failed.

### Where is the line?

**The rule I used: Terraform owns anything the Azure API creates and bills, and anything
another resource refers to by ID; Ansible owns anything that happens inside the operating
system after it boots.** Put differently, if the thing exists when the VM is switched off,
it is Terraform's; if it only exists inside a running Linux, it is Ansible's.

That puts the resource group, network, NSG, public IP, NIC, VM and the managed disk on the
Terraform side — they are Azure resources with IDs that other resources reference, and
Terraform's plan shows when one of them would be **replaced**, which is exactly where data
is lost. Packages, users, the filesystem, mounts, files, services and nginx are on the
Ansible side: Azure knows nothing about them, and Ansible's modules can check their state
on every run.

**The task that could have gone either way is the data disk.** Creating it and attaching
it is clearly Terraform. Formatting and mounting it is the grey zone: I could have done it
in Terraform with `custom_data` (cloud-init `disk_setup`/`mounts`). I gave it to Ansible
because cloud-init runs **once, at first boot**: if the mount were later lost or changed,
nothing would put it back, and a change to `custom_data` forces the VM to be replaced.
With `filesystem` and `mount` in the playbook, every run checks the disk again, formats it
only if it has no filesystem — so a rebuilt VM with an existing disk keeps its data — and
reports `ok` when everything is already right.

**One deliberate exception to the rule: the inventory file.** `local_file.inventory` is
not an Azure resource and nobody is billed for it, yet Terraform owns it. It is
Terraform's *output* in a form Ansible can read: it holds the public IP, user, key path and
disk LUN, it only exists because those resources exist, and it should disappear when they
do — which `terraform destroy` does (11 resources, the file included). Having Ansible
discover the IP itself would mean a second source of truth for the same fact.

### Idempotency

The first run was idempotent without changes: the second run reported `changed=0`, and no
handler fired. That is by design rather than luck — every task uses a module that checks
before it acts (`apt` checks what is installed, `template` and `copy` compare checksums,
`user` and `file` compare attributes, `filesystem` checks for an existing filesystem, `pip`
compares installed versions with the pinned ones, `systemd_service` compares the unit's
current state).

**The module that would most easily have broken it is `pip`.** If I had listed `flask`
and `gunicorn` without versions and used `state: latest`, every run would ask PyPI for the
newest release; the first time either project published one, the run would report
`changed`, upgrade the app's dependencies without review and — through the handler —
restart the service. The second run would then be idempotent again, so the problem would
appear and disappear depending on the day. Pinning the versions makes the desired state a
fixed fact. The other easy way to break it is `ansible.builtin.command` or
`shell`: they report `changed` every time, even for a command that only reads (`findmnt`),
because Ansible cannot know what the command does — which is why the playbook contains
none.

### State

`terraform.tfstate` is Terraform's record of **what it created and what each resource
looked like the last time it checked**: the ID of every resource (11 entries in
`terraform state list`, from the resource group to the data disk attachment and the
inventory file), every attribute Azure returned — the public IP, the NIC's private IP,
the VM's admin username and SSH public key, tags, the disk's size — and the outputs. Any
secret an attribute holds is stored there in plain text; here that is limited to
identifiers and a public key, but a database password or storage key would sit there too.
That is why `.gitignore` excludes `*.tfstate*` and `*.tfvars`.

It matters because **Terraform only manages what is in its state**. `plan` compares three
things — the code, the state and the real resources — and the state is what links a block
in `main.tf` to a resource ID in Azure. Lose it and Terraform believes nothing exists: the
next `plan` proposes to create all 11 resources, `apply` fails on names that already exist
(the resource group), and the existing resources must be imported one by one before the
code manages them again.

If two people ran `apply` at the same time from different machines, each with a local
state file, each would plan against its own picture of the world. Both would try to create
or modify the same resource group, VM and disk: at best one fails with a conflict; at worst
both succeed in turn — the second apply overwriting the first's change, or, after a change
that forces replacement, destroying the VM the other person just configured. Afterwards
the two state files disagree with each other and with Azure. The fix is **one remote state
with locking**: an `azurerm` backend in a storage account, where Terraform takes a lease
on the state blob for the length of an apply, so the second person waits or fails fast
instead of racing — one copy of the truth, one writer at a time. (With local state there is
no lock at all, so nothing stops the race. If an apply dies holding the lease,
`terraform force-unlock <lock-id>` releases it.)

## Before this went to production

- **Host keys.** `host_key_checking = False` is acceptable for a VM that lives for an hour
  and is rebuilt with a new key every time. In production I would pin the host key (or use
  SSH certificates) so that Ansible cannot be pointed at an impostor.
- **Remote state.** The state file lives on my machine. A team would keep it in an Azure
  Storage backend with locking (see the state answer in Part C).
- **TLS.** nginx serves plain HTTP. A real service would terminate TLS (a certificate from
  Let's Encrypt, or an Application Gateway / Front Door in front).
- **One VM is one failure domain.** The data disk protects the counter from the VM being
  replaced, not from a zone failure; a real deployment would move the state to a managed
  database and run more than one instance behind a load balancer.
- **Backups.** Nothing snapshots the data disk. Azure Backup or a scheduled snapshot would.

## AI use

I used Claude (Anthropic) as an assistant throughout this assignment: to write and review
the Terraform configuration and the playbook, to run `terraform` and `ansible-playbook`
against my subscription from my machine, to work through the quota errors and region checks described above,
and to draft this README from that output. Every plan, recap and response quoted here
comes from the runs in `evidence/`, made for this submission.

## Sources

- Assignment brief: `fjsuarez/cloud-computing-labs`, `assignment-3/`; Session 9–11 labs
  and their starters in the same repository.
- Terraform documentation: `azurerm` provider 4.x (`azurerm_linux_virtual_machine`,
  `azurerm_managed_disk`, `azurerm_virtual_machine_data_disk_attachment`), the `local`
  provider, `templatefile`, state and backends.
- Ansible documentation: `ansible.builtin` (`apt`, `user`, `file`, `copy`, `pip`,
  `template`, `systemd_service`, `service`), `community.general.filesystem`,
  `ansible.posix.mount`, handlers and idempotency.
- Microsoft Learn: Azure VM sizes (B-series v2), per-family vCPU quotas, Azure data disks
  on Linux (`/dev/disk/azure/scsi1/lun*`).
