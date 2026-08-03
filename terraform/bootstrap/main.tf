locals {
  # Роли подобраны по сервисам, без примитивной роли editor/admin на весь каталог.
  terraform_folder_roles = toset([
    "compute.editor",
    "vpc.privateAdmin",
    "vpc.publicAdmin",
    "vpc.user",
    "vpc.securityGroups.admin",
    "vpc.securityGroups.user",
    "vpc.gateways.editor",
    "vpc.gateways.user",
    "load-balancer.admin",
    "container-registry.admin",
  ])

  common_labels = {
    project    = var.project_name
    managed_by = "terraform"
    component  = "bootstrap"
  }
}

resource "yandex_iam_service_account" "terraform" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-terraform"
  description = "Terraform automation for the diploma infrastructure"
  labels      = local.common_labels
}

resource "yandex_resourcemanager_folder_iam_member" "terraform" {
  for_each = local.terraform_folder_roles

  folder_id = var.folder_id
  role      = each.value
  member    = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

resource "yandex_iam_service_account_key" "terraform" {
  service_account_id = yandex_iam_service_account.terraform.id
  description        = "Authorized key for Terraform and GitHub Actions"
  key_algorithm      = "RSA_2048"
}

resource "yandex_iam_service_account_static_access_key" "terraform_state" {
  service_account_id = yandex_iam_service_account.terraform.id
  description        = "S3 key used only by the Terraform state backend"
}

resource "yandex_iam_service_account" "registry_writer" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-registry-writer"
  description = "CI service account that may push images to the diploma registry"
  labels      = local.common_labels
}

resource "yandex_iam_service_account_key" "registry_writer" {
  service_account_id = yandex_iam_service_account.registry_writer.id
  description        = "Authorized key used by application CI to push images"
  key_algorithm      = "RSA_2048"
}

resource "yandex_storage_bucket" "terraform_state" {
  folder_id     = var.folder_id
  bucket        = var.state_bucket_name
  force_destroy = false
  max_size      = var.state_bucket_max_size_bytes

  anonymous_access_flags {
    read        = false
    list        = false
    config_read = false
  }

  versioning {
    enabled = true
  }

  tags = local.common_labels

  lifecycle {
    prevent_destroy = true
  }
}

resource "yandex_storage_bucket_iam_binding" "terraform_state" {
  bucket = yandex_storage_bucket.terraform_state.bucket
  role   = "storage.editor"
  members = [
    "serviceAccount:${yandex_iam_service_account.terraform.id}",
  ]
}
