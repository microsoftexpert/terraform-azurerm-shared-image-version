# SCOPE — terraform-azurerm-shared-image-version

## Design intent

An image version is the only resource in the Azure Compute Gallery family that holds a usable image, and the
only one a build produces. Everything above it — the gallery, and the image definition — is created once and
left alone; versions arrive on every image build. This module owns exactly the version, so that publishing one
never puts an immutable parent in a plan. It is also the level where the two decisions that cost real money and
real availability are made: which regions the image is replicated to, and how many replicas each holds.

## In scope

- `azurerm_shared_image_version` — keystone `this` (single).
- Its required `target_region` blocks (one or more), including per-region replica count, storage account type,
  per-region `latest` exclusion, and per-region customer-managed key.

## Out of scope / consumed by id

- **The gallery** — `terraform-azurerm-shared-image-gallery`, consumed via `gallery_name`.
- **The image definition** — `terraform-azurerm-shared-image`, consumed via `image_name`. The definition
  constrains this version's OS type, generation, architecture and security type, and this module cannot see any
  of that.
- **The image source** — exactly one of a managed image or VM (`terraform-azurerm-image`), an OS disk snapshot
  (`terraform-azurerm-snapshot`), or a VHD blob in a storage account (`terraform-azurerm-storage-account` plus
  `terraform-azurerm-storage-blob`). None is created here.
- **Customer-managed keys** — `terraform-azurerm-disk-encryption-set`, consumed by `id` per region. Sets are
  regional, so one is needed per target region, each in the gallery's subscription.
- **VMs built from the image** — `terraform-azurerm-linux-virtual-machine` /
  `terraform-azurerm-windows-virtual-machine`, which consume this module's `id` as `source_image_id`.
- The resource group (consumed via `resource_group_name`; this module does not create it).

## Consumes

| Input | Type | Source module |
|---|---|---|
| `name` | `string` | caller — force-new, `Major.Minor.Patch` integers only |
| `gallery_name` | `string` | `terraform-azurerm-shared-image` output `gallery_name` |
| `image_name` | `string` | `terraform-azurerm-shared-image` output `name` |
| `resource_group_name` / `location` | `string` | `terraform-azurerm-shared-image` outputs |
| `target_region` | `list(object(...))` | caller — **required**, at least one entry |
| `managed_image_id` | `string` | `terraform-azurerm-image` output `id` — one source only |
| `os_disk_snapshot_id` | `string` | `terraform-azurerm-snapshot` output `id` — one source only |
| `blob_uri` + `storage_account_id` | `string` | `terraform-azurerm-storage-account` — one source only, and paired |
| `target_region[*].disk_encryption_set_id` | `string` | `terraform-azurerm-disk-encryption-set` output `id` |
| `tags` | `map(string)` | caller — updates in place |
| `timeouts` | `object(...)` | caller — all four operations exist; `create` is the one to raise |

## 🔑 Required Azure RBAC Roles / Permissions

| Operation | Role | Scope |
|---|---|---|
| Create, update or delete the version | **Contributor** | **the gallery** |
| Read the source managed image or VM | **Reader** | the source resource |
| Read the source snapshot or disk | **Reader** | the source resource |
| Read the source VHD blob | **Reader** on the account, plus data-plane read | **the storage account** |
| Use a customer-managed key | **Reader** | the disk encryption set |
| Deploy a VM from this version | **Reader** | the gallery |

Least privilege: `Contributor` at the **gallery** `id`, plus `Reader` on whichever single source is used. No
credential is read to populate any output of this module, so plan access here is not credential access — and
notably this module accepts **no SAS token** for the blob route, precisely so that no credential enters state.

## Azure Prerequisites

- **The gallery and the image definition already exist**, passed as attribute references rather than literals.
- **Exactly one image source exists**: a managed image or VM, an OS disk snapshot or disk, or a page blob plus
  its storage account.
- **The source matches the image definition** — its OS, Hyper-V generation, architecture and security type. A
  `TrustedLaunchSupported` definition needs a Gen2 source with no VM Guest State, generalized before upload.
- **The source and the gallery are in the same subscription if the source is encrypted.** Azure refuses a
  cross-subscription version from an encrypted source.
- For a customer-managed key: **one disk encryption set per target region**, each in that region and in the
  gallery's subscription, covering **every** target region — Azure permits no partial rollout.
- For `Standard_ZRS` replicas: a region that supports zone-redundant storage.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; this module
  declares none of these.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | The version's Resource ID. | **VM `source_image_id`** — the pinned form |
| `name` | The version number. Force-new. | review |
| `gallery_name` / `image_name` / `resource_group_name` / `location` | Identity. | review |
| `source_kind` / `source_id` | Provenance. Force-new. | **provenance review** |
| `replica_regions` | Where the image can be deployed. | capacity review |
| `total_replica_count` | 🔴 Read as a bill. | **cost review** |
| `replica_counts_by_region` / `storage_account_types_by_region` | Per-region detail. | cost review |
| `zone_redundant_regions` | Where replicas survive a zone loss. | resilience review |
| `regions_with_customer_managed_key` | Where your own key is used. | 🔒 security review |
| `regions_without_customer_managed_key` | 🔒 The complement — catches partial rollout. | security review |
| `uses_customer_managed_key` | Any region at all. | security review |
| `is_excluded_from_latest` | Version-wide retirement. | lifecycle review |
| `regions_excluded_from_latest` | ⚠️ The separate per-region setting. | lifecycle review |
| `replication_mode` / `is_fully_replicated` | `Full` vs `Shallow`. | capacity review |
| `can_remove_replica_regions` | 🔴 Force-new; `false` cannot be fixed. | change review |
| `replicas_are_billed_whether_used` | Always `true`. | cost review |
| `end_of_life_date_is_advisory_only` | Always `true`. | lifecycle review |

> No secret is accepted and none is emitted. The blob route deliberately takes no SAS token: Azure reads the
> blob through the storage account named by `storage_account_id`, so access is granted with RBAC on that account
> rather than by embedding a credential that would be stored in plaintext in state.

## Provider gotchas

- **The version name must be exactly `Major.Minor.Patch`, three integers**, each parsed as a 32-bit integer.
  Azure's error: *"The image version name should follow Major(int).Minor(int).Patch(int) format, for e.g: 1.0.0,
  2018.12.1 etc"*. No `v` prefix, no two-part version, no pre-release suffix.
- **`latest` resolves by highest major, then minor, then patch — not by publication time.** `1.9.0` published
  after `1.10.0` is not the latest.
- **"You must specify exact one of `blob_uri`, `managed_image_id` and `os_disk_snapshot_id`"**, and **"`blob_uri`
  and `storage_account_id` must be specified together"**. Both are documented by the provider and both are
  enforced here, in both directions.
- **Two different exclude-from-latest fields exist**: the version-wide `exclude_from_latest` and the per-region
  `target_region[*].exclude_from_latest_enabled`. Nearly the same name, different scope.
- **`replication_mode = "Shallow"` does not copy the image** into target regions and is unsuitable for creating
  VMs at scale. It is force-new, so it cannot be promoted to `Full`.
- **`deletion_of_replicated_locations_enabled` is force-new and defaults to `false`**, so a version whose
  replication list may ever need to shrink must be created with it `true`. Discovering this when a region
  removal fails is too late.
- **A disk encryption set must be in the gallery's subscription and in the same region as the target region it
  encrypts** — sets are regional, so one per region. Encryption must cover **every** target region once used for
  any, cannot be reverted to platform-managed keys afterwards, is **unsupported with a `blob_uri` source**, and
  is force-new.
- **An encrypted source cannot produce a version in a different subscription.** Azure rejects it outright.
- **`Standard_ZRS` is not available in every region** — *"ZRS storage account type is not supported in this
  region."*
- **Creating a version is slow**, because the resource is not considered created until replication completes.
  The `create` timeout is the one worth raising.
- **Every replica is stored and billed** whether or not a VM is ever created from it.
- **`lifecycle` is not valid inside a `module` block**, so a caller cannot add `prevent_destroy`.

## Design decisions

- Per this module suite's single-primary-resource convention, the version is a standalone module: it is the
  level a build produces, and publishing one should never put an immutable gallery or definition in a plan.
- Both provider-documented cross-field rules are enforced, per this suite's rule that a documented requirement
  is validated rather than merely described: exactly-one-of the three sources, and the `blob_uri` /
  `storage_account_id` pairing in both directions. The two are carried by **different** variables, because a
  validation condition must reference its own variable and Terraform rejects one that does not: exactly-one-of
  lives on `blob_uri`, which is one of the three sources, and the pairing lives on `storage_account_id`, which
  it references directly. The error messages say which variable carries each check, since they name arguments
  the caller may not have edited.
- Resource-ID checks are **anchored to the exact resource type with `$`** for `storage_account_id` and
  `disk_encryption_set_id`, since a parent and a child ID extend the same path and an unanchored check would
  accept the wrong resource in either direction.
- Where several resource types are legitimately accepted — `managed_image_id` takes a managed image *or* a VM,
  `os_disk_snapshot_id` takes a snapshot *or* a disk — the module does **not** enforce a closed type list, which
  would reject legal input. Instead it validates the **probable mistake**: cross-wiring the two, which is
  detectable and is the error people actually make.
- `blob_uri` rejects a query string, because a SAS token appended there would be stored in plaintext in state.
  The module accepts no credential at all for this route by design.
- `storage_account_type` **is** enforced as a closed set, because the provider says "possible values are"
  rather than "include" — the opposite treatment from the image definition's `disk_types_not_allowed`, and for
  that stated reason.
- `target_region` is rendered from a map keyed on the lowercased region name, so the block order is canonical
  and a caller reordering the list produces no diff. Duplicate regions are rejected rather than silently
  merged.
- Cost and encryption posture are emitted rather than assumed. `total_replica_count`,
  `replicas_are_billed_whether_used` and `replica_counts_by_region` make the bill visible, and
  `regions_without_customer_managed_key` is emitted **as the complement of** the with-key list so the posture is
  legible per region; the all-or-nothing rule Azure documents is enforced, so the mixed case fails offline.
- Derived facts are stated positively — `is_fully_replicated`, `can_remove_replica_regions` — following this
  suite's rule that a negated field is where a review goes wrong.
- Two constant `true` outputs are emitted. `replicas_are_billed_whether_used` describes a cost that appears in
  no plan, output or state file; `end_of_life_date_is_advisory_only` describes a retirement that Azure does not
  enforce. Both are consequential, invisible, and not inferable from any other field.
- All argument facts, force-new behaviour, cross-field rules and naming constraints here are confirmed against
  the live provider schema and its documentation, and against the published Azure API validation messages.
