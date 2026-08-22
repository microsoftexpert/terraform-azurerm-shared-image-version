# An Azure Compute Gallery image version — the resource that actually holds a usable image and replicates it
# to the regions that may deploy from it.
#
# Standalone, per this module suite's single-primary-resource convention. This is the level a build produces:
# the gallery and the image definition above it are created once and left alone, while versions arrive on every
# image build, so binding them together would put immutable parent resources in a plan on every release.
#
# THE SOURCE IS EXACTLY ONE OF THREE, and the provider says so: blob_uri, managed_image_id or
# os_disk_snapshot_id. blob_uri additionally requires storage_account_id. Both rules are enforced in
# variables.tf, which is why this file can reference all three unconditionally.
#
# WHAT IS MUTABLE HERE IS UNUSUAL FOR THIS FAMILY. target_region can gain regions and change replica counts
# and storage account types in place, and exclude_from_latest, end_of_life_date and tags all update in place.
# The source arguments, replication_mode, deletion_of_replicated_locations_enabled and each region's
# disk_encryption_set_id are force-new.
#
# AND THE PARENTS MUST BE REFERENCED BY ATTRIBUTE. Azure will not delete an image definition that still has
# versions, nor a gallery that still has definitions, so `gallery_name = module.image.gallery_name` and
# `image_name = module.image.name` are what give Terraform the destroy order. String literals leave no edge.
resource "azurerm_shared_image_version" "this" {
  name                = var.name
  gallery_name        = var.gallery_name
  image_name          = var.image_name
  resource_group_name = var.resource_group_name
  location            = var.location

  # Exactly one of these three is non-null; variables.tf rejects zero and rejects two.
  managed_image_id    = var.managed_image_id
  os_disk_snapshot_id = var.os_disk_snapshot_id
  blob_uri            = var.blob_uri

  # Required with blob_uri and forbidden without it — enforced in variables.tf, in both directions.
  storage_account_id = var.storage_account_id

  # Force-new. Shallow does not actually copy the image into target regions, so it cannot be promoted to Full.
  replication_mode = var.replication_mode

  # Azure's "safety profile". Force-new, so a version that may ever need a region removed must be created with
  # this set to true — it cannot be turned on later.
  deletion_of_replicated_locations_enabled = var.deletion_of_replicated_locations_enabled

  # Updates in place. Note this is the VERSION-WIDE exclusion; each target_region has its own, separate,
  # confusingly-similar exclude_from_latest_enabled.
  exclude_from_latest = var.exclude_from_latest
  end_of_life_date    = var.end_of_life_date

  tags = var.tags

  # At least one region, and this is what decides both cost and reach: every replica is stored and billed
  # whether or not a VM is ever built from it, and a region absent from this list cannot deploy the image.
  dynamic "target_region" {
    for_each = { for r in var.target_region : lower(trimspace(r.name)) => r }

    content {
      name                   = target_region.value.name
      regional_replica_count = target_region.value.regional_replica_count

      # Standard_LRS by default in Azure. Standard_ZRS is more resilient where the region supports it.
      storage_account_type        = try(target_region.value.storage_account_type, null)
      exclude_from_latest_enabled = try(target_region.value.exclude_from_latest_enabled, null)

      # Optional customer-managed key, per region and force-new. Must be in the same subscription and region as
      # the gallery, which this module cannot verify.
      disk_encryption_set_id = try(target_region.value.disk_encryption_set_id, null)
    }
  }

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}
