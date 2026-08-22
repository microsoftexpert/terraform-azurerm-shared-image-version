output "id" {
  value       = azurerm_shared_image_version.this.id
  description = "The image version's Resource ID, ending `/galleries/<gallery>/images/<definition>/versions/<version>`. This is what a VM's `source_image_id` should point at in production — pinning a version is reproducible, where pointing at the definition's `id` floats to `latest`."
}

output "name" {
  value       = azurerm_shared_image_version.this.name
  description = "The version number. Force-new. `latest` resolves by highest major, then minor, then patch — not by publication time — so `1.9.0` published after `1.10.0` is not the latest."
}

output "gallery_name" {
  value       = azurerm_shared_image_version.this.gallery_name
  description = "The gallery. Force-new."
}

output "image_name" {
  value       = azurerm_shared_image_version.this.image_name
  description = "The image definition this version was published under. Force-new. The definition constrains this version's OS type, generation, architecture and security type, and a mismatch fails here rather than there."
}

output "resource_group_name" {
  value       = azurerm_shared_image_version.this.resource_group_name
  description = "The gallery's resource group. Force-new. An image version has no resource group of its own."
}

output "location" {
  value       = azurerm_shared_image_version.this.location
  description = "The gallery's region. Force-new. Not the replication list — see `replica_regions`."
}

output "source_kind" {
  value = (
    azurerm_shared_image_version.this.managed_image_id != null ? "managed_image_or_vm" :
    azurerm_shared_image_version.this.os_disk_snapshot_id != null ? "os_disk_snapshot" :
    azurerm_shared_image_version.this.blob_uri != null ? "vhd_blob" :
    "unknown"
  )
  description = "Which of the three mutually exclusive sources built this version: `managed_image_or_vm`, `os_disk_snapshot` or `vhd_blob`. Emitted because the three source arguments are separate fields of which two are always null, and \"where did this image come from\" is a question a review asks directly."
}

output "source_id" {
  value = coalesce(
    azurerm_shared_image_version.this.managed_image_id,
    azurerm_shared_image_version.this.os_disk_snapshot_id,
    azurerm_shared_image_version.this.blob_uri,
  )
  description = "The single source this version was built from, whichever of the three it was. Force-new, so it is a permanent record of provenance — which is the main thing this resource records about how the image came to exist."
}

output "replica_regions" {
  value       = sort([for r in azurerm_shared_image_version.this.target_region : lower(r.name)])
  description = "The regions this version is replicated to, sorted. A region absent from this list cannot build a VM from this version at all, and the failure reads as a missing image rather than a missing replica."
}

output "total_replica_count" {
  value       = sum([for r in azurerm_shared_image_version.this.target_region : r.regional_replica_count])
  description = "The total number of stored replicas across all regions. Read this as a bill: every replica is stored and charged whether or not a VM is ever created from it, so this number — not the region count — is what a version costs to keep."
}

output "replica_counts_by_region" {
  value       = { for r in azurerm_shared_image_version.this.target_region : lower(r.name) => r.regional_replica_count }
  description = "Replica count per region. Replica count exists to support parallel deployment at scale rather than redundancy, so a count above one in a region that deploys occasionally is usually cost with no benefit."
}

output "storage_account_types_by_region" {
  value       = { for r in azurerm_shared_image_version.this.target_region : lower(r.name) => r.storage_account_type }
  description = "The replica storage type per region. `Standard_LRS` is Azure's default; `Standard_ZRS` is zone-redundant where the region supports it; `Premium_LRS` speeds VM creation at higher cost."
}

output "zone_redundant_regions" {
  value       = sort([for r in azurerm_shared_image_version.this.target_region : lower(r.name) if r.storage_account_type == "Standard_ZRS"])
  description = "Regions whose replicas are zone-redundant. An empty list means every replica is locally redundant, which is Azure's default rather than a decision anyone made — worth a look if the image is one a region cannot afford to lose."
}

output "regions_with_customer_managed_key" {
  value       = sort([for r in azurerm_shared_image_version.this.target_region : lower(r.name) if try(r.disk_encryption_set_id, null) != null])
  description = "Regions whose replicas are encrypted with a customer-managed key. Replicas are always encrypted at rest; this reports where your own key is used instead of the platform's."
}

output "regions_without_customer_managed_key" {
  value       = sort([for r in azurerm_shared_image_version.this.target_region : lower(r.name) if try(r.disk_encryption_set_id, null) == null])
  description = " The complement, emitted so the encryption posture is legible per region rather than as a single boolean. Because encryption sets are regional, each region needs its own — so this list should be either every region (platform-managed keys throughout) or empty (customer-managed throughout). A mixed result is rejected by this module offline and by Azure at apply, since Azure requires customer-managed encryption to cover every target region once it is used for any."
}

output "uses_customer_managed_key" {
  value       = length([for r in azurerm_shared_image_version.this.target_region : r if try(r.disk_encryption_set_id, null) != null]) > 0
  description = "Whether this version uses customer-managed keys. Because the all-or-nothing rule is enforced, `true` means EVERY target region is customer-key encrypted, each by its own regional set — the flag is not hiding a partial rollout. It is also a one-way decision: an image encrypted with your own key cannot be moved back to platform-managed keys."
}

output "is_excluded_from_latest" {
  value       = azurerm_shared_image_version.this.exclude_from_latest
  description = "Whether this version is hidden from the version-wide `latest` selector. `true` is the safe way to retire a version: consumers pinned to it keep working, while anything resolving `latest` moves on. It updates in place, so promoting a validated version is cheap."
}

output "regions_excluded_from_latest" {
  value       = sort([for r in azurerm_shared_image_version.this.target_region : lower(r.name) if coalesce(try(r.exclude_from_latest_enabled, false), false)])
  description = " Regions where this version is excluded from `latest` by the SEPARATE per-region setting. There are two exclude-from-latest fields on this resource with nearly the same name and different scopes; this output exists so the per-region one is not mistaken for the version-wide `is_excluded_from_latest`."
}

output "replication_mode" {
  value       = azurerm_shared_image_version.this.replication_mode
  description = "`Full` or `Shallow`. Force-new. `Shallow` does not copy the image into target regions, so it is unsuitable for creating VMs at scale — and because the field is force-new, a shallow version cannot be promoted to `Full` in place."
}

output "is_fully_replicated" {
  value       = azurerm_shared_image_version.this.replication_mode == "Full"
  description = "Derived, and stated positively: `true` means the image really is copied into each target region and can serve VM creation at scale. `false` means `Shallow`, which publishes fast and is intended for testing."
}

output "can_remove_replica_regions" {
  value       = azurerm_shared_image_version.this.deletion_of_replicated_locations_enabled
  description = "Derived from Azure's safety profile, and worth reading before editing `target_region`: `false` means a region cannot be removed from the replication list. Since the underlying field is force-new, `false` cannot be corrected in place — a version whose replication may ever need to shrink must be created with it `true`."
}

output "replicas_are_billed_whether_used" {
  value       = true
  description = "Always true, and emitted because the cost is invisible in every other signal: each of the replicas counted by `total_replica_count` is stored and charged whether or not a single VM is ever created from it. Nothing in a plan, an output or a state file distinguishes a version serving thousands of deployments from one nobody has used since it was published."
}

output "end_of_life_date_is_advisory_only" {
  value       = true
  description = "Always true. Microsoft states that end-of-life dates are informational and that VMs can still be created from versions past the date — no warning, no failure. Emitted because the failure mode is a retired image quietly staying in service; if it must actually stop being used, set `exclude_from_latest` and enforce with Azure Policy."
}

output "clearing_the_end_of_life_date_forces_replacement" {
  value       = true
  description = <<-EOT
    Constant true, and it is one-directional force-new - a class of trap that no
    marker in the provider schema records.

    The `ForceNewIfChange` on `end_of_life_date` fires when the old value is
    non-empty and the new value is empty. SETTING the date updates in place,
    CHANGING it updates in place, and CLEARING it - removing the argument -
    destroys and republishes this version.

    ON A VERSION THAT REPLACEMENT SUCCEEDS, AND THAT IS THE EXPENSIVE CASE. The
    version is re-replicated to every region in `target_region`, which takes
    hours and is billed accordingly, and any deployment pinned to this exact
    version fails while it is absent. Deployments that follow `latest` move to
    whatever else is current, which may not be what you intended either.

    The definition-scoped sibling
    (`terraform-azurerm-shared-image`) carries the same predicate with a
    different outcome: there the replacement is REFUSED, because an image
    definition that still holds versions cannot be deleted at all.

    TO STOP ADVERTISING A DATE, MOVE IT FAR INTO THE FUTURE INSTEAD OF REMOVING
    THE ARGUMENT. That is an in-place update and carries none of this.
  EOT
}
