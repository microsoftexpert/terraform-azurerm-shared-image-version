# ☁️ Azure **Shared Image Version** Terraform Module

> Manages an Azure Compute Gallery image version — the resource that holds a usable image, replicates it to the regions allowed to deploy it, and bills for every replica (`azurerm_shared_image_version`). Targets `hashicorp/azurerm ~> 4.0`.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12.0-7B42BC?logo=terraform)](https://developer.hashicorp.com/terraform)
[![Provider](https://img.shields.io/badge/azurerm-~%3E%204.0-0078D4?logo=microsoftazure)](https://registry.terraform.io/providers/hashicorp/azurerm/latest)
[![Module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](https://github.com/microsoftexpert/terraform-azurerm-shared-image-version)
[![Type](https://img.shields.io/badge/type-standalone-8957E5)](https://github.com/microsoftexpert/terraform-azurerm-shared-image-version)
[![Resources](https://img.shields.io/badge/1%20resource%20%2F%2016%20inputs-2E7D32)](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/shared_image_version)
[![Caveat](https://img.shields.io/badge/every%20replica%20is%20billed-B00020)](#-design-principles)

## 🧩 Overview

- 💿 **The resource that holds a usable image** — and the only level in this family a build produces.
- 🔴 **Exactly one source**, which the provider requires: a managed image or VM, an OS disk snapshot or disk, or
  a VHD blob. Zero is as wrong as two, and the blob route additionally requires its storage account.
- 🔴 **Every replica is stored and billed** whether or not a VM is ever created from it. `total_replica_count`
  is emitted to be read as a bill.
- ⚠️ **The name must be exactly `Major.Minor.Patch`** — three integers. `v1.0.0`, `1.0` and `1.0.0-rc1` are all
  rejected by Azure.
- ⚠️ **Two different exclude-from-latest settings exist**, one version-wide and one per region, with nearly the
  same name.
- 🔴 **`deletion_of_replicated_locations_enabled` is force-new and defaults to `false`**, so a version whose
  replication list may ever shrink must be created with it `true`.
- 🔒 **Customer-managed keys are per region and all-or-nothing.** Encryption sets are regional resources, so a
  version replicated to three regions needs three of them — and Azure requires every region to be covered once
  any is. This module rejects a partial rollout offline.
- 🔒 **No SAS token is accepted** for the blob route, deliberately: a credential in a URI would be stored in
  plaintext in state.

> 💡 **Why it matters:** This is where the money and the availability are. A version replicated to six regions with
three replicas each is eighteen stored, billed copies of an image — and a region left off the list simply cannot
deploy it, with a failure that reads as a missing image. Both decisions are easy to make carelessly and awkward
to unwind, because the one setting that lets you shrink replication is itself immutable.

## ❤️ Support this project

If this module saves you time, please consider supporting its continued development:

- ⭐ **Star** the repository on GitHub.
- 🤝 Connect on **LinkedIn**: [linkedin.com/in/microsoftexpert](https://linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee**: [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

---

## 🗺️ Where this fits in the family

```mermaid
flowchart TB
  rg["terraform-azurerm-resource-group"]
  gal["terraform-azurerm-shared-image-gallery"]
  img["terraform-azurerm-shared-image"]
  ver["terraform-azurerm-shared-image-version"]
  src["THE IMAGE SOURCE, and EXACTLY ONE of three: a managed image, an OS disk snapshot, or a VHD blob. None of them is created here."]
  sa["terraform-azurerm-storage-account, required only on the VHD blob route and only together with blob_uri"]
  des["terraform-azurerm-disk-encryption-set, optional per target region. Sets are REGIONAL, so each target region needs its own, and all of them must sit in the gallery subscription"]
  vm["terraform-azurerm-linux-virtual-machine and windows-virtual-machine, which consume a version id as source_image_id"]
  app["terraform-azurerm-gallery-application, the other kind of child a gallery holds"]

  rg -->|"name, location"| gal
  gal -->|"gallery_name"| img
  img -->|"image_name plus the same gallery_name"| ver
  src -->|"exactly one of blob_uri, managed_image_id, os_disk_snapshot_id"| ver
  sa -->|"storage_account_id, paired with blob_uri"| ver
  des -->|"disk_encryption_set_id per target_region"| ver
  ver -->|"id, used as source_image_id"| vm
  gal -->|"also holds"| app

  classDef mine fill:#0078D4,stroke:#004578,color:#fff;
  classDef keystone fill:#004578,stroke:#001f3f,color:#fff;
  classDef sib fill:#eef2f7,stroke:#b8c4d0,color:#1b1b1b;
  class gal,img,ver mine;
  class src keystone;
  class rg,sa,des,vm,app sib;
```

## 🧬 What this module builds

```mermaid
flowchart TB
  ver["name: the version number, and Azure requires exactly Major.Minor.Patch as three integers. 1.0.0 and 2018.12.1 are valid; v1.0.0 and 1.0 are rejected by the API."]
  parent["gallery_name, image_name, resource_group_name, location: all force-new, and they must point at an image definition that already exists."]
  src["EXACTLY ONE SOURCE, which the provider states as a requirement: blob_uri, managed_image_id or os_disk_snapshot_id. Zero is as wrong as two."]
  blob["and blob_uri is the awkward one: it must be supplied together with storage_account_id, which the other two routes do not use at all."]
  regions["target_region: at least one, each with a regional_replica_count. This is the replication fan-out, and it is the field that decides both cost and which regions can build a VM from this version."]
  des["disk_encryption_set_id per region: optional customer-managed encryption. Sets are REGIONAL, so a version replicated to three regions needs THREE sets, all in the gallery subscription. Azure also requires it in EVERY region once used in any, and the choice cannot be reversed."]
  latest["TWO SEPARATE EXCLUDE-FROM-LATEST FIELDS. A top-level exclude_from_latest and a per-region exclude_from_latest_enabled, which are different scopes with almost the same name."]
  eol["end_of_life_date is ADVISORY ONLY. Azure keeps letting people build VMs from a version whose end-of-life date has passed, so nothing stops deployment of a retired image."]
  repl["replication_mode: Full by default. Shallow skips the real copy, which is fast for testing and unsuitable for scaling out."]
  this["azurerm_shared_image_version.this"]
  outputs["id, name, source_kind, replica_regions, total_replica_count, uses_customer_managed_key, is_excluded_from_latest, end_of_life_date_is_advisory_only"]

  ver -->|"format enforced"| this
  parent -->|"identity"| this
  src -->|"validated: exactly one"| blob
  blob -->|"paired"| this
  regions -->|"replication"| des
  des -->|"optional CMK"| this
  regions -->|"cost and reach"| this
  latest -->|"documented"| this
  eol -->|"documented"| this
  repl -->|"force-new"| this
  this -->|"exports"| outputs

  classDef mine fill:#0078D4,stroke:#004578,color:#fff;
  classDef keystone fill:#004578,stroke:#001f3f,color:#fff;
  classDef sib fill:#eef2f7,stroke:#b8c4d0,color:#1b1b1b;
  class this mine;
  class regions,repl mine;
  class src,latest,eol keystone;
  class ver,parent,blob,des,outputs sib;
```

**Resource inventory**

| Resource | Count | Notes |
|---|---|---|
| `azurerm_shared_image_version.this` | 1 | The keystone. Sources and replication mode are force-new. |
| `target_region` block | 1..n | **Required.** Rendered from a map so the order is canonical. |
| `timeouts` block | 0..1 | All four operations exist. `create` is the one to raise. |

## ✅ Provider / Versions

| Requirement | Value |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/azurerm` | `~> 4.0` |
| Azure resource provider | **`Microsoft.Compute`** (`galleries/images/versions`) |
| Provider block | **None in this module.** The caller configures `provider "azurerm"`, including the mandatory `features {}` block, and supplies authentication. |

**Schema notes that bite** — confirmed against the live provider schema, its documentation, and the published
Azure API validation messages:

- 🔴 **`name` must be `Major(int).Minor(int).Patch(int)`**, each segment a 32-bit integer.
- 🔴 **"You must specify exact one of `blob_uri`, `managed_image_id` and `os_disk_snapshot_id`."**
- 🔴 **"`blob_uri` and `storage_account_id` must be specified together."**
- ⚠️ **`latest` resolves by version ordering, not publication time.** In v4.x it also excludes versions with
  `exclude_from_latest` set — a change from v3.x.
- ⚠️ **Two exclude-from-latest fields**: version-wide `exclude_from_latest`, and per-region
  `target_region[*].exclude_from_latest_enabled`.
- 🔴 **Force-new: the three source arguments, `storage_account_id`, `replication_mode`,
  `deletion_of_replicated_locations_enabled`, each region's `disk_encryption_set_id`, and all five identity
  fields.**
- 🔴 **CLEARING `end_of_life_date` FORCES REPLACEMENT**, which on a version means destroying and republishing it — re-replicating to every target region, with any deployment pinned to this version failing while it is gone. Setting and changing it are in-place; move the date into the future rather than removing the argument. See `clearing_the_end_of_life_date_forces_replacement`.
- ✅ **Updates in place: `exclude_from_latest`, `end_of_life_date`, `tags`, and `target_region`'s `name`,
  `regional_replica_count`, `storage_account_type` and `exclude_from_latest_enabled`.**
- ⚠️ **`Shallow` replication does not copy the image**, and is force-new so it cannot be promoted.
- ⚠️ **A disk encryption set must be in the gallery's subscription, and in the same region as the target region
  it encrypts** — sets are regional, so one per region. Encryption must also cover **every** target region once
  used for any, is **irreversible**, and is **unsupported with a `blob_uri` source**.
- ⚠️ **`Standard_ZRS` is not supported in every region.**
- ⚠️ **Creation is slow** — the resource is not created until replication finishes.
- **`lifecycle` is not valid inside a `module` block**, so a caller cannot add `prevent_destroy`.

## 🔑 Required Azure RBAC Roles / Permissions

| Operation | Role | Scope |
|---|---|---|
| Create, update or delete the version | **Contributor** | **the gallery** |
| Read the source managed image, VM, snapshot or disk | **Reader** | the source resource |
| Read the source VHD blob | **Reader** on the account **plus** data-plane read | **the storage account** |
| Use a customer-managed key | **Reader** | the disk encryption set |
| Deploy a VM from this version | **Reader** | the gallery |

> 💡 **`Contributor` at the gallery `id` plus `Reader` on one source** is the whole least-privilege set.
> Resource-group-wide Contributor is the common over-grant.

> ✅ **Plan access here is not credential access.** No output reads a key or secret, and the module accepts no
> SAS token — the blob is read by Azure through the account named in `storage_account_id`, so access is an RBAC
> question rather than a credential in state (example 5).

## Azure Prerequisites

- **The gallery and the image definition exist**, passed as attribute references (example 11).
- **Exactly one image source exists** (example 3).
- **The source matches the definition** — OS, generation, architecture and security type. A
  `TrustedLaunchSupported` definition needs a Gen2, generalized source with no VM Guest State (example 4).
- **The source is in the same subscription as the gallery if it is encrypted** — Azure refuses otherwise.
- For a customer-managed key: **one disk encryption set per target region**, each in the gallery's subscription
  and in that region — and enough of them to cover every region, since Azure allows no partial rollout
  (example 7).
- For `Standard_ZRS` replicas: a region that supports zone-redundant storage (example 6).

## 📁 Module Structure

```
terraform-azurerm-shared-image-version/
├── providers.tf   # required_version + the pinned azurerm provider. No provider block.
├── variables.tf   # identity, the three mutually exclusive sources, target_region,
#                  # replication and retirement settings, tags, timeouts
├── main.tf        # the keystone `this` + target_region rendered from a canonical map + dynamic timeouts
├── outputs.tf     # id first, then provenance, then the replication/cost and encryption posture
├── README.md      # this document
├── SCOPE.md       # the cross-module contract
├── LICENSE        # MIT
└── .gitignore
```

## ⚙️ Quick Start

```hcl
provider "azurerm" {
  features {}
}

module "image_version" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-shared-image-version.git?ref=v1.0.0"

  name = "1.0.0" # 🔴 three integers — see example 2

  # Attribute references, not literals — example 11 explains why.
  gallery_name        = module.image.gallery_name
  image_name          = module.image.name
  resource_group_name = module.image.resource_group_name
  location            = module.image.location

  # Exactly one source — see example 3.
  managed_image_id = module.source_image.id

  # Where the image can actually be deployed, and what it costs — see example 6.
  target_region = [
    { name = "eastus", regional_replica_count = 1 },
  ]

  tags = { owner = "platform", build = "ci-4821" }
}
```

> ℹ️ The caller configures the provider, its authentication, and the mandatory `features {}` block. This module declares none of them.

> ⚠️ Read example 8 before your first production version — `deletion_of_replicated_locations_enabled` is force-new, and its default means you cannot later remove a region.

## 🔌 Cross-Module Contract

**Consumes**

| Input | Type | Source module |
|---|---|---|
| `name` | `string` | caller — force-new, `Major.Minor.Patch` |
| `gallery_name` | `string` | `terraform-azurerm-shared-image` output `gallery_name` |
| `image_name` | `string` | `terraform-azurerm-shared-image` output `name` |
| `resource_group_name` / `location` | `string` | `terraform-azurerm-shared-image` outputs |
| `target_region` | `list(object(...))` | caller — **required**, ≥ 1 entry |
| `managed_image_id` | `string` | `terraform-azurerm-image` — one source only |
| `os_disk_snapshot_id` | `string` | `terraform-azurerm-snapshot` — one source only |
| `blob_uri` + `storage_account_id` | `string` | `terraform-azurerm-storage-account` — paired |
| `target_region[*].disk_encryption_set_id` | `string` | `terraform-azurerm-disk-encryption-set` |
| `tags` | `map(string)` | caller — updates in place |
| `timeouts` | `object(...)` | caller — raise `create` |

**Emits**

| Output | Description | Consumed by |
|---|---|---|
| `id` | The Resource ID. | **VM `source_image_id`** — pinned |
| `name` | The version number. | review |
| `gallery_name` / `image_name` / `resource_group_name` / `location` | Identity. | review |
| `source_kind` / `source_id` | Provenance. Force-new. | **provenance review** |
| `replica_regions` | Where it can be deployed. | capacity review |
| `total_replica_count` | 🔴 Read as a bill. | **cost review** |
| `replica_counts_by_region` / `storage_account_types_by_region` | Per-region detail. | cost review |
| `zone_redundant_regions` | Zone-redundant replicas. | resilience review |
| `regions_with_customer_managed_key` | 🔒 Your own key. | security review |
| `regions_without_customer_managed_key` | 🔒 Catches partial rollout. | security review |
| `uses_customer_managed_key` | Any region at all. | security review |
| `is_excluded_from_latest` | Version-wide retirement. | lifecycle review |
| `regions_excluded_from_latest` | ⚠️ The per-region twin. | lifecycle review |
| `replication_mode` / `is_fully_replicated` | `Full` vs `Shallow`. | capacity review |
| `can_remove_replica_regions` | 🔴 Force-new. | change review |
| `replicas_are_billed_whether_used` | Always `true`. | cost review |
| `end_of_life_date_is_advisory_only` | Always `true`. | lifecycle review |

> No secret is accepted and none is emitted — and no SAS token is accepted at all.

## 📚 Example Library

The examples below reference existing resources by ID or name rather than creating them; this module owns only
its own resource. Those references are declared inputs:

```hcl
variable "snapshot_id" {
  description = "id of an existing snapshot that these examples reference but do not create."
  type        = string
}

variable "storage_id" {
  description = "id of an existing storage that these examples reference but do not create."
  type        = string
}
```

<details><summary><strong>1 · What an image version is</strong></summary>

```text
gallery              gal_platform_prod        <- container         (sibling module)
  image definition     ubuntu-22-04-lts       <- "what kind"       (sibling module)
    image version        1.0.0                <- THIS MODULE: the actual bits
      replica              eastus x3
      replica              westus2 x1
```

> ℹ️ **This is the only level that holds an image.** The gallery and the definition are metadata; a version is
disks, replicated into each region you name.

> 💡 **And it is the only level a build produces.** A definition is created once per image kind; versions arrive
on every pipeline run. That is why the three levels are three modules — publishing a version should never put an
almost-entirely-immutable definition in a plan.

> ⚠️ **A version is not free to keep.** Each replica is stored and billed whether or not anything uses it
(example 6), which makes pruning old versions a real cost decision rather than tidiness.

> ℹ️ Point a VM at this module's `id` to pin a version, or at the definition's `id` to float to `latest`
(example 12).
</details>

<details><summary><strong>2 · 🔴 The version number is three integers</strong></summary>

```hcl
name = "1.0.0"       # ✅
name = "2018.12.1"   # ✅ Azure's own documented example
name = "20260729.4.0" # ✅ a date-derived scheme fits
name = "v1.0.0"      # ❌
name = "1.0"         # ❌
name = "1.0.0-rc1"   # ❌
name = "latest"      # ❌
```

> 🔴 **Azure's error is unambiguous:** *"The image version name is invalid. The image version name should follow
Major(int).Minor(int).Patch(int) format, for e.g: 1.0.0, 2018.12.1 etc"*. The module rejects all four bad forms
offline.

> ⚠️ **It looks like semantic versioning and is not.** There are no pre-release or build suffixes — nowhere to
put `-rc1` or `+build42`. If you need to publish a candidate, use `exclude_from_latest` instead (example 9).

> ⚠️ **Each segment is a 32-bit integer**, so no segment may exceed 2,147,483,647. A Unix timestamp as the first
segment already will not fit for long, and the module checks this separately.

> 🔴 **`latest` is resolved by ordering, not by recency.** Azure picks the highest major, then minor, then
patch — so publishing `1.9.0` after `1.10.0` does **not** make `1.9.0` the latest. Either zero-pad, or never
back-fill.

> 💡 **A scheme that works:** `<major>.<minor>.<ci-build-number>`. It keeps `latest` meaningful, and the third
segment traces a version back to the run that produced it. Tag the version with the commit as well — the source
ID is preserved but nothing else records *why* this version exists.
</details>

<details><summary><strong>3 · 🔴 Exactly one source, and the blob pairing</strong></summary>

```hcl
# ✅ From a managed image or a VM:
managed_image_id = module.source_image.id

# ✅ From an OS disk snapshot or a managed disk:
os_disk_snapshot_id = var.snapshot_id

# ✅ From a VHD blob — and this route needs the storage account too:
blob_uri           = "https://stimages.blob.core.windows.net/vhds/ubuntu.vhd"
storage_account_id = var.storage_id
```

> 🔴 **The provider states both rules:** *"You must specify exact one of `blob_uri`, `managed_image_id` and
`os_disk_snapshot_id`"*, and *"`blob_uri` and `storage_account_id` must be specified together"*. Both are
enforced here, and the pairing in both directions — a `storage_account_id` without a `blob_uri` is rejected
rather than silently ignored.

> ⚠️ **Zero sources is the easier mistake to make** than two, especially when a source module is added later.
The error names all three arguments:

```text
Error: Invalid value for variable

  Exactly one of managed_image_id, os_disk_snapshot_id and blob_uri must be set —
  the provider requires it, and zero is as wrong as two. [...] (This check is carried
  by blob_uri, because a validation condition must reference its own variable and
  blob_uri is one of the three.)
```

> ✅ **The module also catches cross-wiring**, which is the mistake people actually make: a snapshot ID passed
to `managed_image_id`, or an image ID passed to `os_disk_snapshot_id`. Note it does **not** enforce a closed type
list on either, because both legitimately accept two types — `managed_image_id` takes a managed image *or* a VM,
and `os_disk_snapshot_id` takes a snapshot *or* a disk. Rejecting the probable mistake beats rejecting legal
input.

> ⚠️ **The blob route is the most fragile.** A blob carries no Azure-visible metadata about its OS, generation
or whether it was generalized, so nothing is validated until the API tries to use it. Prefer a managed image or
a snapshot where you have the choice.

> ℹ️ `source_kind` and `source_id` are emitted so provenance is one output rather than three fields of which two
are always null.
</details>

<details><summary><strong>4 · ⚠️ The definition constrains this version, invisibly</strong></summary>

```text
image definition says:   os_type = Linux
                         hyper_v_generation = V2
                         trusted_launch_supported = true
                         architecture = x64

...so the source MUST be: a Linux, Gen2, generalized image
                          with NO VM Guest State
                          on x64

and if it is not:         THIS resource fails, naming this version —
                          not the definition that actually constrains it.
```

> ⚠️ **This module cannot see any of the definition's settings.** It knows the definition's *name*, nothing
more. So a mismatch between the source disk and the definition surfaces here, as an apply error against the
version, and points at the wrong resource.

> 🔴 **The most common mismatch is generation.** A `TrustedLaunchSupported` definition — which is the sibling
`terraform-azurerm-shared-image` module's default — requires a Gen2 source with no VM Guest State. A Gen1 VHD
fails at this step with no hint that the definition is what rejected it.

> ⚠️ **The second most common is generalization.** A specialized source under a definition expecting a
generalized one produces VMs that boot but collide on machine identity, which fails much later and looks
unrelated.

> ✅ **So read the definition's outputs when a version publish fails**: `security_type`, `is_gen2`,
`is_generalized` and `os_type` together tell you what the source has to be.

> 🔒 **And note one hard subscription boundary:** Azure refuses to create a version in a different subscription
from an **encrypted** source. Keep the source, the gallery and any disk encryption set together.
</details>

<details><summary><strong>5 · 🔒 The blob route takes no SAS token</strong></summary>

```hcl
blob_uri           = "https://stimages.blob.core.windows.net/vhds/ubuntu.vhd"
storage_account_id = var.storage_id

# ❌ Rejected by this module:
blob_uri = "https://stimages.blob.core.windows.net/vhds/ubuntu.vhd?sv=2023-01-01&sig=..."
```

> 🔒 **A SAS token in this URI would be stored in plaintext in Terraform state**, and `sensitive = true` would
not change that — it redacts plan output, it does not encrypt state. So the module rejects a query string
outright rather than offering a redaction that protects nothing.

> ✅ **Azure does not need one.** It reads the blob through the storage account identified by
`storage_account_id`, so access is granted with RBAC on that account. That is the control worth configuring:
`Reader` on the account plus the data-plane read the platform performs.

```text
Error: Invalid value for variable

  blob_uri appears to carry a query string, which usually means a SAS token has been
  appended. 🔒 Do not embed a SAS token here — it would be stored in plaintext in
  Terraform state. [...] grant access with RBAC on that account instead.
```

> ⚠️ **Note what this means for plan access on modules that do take credentials.** This module reads no key and
emits no secret, so a principal who can plan it learns nothing confidential — worth stating because it is not
true of every module in this library.

> 💡 **And keep the state backend honest regardless.** Encrypted, access-controlled remote state is the control
that matters for everything Terraform touches; a local state file in a repository is the failure that makes
every other precaution decorative.
</details>

<details><summary><strong>6 · 🔴 Replication is reach, and replication is a bill</strong></summary>

```hcl
target_region = [
  { name = "eastus", regional_replica_count = 3, storage_account_type = "Standard_ZRS" },
  { name = "westus2", regional_replica_count = 1 },
  { name = "centralus", regional_replica_count = 1 },
]
# total_replica_count = 5 stored, billed copies of this image
```

> 🔴 **Every replica is stored and billed whether or not a VM is ever created from it.** Nothing in a plan, an
output, or state distinguishes a version serving thousands of deployments from one nobody has touched since
publication — which is why `replicas_are_billed_whether_used` is emitted as a constant `true` and
`total_replica_count` is documented as a number to read as a bill.

> ⚠️ **A region absent from this list cannot deploy the image at all**, and the failure reads as a missing image
rather than a missing replica. This is the list that decides reach.

> 💡 **Replica count is about parallelism, not redundancy.** Extra replicas exist so many VMs can be created
simultaneously in one region. For ordinary use one replica per region is enough; three is for a region that
scales out hundreds of VMs at once. Azure's guidance is roughly one replica per twenty simultaneous VM
creations.

> ✅ **`storage_account_type` defaults to `Standard_LRS`.** `Standard_ZRS` makes that region's replicas
zone-redundant and is the better choice where the region supports it — Azure rejects it elsewhere with *"ZRS
storage account type is not supported in this region."* `zone_redundant_regions` is emitted so an all-LRS
version is visible; an empty list means the default was accepted rather than chosen.

> ✅ **Adding a region, or changing a replica count or storage type, updates in place.** This is the mutable part
of the resource — which makes example 8's warning about *removing* a region all the more surprising.

> ℹ️ Duplicate regions are rejected rather than silently merged, and the blocks are rendered from a map keyed on
the lowercased region name, so reordering the list produces no diff.
</details>

<details><summary><strong>7 · 🔒 Customer-managed keys are per region</strong></summary>

```hcl
target_region = [
  { name = "eastus", regional_replica_count = 1, disk_encryption_set_id = module.des_eastus.id },
  { name = "westus2", regional_replica_count = 1 }, # ⚠️ platform key — different posture
]
```

> 🔒 **Replicas are always encrypted at rest.** A disk encryption set replaces the platform-managed key with
yours; omitting it is not "unencrypted", it is platform-managed.

> 🔴 **Azure does not permit a partial rollout.** Once a disk encryption set is used for one target region it is
required for all of them: *"A disk encryption set is required for disk ... in target region 'region_1' since disk
encryption set '...' is used for the corresponding disk in region 'region_2'"*. This module rejects the mixed
case offline, so it fails in a plan rather than part-way through a replication.

> ✅ **Which is why the module emits `regions_without_customer_managed_key` as well as the with-key list.** If
both are non-empty, the posture is mixed, and mixed is almost never intended:

```hcl
output "cmk_gap" {
  value = module.image_version.regions_without_customer_managed_key # expect [] or ALL regions
}
```

> ⚠️ **Two locality rules, and they are not the same rule.** The set must be in the **gallery's subscription** —
*"The disk encryption set must be in the same subscription as the gallery resource"* — and, because *"encryption
key sets are regional resources, so each region requires a different encryption key set"*, in the **same region
as the target region it encrypts**. So one set cannot serve a version replicated to three regions: you need
three, one per region, all in the gallery's subscription.

> 🔴 **And `disk_encryption_set_id` is force-new**, unlike the rest of the `target_region` block. Adding a key to
an existing region replaces the whole version, and re-replicates every region.

> ⚠️ **An encrypted source additionally cannot cross subscriptions** (example 4). Encryption in this family is a
locality constraint as much as a security control.
</details>

<details><summary><strong>8 · 🔴 The force-new setting that decides whether you can shrink</strong></summary>

```hcl
deletion_of_replicated_locations_enabled = false # the default — a region CANNOT be removed
deletion_of_replicated_locations_enabled = true  # a region can be removed later
```

> ℹ️ **Azure calls this a *safety profile*, and `false` is the safe reading:** it stops a `target_region` list
edited by accident from pulling an image out of service in a region that is still deploying from it.

> 🔴 **But the field is force-new, which turns the default into a trap.** With `false`, removing a region from
`target_region` fails — and you cannot flip this to `true` to unblock yourself, because changing it replaces the
version. So the only way to shrink replication on a version created with the default is to destroy and republish
it.

> ✅ **The decision therefore belongs at creation, and it depends on the version's lifetime.** A long-lived
production version with stable replication: leave it `false`. A version produced by a pipeline that tunes
replication as demand shifts: set it `true` from the start.

> ✅ **`can_remove_replica_regions` is emitted so the choice is visible in a review**, rather than discovered
when a region removal fails months later.

> ⚠️ **Note the asymmetry that makes this counter-intuitive:** *adding* a region is an in-place update
(example 6), so replication feels mutable right up to the point where you try to remove one.

> 💡 **If you are stuck:** publish a new version with the replication you want, point consumers at it, and
retire the old one with `exclude_from_latest` (example 9) rather than fighting the safety profile.
</details>

<details><summary><strong>9 · Retiring a version without breaking anyone</strong></summary>

```hcl
exclude_from_latest = true               # ✅ in-place; pinned consumers keep working
end_of_life_date    = "2027-01-01T00:00:00Z" # 🔴 advisory only — enforces nothing
```

> ✅ **`exclude_from_latest` is the right way to retire a version.** Anything resolving `latest` moves on;
anything pinned to the exact version keeps working. It updates in place, so it is reversible and cheap.

> 🔴 **Deleting the version is the wrong way**, because it breaks every pinned consumer at once — and pinning is
what you should have encouraged in production (example 12).

> 🔴 **`end_of_life_date` enforces nothing.** Microsoft states that end-of-life dates are informational and that
VMs can still be created from versions past the date. No warning, no failure — which is why
`end_of_life_date_is_advisory_only` is emitted as a constant `true`. Set it as documentation, and pair it with
`exclude_from_latest` if you want behaviour.

> ⚠️ **There are TWO exclude-from-latest fields, with nearly the same name and different scopes.** This one is
version-wide; `target_region[*].exclude_from_latest_enabled` hides the version from `latest` in one region only.
The module emits `is_excluded_from_latest` and `regions_excluded_from_latest` separately so they cannot be
confused.

> 💡 **The per-region one is genuinely useful for a staged rollout:** publish to every region, exclude the
version from `latest` everywhere but one, and widen as it proves out.

> ℹ️ In the v4.x provider line, `latest` does not return versions with `exclude_from_latest` set. In v3.x it
could — so this behaviour is newer than a lot of the advice written about it.
</details>

<details><summary><strong>10 · What a review should assert</strong></summary>

```hcl
output "version_review" {
  value = {
    id          = module.image_version.id
    source      = module.image_version.source_kind          # provenance
    regions     = module.image_version.replica_regions
    replicas    = module.image_version.total_replica_count  # 🔴 read as a bill
    full        = module.image_version.is_fully_replicated  # assert true for production
    shrinkable  = module.image_version.can_remove_replica_regions
    cmk_gap     = module.image_version.regions_without_customer_managed_key
    retired     = module.image_version.is_excluded_from_latest
  }
}
```

> ⚠️ **`replicas` is the number to question**, not the region count. Five regions with one replica each costs
less than two regions with three each, and the second is the more common accident (example 6).

> ✅ **`full` should be `true` for anything production deploys from.** `false` means `Shallow`, which did not
copy the image and cannot serve VM creation at scale — and cannot be promoted, because the field is force-new.

> 🔒 **`cmk_gap` should be either empty or every region.** A mixed result means the customer-managed key was
applied inconsistently (example 7).

> ⚠️ **`shrinkable` is worth recording at creation**, because `false` cannot be changed later (example 8).

> 💡 **What no output can tell you** is whether anything actually deploys from this version. That is the
question that decides whether the replicas are worth paying for, and it lives in Azure Monitor, not here.
</details>

<details><summary><strong>11 · ⚠️ Destroy order, timeouts, and importing</strong></summary>

```hcl
# ✅ Correct: attribute references create the dependency edges.
gallery_name        = module.image.gallery_name
image_name          = module.image.name
resource_group_name = module.image.resource_group_name
location            = module.image.location

# ❌ Wrong: no edges, so a destroy can be attempted in the wrong order.
gallery_name = "gal_platform_prod"
image_name   = "ubuntu-22-04-lts"
```

> 🔴 **Azure will not delete an image definition that still has versions**, nor a gallery that still has
definitions: *"Can not delete resource before nested resources are deleted."* This resource is the innermost
one, so it must be destroyed first — and Terraform only knows that if the parent names arrive as attribute
references.

> ⚠️ **Raise the `create` timeout.** The resource is not considered created until replication completes, and
Microsoft's own guidance is that replicating to several regions "can take a while". This is by a wide margin the
slowest operation in the family:

```hcl
timeouts = { create = "2h" }
```

**Importing an existing version**

```bash
terraform import 'module.image_version.azurerm_shared_image_version.this' \
  "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-images/providers/Microsoft.Compute/galleries/gal_platform_prod/images/ubuntu-22-04-lts/versions/1.0.0"
```

> ⚠️ **Restate the source argument exactly.** All three source fields are force-new, so an imported version
whose configuration names a different source — or none — produces a plan that replaces it, which means
re-replicating every region.

> ⚠️ **And restate `replication_mode` and `deletion_of_replicated_locations_enabled`.** Both are force-new and
both have defaults, so leaving them unstated is how an import turns into a replacement.
</details>

<details><summary><strong>12 · 🏗️ End-to-end composition</strong></summary>

```hcl
provider "azurerm" {
  features {}
}

module "rg" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-resource-group.git?ref=v1.0.0"

  name     = "rg-images"
  location = "eastus"
}

module "gallery" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-shared-image-gallery.git?ref=v1.0.0"

  name                = "gal_platform_prod" # 🔴 gallery names reject dashes
  resource_group_name = module.rg.name
  location            = module.rg.location
  description         = "Hardened base images for platform workloads."
}

module "image" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-shared-image.git?ref=v1.0.0"

  name                = "ubuntu-22-04-lts" # ✅ dashes fine at this level
  gallery_name        = module.gallery.name
  resource_group_name = module.gallery.resource_group_name
  location            = module.gallery.location

  os_type     = "Linux"
  specialized = false # generalized

  identifier = {
    publisher = "contoso"
    offer     = "ubuntu-server"
    sku       = "22_04-lts-gen2"
  }
  # Gen2 + TrustedLaunchSupported by default — so the source below must be Gen2.
}

# ── The image source: a managed image, published into the gallery below ────
module "source_image" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-image.git?ref=v1.0.0"

  name                = "img-ubuntu-build-812"
  resource_group_name = module.rg.name
  location            = module.rg.location
}

# ── Per-region customer-managed keys: ONE PER REGION, each co-located with the
#    gallery's subscription and region (example 7). The key itself is provisioned
#    out of band and passed by reference — never a key value in configuration.
module "des_eastus" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-disk-encryption-set.git?ref=v1.0.0"

  name                = "des-images-eastus"
  resource_group_name = module.rg.name
  location            = "eastus"
  key_vault_key_id    = var.image_key_id_eastus
}

module "des_westus2" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-disk-encryption-set.git?ref=v1.0.0"

  name                = "des-images-westus2"
  resource_group_name = module.rg.name
  location            = "westus2" # ⚠️ a set cannot serve a region it is not in
  key_vault_key_id    = var.image_key_id_westus2
}

# ── This module: the version ────────────────────────────────────────────────
module "image_version" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-shared-image-version.git?ref=v1.0.0"

  name = "1.4.812" # major.minor.<ci build> (example 2)

  gallery_name        = module.image.gallery_name
  image_name          = module.image.name
  resource_group_name = module.image.resource_group_name
  location            = module.image.location

  # Exactly one source (example 3). Must be Gen2 to match the definition (example 4).
  managed_image_id = module.source_image.id

  # Reach and cost. One replica per region unless a region scales out hard (example 6).
  target_region = [
    {
      name                   = "eastus"
      regional_replica_count = 2
      storage_account_type   = "Standard_ZRS"
      disk_encryption_set_id = module.des_eastus.id
    },
    {
      name                   = "westus2"
      regional_replica_count = 1
      storage_account_type   = "Standard_ZRS"
      disk_encryption_set_id = module.des_westus2.id # 🔒 one set PER REGION (example 7)
    },
  ]

  # 🔴 Set at creation: force-new, and the default forbids removing a region (example 8).
  deletion_of_replicated_locations_enabled = true

  # Full replication — Shallow cannot serve VMs at scale and cannot be promoted.
  replication_mode = "Full"

  # Replication is slow; the resource is not created until it finishes (example 11).
  timeouts = { create = "2h" }

  tags = { owner = "platform", build = "ci-4812", commit = var.git_sha }
}

# ── Consumers: PIN in production ───────────────────────────────────────────
module "nic_vm" {
  source              = "git::https://github.com/microsoftexpert/terraform-azurerm-network-interface.git?ref=v1.0.0"
  name                = "nic-vm"
  resource_group_name = module.rg.name
  location            = "eastus"

  ip_configurations = [{
    name      = "internal"
    subnet_id = var.vm_subnet_id
  }]
}

module "vm" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-linux-virtual-machine.git?ref=v1.0.0"

  admin_username        = "azureadmin"

  network_interface_ids = [module.nic_vm.id]

  size                  = "Standard_D2s_v5"

  name                = "vm-app-01"
  resource_group_name = module.rg.name
  location            = "eastus"

  # ✅ Pinned: reproducible. Use module.image.id instead to float to `latest`.
  source_image_id = module.image_version.id
}

output "version_posture" {
  value = {
    replicas   = module.image_version.total_replica_count          # read as a bill
    full       = module.image_version.is_fully_replicated          # assert true
    shrinkable = module.image_version.can_remove_replica_regions   # true, set deliberately
    cmk_gap    = module.image_version.regions_without_customer_managed_key # assert []
  }
}
```

> 🔒 What the composition gets right: exactly one source, a customer-managed key in **every** region rather than
one, zone-redundant replicas, one replica per region except where scale-out justifies two,
`deletion_of_replicated_locations_enabled` decided at creation rather than discovered later, `Full` replication,
a raised `create` timeout, a build number and commit in the tags, and a **pinned** `source_image_id` in the
consumer.

> ⚠️ What no plan will tell you: whether `module.source_image` is really a Gen2 generalized image matching the
definition (it fails here if not, naming this version), whether anything ever deploys from this version, or what
the replicas cost.

> 💡 `cmk_gap` is the assertion to encode. An empty list means every region is customer-key encrypted; the full
region list means none is. Anything in between is rejected before it ever reaches Azure.
</details>

## 📥 Inputs

| Input | Type | Default | Notes |
|---|---|---|---|
| `name` | `string` | — | **Required.** Force-new. 🔴 `Major.Minor.Patch`, integers only. |
| `gallery_name` / `image_name` | `string` | — | **Required.** Force-new. Pass the attributes. |
| `resource_group_name` / `location` | `string` | — | **Required.** Force-new. The **gallery's**. |
| `target_region` | `list(object(...))` | — | **Required, ≥ 1.** Mostly in-place; `disk_encryption_set_id` is force-new. |
| `managed_image_id` | `string` | `null` | Force-new. 🔴 **Exactly one** source. |
| `os_disk_snapshot_id` | `string` | `null` | Force-new. 🔴 **Exactly one** source. |
| `blob_uri` | `string` | `null` | Force-new. 🔴 Requires `storage_account_id`. 🔒 No SAS token. |
| `storage_account_id` | `string` | `null` | Force-new. Required with — and only with — `blob_uri`. |
| `replication_mode` | `string` | `"Full"` | Force-new. `Shallow` does not copy the image. |
| `deletion_of_replicated_locations_enabled` | `bool` | `false` | 🔴 Force-new. `false` forbids removing a region. |
| `exclude_from_latest` | `bool` | `false` | ✅ In place. The safe way to retire a version. |
| `end_of_life_date` | `string` | `null` | ✅ In place. 🔴 Advisory only. |
| `tags` | `map(string)` | `{}` | ✅ In place. |
| `timeouts` | `object(...)` | `null` | 💡 Raise `create` — replication is slow. |

<details><summary><strong>Full schemas</strong></summary>

```hcl
variable "target_region" {
  type = list(object({
    name                        = string
    regional_replica_count      = number
    storage_account_type        = optional(string)
    exclude_from_latest_enabled = optional(bool)
    disk_encryption_set_id      = optional(string)
  }))
  # Required, at least one entry, and no duplicate regions — Azure treats the list as a set, so a duplicate is
  # either a copy-paste error or two entries whose settings silently conflict.
  # storage_account_type IS enforced as a closed set, because the provider says "possible values are" rather
  # than "include" — the opposite treatment from the image definition's disk_types_not_allowed.
  validation {
    condition = alltrue([
      for r in var.target_region :
      r.storage_account_type == null || contains(["Standard_LRS", "Premium_LRS", "Standard_ZRS"], coalesce(r.storage_account_type, "Standard_LRS"))
    ])
    error_message = "target_region storage_account_type must be one of: Standard_LRS, Premium_LRS, Standard_ZRS ..."
  }
  # Anchored to the exact resource type with $, because a parent and a child Resource ID extend the same path.
  validation {
    condition = alltrue([
      for r in var.target_region :
      r.disk_encryption_set_id == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft[.]Compute/diskEncryptionSets/[^/]+$", coalesce(r.disk_encryption_set_id, "")))
    ])
    error_message = "target_region disk_encryption_set_id must be a full disk encryption set Resource ID ..."
  }
}

# The two provider-documented cross-field rules are placed on DIFFERENT variables, and neither placement is
# arbitrary: a validation condition must reference its own variable, so each rule lives on a variable it
# genuinely names. Both messages say which one carries the check, because they name arguments the caller may
# not have edited. See example 3.
variable "blob_uri" {
  type    = string
  default = null
  # A SAS token here would be stored in plaintext in state, and sensitive = true would not change that — it
  # redacts plan output, it does not encrypt state. So the query string is rejected outright. See example 5.
  validation {
    condition     = var.blob_uri == null || !strcontains(coalesce(var.blob_uri, ""), "?")
    error_message = "blob_uri appears to carry a query string, which usually means a SAS token has been appended ..."
  }
  # Exactly-one-of is carried HERE, because blob_uri is one of the three sources and so the condition
  # references its own variable naturally.
  validation {
    condition = 1 == length([
      for v in [var.managed_image_id, var.os_disk_snapshot_id, var.blob_uri] : v if v != null
    ])
    error_message = "Exactly one of managed_image_id, os_disk_snapshot_id and blob_uri must be set ... (This check is carried by blob_uri ...)"
  }
}

variable "storage_account_id" {
  type    = string
  default = null
  # The pairing is carried HERE, because this condition references var.storage_account_id.
  validation {
    condition     = (var.blob_uri == null) == (var.storage_account_id == null)
    error_message = "blob_uri and storage_account_id must be supplied together ..."
  }
}
```
</details>

## 🧾 Outputs

| Output | Description | Sensitive |
|---|---|---|
| `id` | The Resource ID. **Pin this** in production. | no |
| `name` | The version number. Force-new. | no |
| `gallery_name` / `image_name` / `resource_group_name` / `location` | Identity. | no |
| `source_kind` / `source_id` | Provenance. Force-new. | no |
| `replica_regions` | Where the image can be deployed. | no |
| `total_replica_count` | 🔴 **Read as a bill.** | no |
| `replica_counts_by_region` / `storage_account_types_by_region` | Per-region detail. | no |
| `zone_redundant_regions` | Zone-redundant replicas. Empty = all LRS. | no |
| `regions_with_customer_managed_key` | 🔒 Where your own key is used. | no |
| `regions_without_customer_managed_key` | 🔒 **The gap.** Assert `[]` or all. | no |
| `uses_customer_managed_key` | Any region at all. | no |
| `is_excluded_from_latest` | Version-wide retirement. | no |
| `regions_excluded_from_latest` | ⚠️ The per-region twin. | no |
| `replication_mode` / `is_fully_replicated` | `Full` vs `Shallow`. | no |
| `can_remove_replica_regions` | 🔴 Force-new; assert at creation. | no |
| `replicas_are_billed_whether_used` | Always `true`. | no |
| `end_of_life_date_is_advisory_only` | Always `true`. | no |

## 🧠 Architecture Notes

- **Both provider-documented cross-field rules are enforced, and they are carried by different variables.** A
  validation condition must reference its own variable — Terraform rejects one that does not, at `init` —  so a
  cross-field rule has to be *placed* on a variable it genuinely names rather than gathered somewhere neutral.
  Exactly-one-of therefore lives on `blob_uri`, which is one of the three sources; the pairing lives on
  `storage_account_id`, which it references directly. The placement is visible to the caller, whose error
  message names arguments they may not have touched, so both messages state which variable carries the check
  and why.

- **The source arguments are validated for the probable mistake, not for a closed type list.**
  `managed_image_id` legitimately accepts a managed image *or* a virtual machine, and `os_disk_snapshot_id` a
  snapshot *or* a managed disk, so enforcing an exact type would reject legal input. What is enforced instead is
  the cross-wiring: a snapshot ID in `managed_image_id`, an image or VM ID in `os_disk_snapshot_id`. That is the
  error people actually make and it is detectable.

- **`storage_account_id` and `disk_encryption_set_id` ARE anchored to their exact resource types, with `$`.**
  A parent and a child Resource ID extend the same path, so an unanchored check accepts the wrong resource in
  either direction — a container ID would satisfy an unanchored storage-account pattern.

- **`storage_account_type` is enforced as a closed set while the sibling definition module's
  `disk_types_not_allowed` is not.** The difference is the provider's own wording: "possible values are" here
  against "possible values include" there. This library enforces what the provider documents and no more, and
  that distinction is where the rule bites.

- **`blob_uri` rejects a query string rather than accepting a SAS token as sensitive.** Marking it sensitive
  would redact plan output while leaving the token in plaintext in state, which is worse than refusing it —
  because it invites relaxing the control that actually matters. Azure reads the blob through the account named
  in `storage_account_id`, so no credential is needed at all.

- **`target_region` is rendered from a map keyed on the lowercased region name.** That makes the emitted block
  order canonical, so a caller reordering the list produces no diff, and it pairs with a validation rejecting
  duplicate regions rather than letting two entries for one region silently conflict.

- **Two further documented Azure rules about customer-managed keys are enforced, both discovered in the
  platform docs rather than the provider's.** Azure requires encryption to cover **every** target region once
  it is used for any — *"If you're using encryption on the OS disk, use encryption in all regions"* — and it
  supports gallery encryption only "for VMs, disks, snapshots and managed images", which excludes a VHD blob
  source. Both were apply-time failures; both are now plan-time ones. This is also why the locality rule is
  stated carefully: the set shares the **gallery's subscription**, but its **region must match the target
  region it encrypts**, because encryption sets are regional resources.

- **`regions_without_customer_managed_key` is emitted as the complement of the with-key list, deliberately.**
  Because `disk_encryption_set_id` is per region, a customer-managed key can be applied where someone tested and
  omitted everywhere else — a partial rollout that no single boolean reveals. `uses_customer_managed_key` alone
  would read as reassurance while being true of a version with one encrypted region out of five.

- **The two exclude-from-latest fields get two separate outputs.** `is_excluded_from_latest` and
  `regions_excluded_from_latest` have nearly the same meaning at different scopes, and collapsing them would
  reproduce in the outputs the exact confusion the provider's naming creates.

- **`can_remove_replica_regions` exists because the underlying default is a trap.**
  `deletion_of_replicated_locations_enabled` defaults to `false` *and* is force-new, so a version created with
  the default can never have a region removed — the correction is itself a replacement. Emitting it makes the
  choice reviewable at creation, which is the only time it can be made.

- **Two constant `true` outputs are justified.** `replicas_are_billed_whether_used` describes a cost that
  appears in no plan, output or state file, and that distinguishes a heavily-used version from an abandoned one
  not at all. `end_of_life_date_is_advisory_only` describes a retirement Azure does not enforce — the image
  stays deployable, silently.

- **The RBAC table states that plan access here is not credential access**, which follows from accepting no SAS
  token and emitting no secret. That is worth saying explicitly in a library where it is not universally true.

## 🧱 Design Principles

| Concern | Secure default (empty call) | Opt-out (caller must type it) |
|---|---|---|
| Credentials in state | no SAS token accepted; query string rejected | — |
| Ambiguous or missing source | exactly-one-of enforced offline | — |
| Cross-wired source arguments | the probable mistake rejected | — |
| Wrong-resource IDs | anchored to the exact type with `$` | — |
| Unencrypted-looking replicas | platform-managed encryption always on | supply a disk encryption set |
| Partial customer-key rollout | rejected offline; `regions_without_customer_managed_key` emitted | — |
| Encryption on an unsupported source | `blob_uri` + a key rejected offline | — |
| Invisible replica cost | `total_replica_count` + `replicas_are_billed_whether_used` | — |
| Images that cannot serve scale | `replication_mode = "Full"` | `"Shallow"`, knowingly and permanently |
| Un-shrinkable replication | `can_remove_replica_regions` emitted | set the flag `true` at creation |
| Retirement that retires nothing | `end_of_life_date_is_advisory_only` emitted | — |
| Confusable latest-exclusion scopes | two separate outputs | — |
| Names Azure will reject | `Major.Minor.Patch` enforced offline | — |
| Silent duplicate regions | rejected | — |
| Over-rejecting legal input | source types left open | — |

- Before the first apply: the version name is three integers, and the source matches the definition.
- Before production: `deletion_of_replicated_locations_enabled` is force-new — decide it now.
- Before adding regions: each replica is billed whether used or not.
- Before a customer-managed key: one encryption set **per region**, co-located with the gallery.
- Before retiring: use `exclude_from_latest`, not deletion, and do not rely on `end_of_life_date`.
- Before wiring: pass `module.<image>.name`, never a string literal.

## 🚀 Runbook

```bash
terraform init -backend=false
terraform validate
terraform fmt -check
```

- Pin the source to a tag — `?ref=v1.0.0` — never a branch.
- Plan-only from here. A human applies from CI.
- ✅ **In place:** `exclude_from_latest`, `end_of_life_date`, `tags`, and adding regions or changing replica
  counts and storage types.
- 🔴 **Force-new:** the three sources, `storage_account_id`, `replication_mode`,
  `deletion_of_replicated_locations_enabled`, and any region's `disk_encryption_set_id`.
- 🔴 **A region cannot be removed** unless the version was created with
  `deletion_of_replicated_locations_enabled = true`.
- ⚠️ **Raise the `create` timeout.** Replication must finish before the resource is created.
- ⚠️ **Destroy this before the definition and the gallery** — attribute references make Terraform do that.
- 💡 **Retire with `exclude_from_latest`**, not by deleting the version.

## 🧪 Testing

`terraform validate` and `terraform fmt -check` are the offline gate. They confirm:

- `name` is exactly three period-separated integers, none exceeding 2147483647;
- `gallery_name` and `image_name` are non-empty and are not Resource IDs, and `gallery_name` has no dash;
- `resource_group_name` and `location` are non-empty;
- `target_region` has at least one entry, no duplicate regions, non-empty names, and a replica count of at
  least 1 in each;
- every `storage_account_type` is one of the three legal values;
- every `disk_encryption_set_id` is a disk-encryption-set Resource ID anchored to that exact type;
- customer-managed encryption is **all-or-nothing** across `target_region` — a partial rollout is rejected;
- a `blob_uri` source is **not** combined with any `disk_encryption_set_id`, which Azure does not support;
- **exactly one** of `managed_image_id`, `os_disk_snapshot_id` and `blob_uri` is set;
- `blob_uri` and `storage_account_id` are supplied together, in both directions;
- `blob_uri` is `https://` and carries **no query string**, so no SAS token can reach state;
- `managed_image_id` does not point at a snapshot or disk, and `os_disk_snapshot_id` does not point at an image
  or VM;
- `storage_account_id` is anchored to `Microsoft.Storage/storageAccounts/<name>`;
- `replication_mode` is `Full` or `Shallow`;
- `end_of_life_date` starts with an RFC3339 date;
- no output is sensitive, and no secret or SAS token is accepted;
- the module declares no `provider` block.

> 💡 These were proved by evaluating the conditions in `terraform console` inside the module —
which **does** fire root-module variable validations, unlike `terraform validate` on a calling configuration. A
name of `v1.0.0` fires the format check; supplying no source fires the exactly-one-of check; a `blob_uri` without
a `storage_account_id` fires the pairing check; a `?sv=...` suffix fires the SAS check; two `eastus` entries fire
the duplicate-region check; a disk encryption set on one of two regions fires the all-or-nothing check; and a
`blob_uri` alongside any encryption set fires the unsupported-source check.

> ⚠️ And a harness property worth knowing before concluding a check is missing: Terraform **skips** a validation
whose referenced variable has already failed. Because the exactly-one-of check is carried by `blob_uri` and the
pairing check by `storage_account_id`, a configuration that also supplies a malformed `blob_uri` may report that
error alone — fix it and re-run rather than assuming the cross-field checks are absent.

What only `plan` and `apply` exercise:

- whether the gallery and the image definition exist, and whether the caller may publish into them;
- whether the version number is already taken.

What **no** Terraform command checks at any stage:

- 🔴 **whether the source matches the image definition** — its OS, generation, architecture, security type, or
  whether it was generalized. All of it fails here, naming this version rather than the definition;
- 🔴 **whether each disk encryption set is in the gallery's subscription and in the region it encrypts**, both of
  which Azure requires;
- 🔴 **whether `Standard_ZRS` is available** in each named region;
- 🔴 **what the replicas cost**, or whether anything ever deploys from this version;
- **whether an encrypted source is being used across a subscription boundary**, which Azure refuses.

## 💬 Example Output

```text
Outputs:

can_remove_replica_regions           = true
end_of_life_date_is_advisory_only    = true
gallery_name                         = "gal_platform_prod"
id                                   = "/subscriptions/00000000-.../galleries/gal_platform_prod/images/ubuntu-22-04-lts/versions/1.4.812"
image_name                           = "ubuntu-22-04-lts"
is_excluded_from_latest              = false
is_fully_replicated                  = true
location                             = "eastus"
name                                 = "1.4.812"
regions_excluded_from_latest         = []
regions_with_customer_managed_key    = [
  "eastus",
  "westus2",
]
regions_without_customer_managed_key = []
replica_counts_by_region             = {
  "eastus"  = 2
  "westus2" = 1
}
replica_regions                      = [
  "eastus",
  "westus2",
]
replicas_are_billed_whether_used     = true
replication_mode                     = "Full"
resource_group_name                  = "rg-images"
source_id                            = "/subscriptions/00000000-.../providers/Microsoft.Compute/images/img-ubuntu-build-812"
source_kind                          = "managed_image_or_vm"
storage_account_types_by_region      = {
  "eastus"  = "Standard_ZRS"
  "westus2" = "Standard_ZRS"
}
total_replica_count                  = 3
uses_customer_managed_key            = true
zone_redundant_regions               = [
  "eastus",
  "westus2",
]
```

> 🔒 **`regions_without_customer_managed_key = []`** is the line to check first. Empty means the key was applied
to every region, not just the one someone tested (example 7).

> 🔴 **`total_replica_count = 3`** is three stored, billed copies of this image — read it as a bill, because
`replicas_are_billed_whether_used` is always `true` (example 6).

> ✅ **`can_remove_replica_regions = true`** means this version was created able to shrink its replication.
`false` here cannot be corrected in place (example 8).

> ✅ **`is_fully_replicated = true` with `zone_redundant_regions` covering every region** — the resilient shape.

> ℹ️ **`source_kind` and `source_id` are one answer each**, rather than three source fields of which two are
always null (example 3).

## 🔍 Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Plan rejects the version name | It is not three integers. | `1.0.0`, not `v1.0.0` or `1.0` (example 2). |
| `The image version name is invalid` at apply | A name this module's check did not see. | Use `Major.Minor.Patch` (example 2). |
| Plan says exactly one source must be set | Zero or two of the three were supplied. | Supply one (example 3). |
| Plan rejects `blob_uri` without `storage_account_id` | The provider requires the pair. | Supply both, or neither (example 3). |
| Plan rejects `blob_uri` for a query string | A SAS token was appended. | Use RBAC on the storage account (example 5). |
| Plan says `managed_image_id` points at a snapshot | The source arguments are cross-wired. | Move it to `os_disk_snapshot_id` (example 3). |
| Plan rejects a duplicate region | Two entries name the same region. | Merge them into one (example 6). |
| Apply fails on a Gen1/Gen2 mismatch | The source does not match the definition. | Fix the source; read the definition's `is_gen2` (example 4). |
| Apply fails saying the source is encrypted | Encrypted source, different subscription. | Co-locate source and gallery (example 4). |
| `ZRS storage account type is not supported in this region` | That region has no zone-redundant storage. | Use `Standard_LRS` there (example 6). |
| `disk encryption set must be in the same subscription` | The set is in another subscription. | Move it into the gallery's subscription (example 7). |
| Plan rejects a mixed encryption posture | Some regions have a key and some do not. | Azure requires all or none — supply one set per region (example 7). |
| Plan rejects a key alongside `blob_uri` | Azure does not encrypt a VHD-blob source. | Publish from a managed image or snapshot (example 7). |
| `A disk encryption set is required for disk ... in target region` | A partial rollout reached Azure. | Cover every region (example 7). |
| Removing a region fails | `deletion_of_replicated_locations_enabled` is `false`. | It is force-new — republish (example 8). |
| Create times out | Replication had not finished. | Raise the `create` timeout (example 11). |
| A VM cannot find the image in a region | That region is not in `target_region`. | Add it — an in-place change (example 6). |
| `latest` returns an older version | `latest` orders by number, not date. | Do not back-fill version numbers (example 2). |
| An expired version is still deployed | End-of-life dates are advisory. | Set `exclude_from_latest` (example 9). |
| Deleting a version broke a deployment | Pinned consumers lost their image. | Retire with `exclude_from_latest` (example 9). |
| `Can not delete resource before nested resources are deleted` | Destroy order. | Reference parents by attribute (example 11). |
| An import proposes a replacement | A force-new field was left at its default. | Restate source, mode and safety flag (example 11). |
| Wanted `prevent_destroy` | `lifecycle` is not valid inside a `module` block. | Use a `CanNotDelete` management lock instead. |

## 🔗 Related Docs

- [`azurerm_shared_image_version`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/shared_image_version) — provider documentation.
- [Create an image definition and an image version](https://learn.microsoft.com/azure/virtual-machines/image-version) — the three-level model of example 1.
- [Troubleshoot images in an Azure Compute Gallery](https://learn.microsoft.com/azure/virtual-machines/troubleshooting-shared-images) — the version-name, ZRS and disk-encryption-set errors quoted in examples 2, 6 and 7.
- [Store and share images in an Azure Compute Gallery](https://learn.microsoft.com/azure/virtual-machines/shared-image-galleries) — replication, replica counts, and the advisory nature of end-of-life dates (examples 6 and 9).
- Sibling modules: `terraform-azurerm-shared-image`, `terraform-azurerm-shared-image-gallery`, `terraform-azurerm-image`, `terraform-azurerm-snapshot`, `terraform-azurerm-storage-account`, `terraform-azurerm-disk-encryption-set`, `terraform-azurerm-linux-virtual-machine`, `terraform-azurerm-windows-virtual-machine`.
- This module's [`SCOPE.md`](./SCOPE.md).

> 💙 *"Infrastructure as Code should be standardized, consistent, and secure."*
