variable "name" {
  type        = string
  description = <<-EOT
    The version number, which is also the resource's name. Required and force-new.

    **Azure requires exactly `Major.Minor.Patch`, three integers.** Its error is unambiguous: *"The image
    version name is invalid. The image version name should follow Major(int).Minor(int).Patch(int) format, for
    e.g: 1.0.0, 2018.12.1 etc"*. So `1.0.0` and `2018.12.1` are valid, and `v1.0.0`, `1.0`, `1.0.0-rc1` and
    `latest` are not.

    **This is not semantic versioning even though it looks like it.** There are no pre-release or build
    suffixes, and each segment is parsed as a 32-bit integer, so the maximum per segment is 2,147,483,647 — a
    date-derived scheme like `20260729.1.0` fits, but a Unix timestamp in the first segment will not for much
    longer.

    **`latest` is resolved by ordering, not by recency of publication.** Azure picks the highest major, then
    minor, then patch — so publishing `1.9.0` after `1.10.0` does not make it the latest. Zero-pad or plan your
    numbering if that matters.

    A common working scheme is `<major>.<minor>.<build>`, where the build number comes from CI. It keeps
    `latest` meaningful and makes a version traceable to the pipeline run that produced it.
  EOT

  validation {
    condition     = can(regex("^[0-9]+[.][0-9]+[.][0-9]+$", var.name))
    error_message = "name must be exactly three integers separated by periods, e.g. \"1.0.0\" or \"2018.12.1\". Azure rejects anything else: \"The image version name should follow Major(int).Minor(int).Patch(int) format\". A leading \"v\", a two-part version, a pre-release suffix and the word \"latest\" are all invalid."
  }

  validation {
    condition = alltrue([
      for seg in split(".", var.name) :
      can(tonumber(seg)) ? tonumber(seg) <= 2147483647 : false
    ])
    error_message = "Each segment of name is converted to a 32-bit integer by Azure, so no segment may exceed 2147483647. A Unix timestamp or a long date-time string used as a segment will overflow."
  }
}

variable "gallery_name" {
  type        = string
  description = <<-EOT
    The name of the Azure Compute Gallery the image definition lives in. Required and force-new.

    **Pass the attribute, not a literal:** `gallery_name = module.image.gallery_name`. A hard-coded string
    creates no dependency edge, so `terraform destroy` may attempt the gallery or the definition before this
    version — which Azure rejects with *"Can not delete resource before nested resources are deleted"*, leaving
    the destroy failed part-way.

    Gallery names cannot contain dashes. A hyphenated value here names no gallery that can exist, so the
    apply fails on lookup rather than on validation.
  EOT

  validation {
    condition     = length(trimspace(var.gallery_name)) > 0
    error_message = "gallery_name must not be empty."
  }

  validation {
    condition     = !startswith(var.gallery_name, "/subscriptions/")
    error_message = "gallery_name looks like a Resource ID, but this argument takes the gallery's NAME. Pass `module.image.gallery_name` or `module.gallery.name`, not an `id`."
  }

  validation {
    condition     = !strcontains(var.gallery_name, "-")
    error_message = "gallery_name contains a dash, and Azure gallery names cannot — only letters, digits, underscores and periods are permitted. Since no gallery of this name can exist, the apply would fail on lookup. Note that the image DEFINITION name may contain dashes, which is what makes the pair easy to confuse."
  }
}

variable "image_name" {
  type        = string
  description = <<-EOT
    The name of the image definition this version is published under. Required and force-new.

    **Pass `module.image.name`**, for the same destroy-ordering reason as `gallery_name`: a definition cannot
    be deleted while it still holds versions.

    **The definition must already exist**, and this module cannot see whether it does. It also cannot check
    that the definition's OS type, generation or security type match the source you are publishing — that
    mismatch surfaces here, at the version, as an API error that points at this resource rather than at the
    definition that actually constrains it.

    Dashes are legal in an image definition name, unlike in the gallery name above.
  EOT

  validation {
    condition     = length(trimspace(var.image_name)) > 0
    error_message = "image_name must not be empty."
  }

  validation {
    condition     = !startswith(var.image_name, "/subscriptions/")
    error_message = "image_name looks like a Resource ID, but this argument takes the image definition's NAME. Pass `module.image.name`, not `module.image.id`."
  }
}

variable "resource_group_name" {
  type        = string
  description = <<-EOT
    The resource group the **gallery** lives in. Required and force-new.

    An image version is a nested resource two levels down and has no resource group of its own. Pass
    `module.image.resource_group_name`.
  EOT

  validation {
    condition     = length(trimspace(var.resource_group_name)) > 0
    error_message = "resource_group_name must not be empty."
  }
}

variable "location" {
  type        = string
  description = <<-EOT
    The region the gallery exists in. Required and force-new.

    **This is not the replication list.** `location` is where the gallery resource lives; `target_region`
    decides where the image can actually be used. They are separate, and a region in one does not imply the
    other — including for customer-managed keys, whose encryption sets must match each **target** region rather
    than this one.

    It is conventional to include this region in `target_region` as well, since a gallery's own region is
    usually one you want to deploy into — but Azure does not require it.
  EOT

  validation {
    condition     = length(trimspace(var.location)) > 0
    error_message = "location must not be empty."
  }
}

variable "target_region" {
  type = list(object({
    name                        = string
    regional_replica_count      = number
    storage_account_type        = optional(string)
    exclude_from_latest_enabled = optional(bool)
    disk_encryption_set_id      = optional(string)
  }))
  description = <<-EOT
    Where this version is replicated to, and how many replicas per region. **Required, with at least one
    entry.**

    ```hcl
    target_region = [
      {
        name                   = "eastus"
        regional_replica_count = 3
        storage_account_type   = "Standard_ZRS" # zone-redundant, where available
      },
      {
        name                   = "westus2"
        regional_replica_count = 1
        disk_encryption_set_id = module.des.id # optional customer-managed key
      },
    ]
    ```

    **This is the field that decides both cost and reach.** Every replica is stored and billed whether or not
    a VM is ever created from it, so a version replicated to six regions with three replicas each is eighteen
    stored copies of the image. Replica count exists to support parallel deployment at scale, not redundancy —
    one replica per region is enough for ordinary use.

    **A region not listed here cannot build a VM from this version at all.** The failure looks like a
    missing image rather than a missing replica.

    **`storage_account_type` defaults to `Standard_LRS`.** `Standard_ZRS` gives zone-redundant storage of the
    replicas and is the more resilient choice **where the region supports it** — Azure rejects it elsewhere with
    *"ZRS storage account type is not supported in this region."* `Premium_LRS` speeds up VM creation from the
    image at higher cost.

    **`disk_encryption_set_id` is optional customer-managed encryption, and it is per region.** Replicas are
    encrypted at rest with platform-managed keys by default; supplying a set switches that region's replica to
    your own key.

    **Two locality rules, and they are different from each other.** The set must be in the **same
    subscription** as the gallery — Azure does not support a cross-subscription set at all — and, because
    encryption sets are *regional* resources, in the **same region as the target region it encrypts**. Microsoft
    states it plainly: *"Encryption key sets are regional resources, so each region requires a different
    encryption key set."* So a version replicated to three regions needs **three** sets, not one. Building a
    single set for everything is the mistake people actually make.

    **ALL-OR-NOTHING ACROSS REGIONS.** If any region uses a customer-managed key, every region must:
    *"A disk encryption set is required for disk ... in target region '<region_1>' since disk encryption set
    '...' is used for the corresponding disk in region '<region_2>'"*. This module rejects a partial rollout
    offline rather than letting the apply fail on it.

    **And it is irreversible.** Once an image is encrypted with your own key you cannot go back to
    platform-managed keys for that image — Microsoft lists this as a limitation. Combined with the field being
    force-new, customer-managed encryption is a create-time, one-way decision.

    **`disk_encryption_set_id` is force-new**, unlike the rest of this block. Adding or changing a key for a
    region replaces the whole version.

    **Not supported with a VHD blob source.** Azure supports gallery encryption only for VMs, disks,
    snapshots and managed images, so a `blob_uri` source cannot carry a disk encryption set. Rejected here too.

    **`exclude_from_latest_enabled` is the per-region twin of the top-level `exclude_from_latest`**, and the
    two have almost the same name for different scopes. See that variable.

    The rest of the block updates in place: adding a region, and changing a replica count or storage account
    type, are all in-place operations.
  EOT

  validation {
    condition     = length(var.target_region) > 0
    error_message = "target_region must contain at least one region — the provider requires it, and a version replicated nowhere cannot be used to build a VM anywhere."
  }

  validation {
    condition     = length(distinct([for r in var.target_region : lower(trimspace(r.name))])) == length(var.target_region)
    error_message = "target_region contains the same region twice. Azure treats the region list as a set, so a duplicate is either a copy-paste error or two entries whose replica counts and encryption settings silently conflict — merge them into one entry."
  }

  validation {
    condition     = alltrue([for r in var.target_region : length(trimspace(r.name)) > 0])
    error_message = "every target_region entry must have a non-empty name, e.g. \"eastus\"."
  }

  validation {
    condition     = alltrue([for r in var.target_region : r.regional_replica_count >= 1])
    error_message = "every target_region entry needs regional_replica_count of at least 1. Zero replicas in a region is not a way to exclude it — remove the entry instead."
  }

  # "Possible values are Standard_LRS, Premium_LRS and Standard_ZRS" — a closed set, stated closed, so it is
  # enforced as one.
  validation {
    condition = alltrue([
      for r in var.target_region :
      r.storage_account_type == null || contains(["Standard_LRS", "Premium_LRS", "Standard_ZRS"], coalesce(r.storage_account_type, "Standard_LRS"))
    ])
    error_message = "target_region storage_account_type must be one of: Standard_LRS, Premium_LRS, Standard_ZRS. The values are case-sensitive. Note that Standard_ZRS is not available in every region and Azure rejects it there with \"ZRS storage account type is not supported in this region\"."
  }

  # Anchored to the exact resource type with $, because a parent and a child Resource ID extend the same path
  # and an unanchored check accepts the wrong resource in either direction.
  validation {
    condition = alltrue([
      for r in var.target_region :
      r.disk_encryption_set_id == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft[.]Compute/diskEncryptionSets/[^/]+$", coalesce(r.disk_encryption_set_id, "")))
    ])
    error_message = "target_region disk_encryption_set_id must be a full disk encryption set Resource ID ending in /providers/Microsoft.Compute/diskEncryptionSets/<name>. Remember the two locality rules this module cannot check from here: the set must be in the SAME SUBSCRIPTION as the gallery, and — because encryption sets are regional resources — in the SAME REGION as the target region it encrypts. A version replicated to three regions needs three sets."
  }

  # Azure requires customer-managed encryption to be all-or-nothing across target regions: "A disk encryption
  # set is required for disk ... in target region '<region_1>' since disk encryption set '...' is used for the
  # corresponding disk in region '<region_2>'". Documented, so enforced — a partial rollout is an apply-time
  # failure, not a silent one, and catching it offline is strictly better.
  validation {
    condition = (
      length([for r in var.target_region : r if try(r.disk_encryption_set_id, null) != null]) == 0 ||
      length([for r in var.target_region : r if try(r.disk_encryption_set_id, null) != null]) == length(var.target_region)
    )
    error_message = "Some target_region entries have a disk_encryption_set_id and some do not. Azure requires customer-managed encryption to cover EVERY target region once it is used for any of them, and rejects the partial case at apply. Note that encryption sets are regional, so this means a SEPARATE set per region — supply one for every region, or none at all."
  }
}

variable "managed_image_id" {
  type        = string
  default     = null
  description = <<-EOT
    The Resource ID of a managed image or a VM to build this version from. Optional and force-new.

    **Exactly one of `managed_image_id`, `os_disk_snapshot_id` and `blob_uri` must be set** — the provider
    states it directly, and this module enforces it. Zero is as wrong as two.

    **Both a managed image and a VM are legal here.** Pointing at a VM captures it; pointing at a managed
    image publishes that image. Use `terraform-azurerm-image`'s `id` for the former case.

    **The source must match the image definition** this version is published under — its OS type,
    its Hyper-V generation, its architecture, and its security type. A `TrustedLaunchSupported` definition needs
    a Gen2 source with no VM Guest State. None of that is visible from here, so the mismatch fails at apply with
    an error naming this version rather than the definition that constrains it.

    **An encrypted source cannot be used to create a version in a different subscription.** Azure refuses
    it outright.

    **And an image version already encrypted with a customer-managed key cannot itself be the source for
    another image version.** Microsoft lists this as a limitation, so a chain of CMK-encrypted versions is not
    available — publish each from the original managed image or snapshot.
  EOT

  validation {
    condition     = var.managed_image_id == null || can(regex("^/subscriptions/", coalesce(var.managed_image_id, "")))
    error_message = "managed_image_id must be a full Resource ID beginning /subscriptions/."
  }

  # The likely mistake is cross-wiring the three source arguments. A snapshot or disk ID here belongs in
  # os_disk_snapshot_id, and that is detectable even though several resource types are legitimately accepted.
  validation {
    condition     = var.managed_image_id == null ? true : !can(regex("(?i)/providers/Microsoft[.]Compute/(snapshots|disks)/", var.managed_image_id))
    error_message = "managed_image_id points at a snapshot or a managed disk. That source belongs in os_disk_snapshot_id — managed_image_id takes a managed image or a virtual machine. Exactly one of the three source arguments may be set, so move the value rather than adding it."
  }
}

variable "os_disk_snapshot_id" {
  type        = string
  default     = null
  description = <<-EOT
    The Resource ID of an OS disk snapshot to build this version from. Optional and force-new.

    **Exactly one of the three source arguments must be set.**

    A snapshot or a managed disk is accepted. `terraform-azurerm-snapshot` produces the former.

    **Only the OS disk.** Data disks are not carried by this argument, so an image built from a snapshot is
    an OS image and nothing more.

    **A snapshot of an encrypted disk brings its encryption with it**, and Azure will not create a version
    in a different subscription from an encrypted source. Keep the snapshot, the gallery and any disk encryption
    set together.
  EOT

  validation {
    condition     = var.os_disk_snapshot_id == null || can(regex("^/subscriptions/", coalesce(var.os_disk_snapshot_id, "")))
    error_message = "os_disk_snapshot_id must be a full Resource ID beginning /subscriptions/."
  }

  validation {
    condition     = var.os_disk_snapshot_id == null ? true : !can(regex("(?i)/providers/Microsoft[.]Compute/(images|virtualMachines)/", var.os_disk_snapshot_id))
    error_message = "os_disk_snapshot_id points at a managed image or a virtual machine. That source belongs in managed_image_id — os_disk_snapshot_id takes a snapshot or a managed disk. Exactly one of the three source arguments may be set, so move the value rather than adding it."
  }
}

variable "blob_uri" {
  type        = string
  default     = null
  description = <<-EOT
    The URI of a page blob (a VHD) in a storage account to build this version from. Optional and force-new.

    **Exactly one of the three source arguments must be set**, and **`blob_uri` must be supplied together
    with `storage_account_id`** — the provider documents both rules, and this module enforces both. The pairing
    is unique to this route: the other two sources need no storage account at all.

    **The most fragile of the three routes.** A blob has no Azure-visible metadata about the OS, generation,
    or whether it was generalized, so nothing validates the VHD against the image definition until the API
    tries to use it. Prefer a managed image or a snapshot where you have the choice.

    For a Gen2, Trusted-Launch-capable definition the VHD must be a Gen2 OS disk VHD **without** VM Guest
    State, and it must have been generalized before upload.

    **Consider how the blob is reached.** This module does not accept a SAS token and should not: Azure reads
    the blob using the storage account identified by `storage_account_id`, so control access with RBAC on that
    account rather than by embedding credentials in a URI.
  EOT

  validation {
    condition     = var.blob_uri == null || can(regex("^https://", coalesce(var.blob_uri, "")))
    error_message = "blob_uri must be an https:// URI pointing at the page blob."
  }

  validation {
    condition     = var.blob_uri == null ? true : !strcontains(var.blob_uri, "?")
    error_message = "blob_uri appears to carry a query string, which usually means a SAS token has been appended. Do not embed a SAS token here — it would be stored in plaintext in Terraform state. Azure reads the blob through the account named by storage_account_id, so grant access with RBAC on that account instead."
  }

  # Azure supports gallery image encryption only "for VMs, disks, snapshots and managed images" — a page blob
  # is not in that list, so a blob source cannot carry a customer-managed key. Documented, so enforced. The
  # check lives here because it references var.blob_uri.
  validation {
    condition = var.blob_uri == null || length([
      for r in var.target_region : r if try(r.disk_encryption_set_id, null) != null
    ]) == 0
    error_message = "blob_uri is set and at least one target_region supplies a disk_encryption_set_id, but Azure supports gallery encryption only for VMs, disks, snapshots and managed images — not for a VHD blob source. To use a customer-managed key, publish from a managed image or a snapshot instead (managed_image_id or os_disk_snapshot_id)."
  }

  # The provider's exactly-one-of rule is carried here, on `blob_uri`, because a validation condition must
  # reference its own variable — and `blob_uri` is one of the three sources, so the check satisfies that
  # naturally. A cross-field rule has to be placed on one side of the fields it spans rather than gathered
  # somewhere neutral, which is why this message names arguments you may not have edited.
  validation {
    condition = 1 == length([
      for v in [var.managed_image_id, var.os_disk_snapshot_id, var.blob_uri] : v if v != null
    ])
    error_message = "Exactly one of managed_image_id, os_disk_snapshot_id and blob_uri must be set — the provider requires it, and zero is as wrong as two. An image version has one source: a managed image or VM, an OS disk snapshot or disk, or a VHD blob. (This check is carried by blob_uri, because a validation condition must reference its own variable and blob_uri is one of the three.)"
  }
}

variable "storage_account_id" {
  type        = string
  default     = null
  description = <<-EOT
    The Resource ID of the storage account holding the blob. Optional and force-new — **required exactly when
    `blob_uri` is set, and meaningless otherwise.**

    The provider states the pairing plainly: *"`blob_uri` and `storage_account_id` must be specified
    together"*. This module enforces it in both directions, so a `storage_account_id` supplied without a
    `blob_uri` is rejected rather than silently ignored.

    Pass `module.storage.id`, not the account name.
  EOT

  validation {
    condition     = var.storage_account_id == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft[.]Storage/storageAccounts/[^/]+$", coalesce(var.storage_account_id, "")))
    error_message = "storage_account_id must be a full storage account Resource ID ending in /providers/Microsoft.Storage/storageAccounts/<name>. The check is anchored to that exact type, because a container or blob ID extends the same path and would otherwise be accepted."
  }

  # The blob/storage-account pairing is carried here, because this condition references
  # var.storage_account_id and a validation must reference its own variable. Its partner rule — exactly one of
  # the three sources — is carried on `blob_uri` for the same reason.
  validation {
    condition     = (var.blob_uri == null) == (var.storage_account_id == null)
    error_message = "blob_uri and storage_account_id must be supplied together — the provider states this explicitly. Set both when building from a VHD blob, and neither when building from a managed image or a snapshot, which do not use a storage account."
  }
}

variable "exclude_from_latest" {
  type        = bool
  default     = false
  description = <<-EOT
    Whether this version is hidden from the `latest` selector. Defaults to `false`, matching the provider, and
    **updates in place**.

    **There are TWO exclude-from-latest settings on this resource and they are not the same.** This one is
    version-wide; `target_region[*].exclude_from_latest_enabled` is per region. Almost the same name, different
    scope, and the per-region one is the more surprising of the two.

    **This is the safe way to retire a version** without deleting it: consumers pinned to the exact version
    keep working, and anything resolving `latest` moves on. Deleting a version breaks the pinned consumers
    instead.

    In the v4.x provider line, `latest` does **not** return versions with this set. That changed from v3.x,
    where it could.

    Also the right switch for publishing a version for validation before releasing it: create it excluded,
    test against the pinned version, then set this `false`. It is an in-place change, so promotion is cheap.
  EOT
}

variable "end_of_life_date" {
  type        = string
  default     = null
  description = <<-EOT
    An RFC3339 end-of-life date for this version, e.g. `2027-01-01T00:00:00Z`. Optional.

    SETTING IT AND CHANGING IT UPDATE IN PLACE. **CLEARING IT DESTROYS AND REPUBLISHES THE VERSION**, and
    an earlier version of this description said only "updates in place". The provider carries a
    `ForceNewIfChange` whose predicate is *old non-empty AND new empty*, so deleting this one line from a
    working configuration is a replacement.

    ON A VERSION THAT REPLACEMENT SUCCEEDS, WHICH IS THE EXPENSIVE OUTCOME RATHER THAN THE SAFE ONE. The
    version is destroyed and republished, so it is RE-REPLICATED to every region in `target_region` -
    hours of work and the storage bill that goes with it - and any deployment pinned to this exact
    version fails for as long as it is absent. The definition-scoped sibling behaves differently again:
    there the replacement is refused outright, because a definition holding versions cannot be deleted.

    **TO STOP ADVERTISING A DATE, MOVE IT FAR INTO THE FUTURE RATHER THAN REMOVING THE ARGUMENT.**

    **ADVISORY ONLY.** Microsoft states that end-of-life dates are informational and that VMs can still be
    created from versions past the date. Nothing warns and nothing fails.

    **So pair it with `exclude_from_latest = true` if you actually want a version to stop being used**, and
    with Azure Policy if you need deployment from it denied. The date on its own changes no behaviour at all.
  EOT

  validation {
    condition     = var.end_of_life_date == null || can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}", coalesce(var.end_of_life_date, "")))
    error_message = "end_of_life_date must start with an RFC3339 date, e.g. \"2027-01-01T00:00:00Z\" or \"2027-01-01\". Azure reports a malformed value as \"Cannot convert value to type System.DateTime\"."
  }
}

variable "replication_mode" {
  type        = string
  default     = "Full"
  description = <<-EOT
    How replication is performed: `Full` or `Shallow`. Defaults to `Full`, matching the provider. Force-new.

    **`Full` actually copies the image into each target region**, which is what makes VM creation fast and
    scalable there.

    **`Shallow` skips the copy.** It publishes quickly and is intended for testing an image before committing
    to replication — but a shallow-replicated version is not suitable for creating VMs at scale, because there
    is no regional copy to serve them.

    **Force-new, so `Shallow` is not a stage you can promote out of.** Moving a version from `Shallow` to
    `Full` replaces it. If a version is meant for production, publish it `Full` the first time; if it is a test
    build, give it its own version number and let it be replaced.
  EOT

  validation {
    condition     = contains(["Full", "Shallow"], var.replication_mode)
    error_message = "replication_mode must be \"Full\" or \"Shallow\" (case-sensitive). Note that Shallow does not actually copy the image into target regions, so it is unsuitable for creating VMs at scale — and it is force-new, so it cannot be promoted to Full in place."
  }
}

variable "deletion_of_replicated_locations_enabled" {
  type        = bool
  default     = false
  description = <<-EOT
    Whether replicas may be deleted from the regions this version was replicated to. Defaults to `false`,
    matching the provider. **Force-new.**

    Azure calls this a *safety profile*, and `false` is the safe setting: it prevents a region's replicas
    being removed, which protects against a `target_region` list edited by accident taking an image out of
    service in a region that is still deploying from it.

    **But it is force-new, which makes it a genuine trap.** With `false`, removing a region from
    `target_region` fails — and you cannot flip this to `true` to fix that, because changing it replaces the
    version. So if a version's replication list may ever need to shrink, it has to be set `true` **at
    creation**.

    **Which way to go depends on the version's lifetime.** For a long-lived production version where
    replication is stable, leave it `false`. For versions produced by a pipeline that tunes replication as
    demand changes, set it `true` from the start and accept that a region can be removed.

    `can_remove_replica_regions` is emitted so this choice is visible in a review rather than discovered when
    a region removal fails.
  EOT
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = <<-EOT
    Tags to assign to the image version. Updates in place.

    Tags do not flow between the three levels of this family — gallery, definition and version each carry
    their own. A version is the level a build identifier belongs on, since it is the level that corresponds to
    a build.

    Tagging a version with its source commit or pipeline run is the cheapest traceability you can add here:
    the source ID is force-new and preserved, but nothing else records *why* this version exists.
  EOT
}

variable "timeouts" {
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default     = null
  description = <<-EOT
    Operation timeouts. All four operations exist on this resource.

    **Object-type conversion silently discards unknown keys**, so a misspelled key is dropped with no error.

    **`create` is the one that matters here, and the default may genuinely be too short.** Creating a version
    copies the image into every target region before the resource is considered created — Microsoft's own
    guidance is that this "can take a while". A version replicated to several regions with several replicas each
    is the slowest operation in this family by a wide margin.
  EOT
}
