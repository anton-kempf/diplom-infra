resource "yandex_container_registry" "application" {
  folder_id = var.folder_id
  name      = coalesce(var.container_registry_name, "${var.project_name}-registry")
  labels    = local.common_labels
}

resource "yandex_container_registry_iam_binding" "anonymous_puller" {
  registry_id = yandex_container_registry.application.id
  role        = "container-registry.images.puller"
  members = [
    "system:allUsers",
  ]
}

resource "yandex_container_registry_iam_binding" "ci_writer" {
  registry_id = yandex_container_registry.application.id
  role        = "container-registry.images.pusher"
  members = [
    "serviceAccount:${var.registry_writer_service_account_id}",
  ]
}
