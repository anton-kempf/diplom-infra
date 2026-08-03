output "terraform_service_account_id" {
  description = "ID сервисного аккаунта, под которым работает основной Terraform."
  value       = yandex_iam_service_account.terraform.id
}

output "terraform_service_account_key_json" {
  description = "Готовое содержимое key.json для YC_SERVICE_ACCOUNT_KEY_FILE/GitHub secret."
  value = jsonencode({
    id                 = yandex_iam_service_account_key.terraform.id
    service_account_id = yandex_iam_service_account.terraform.id
    created_at         = yandex_iam_service_account_key.terraform.created_at
    key_algorithm      = yandex_iam_service_account_key.terraform.key_algorithm
    public_key         = yandex_iam_service_account_key.terraform.public_key
    private_key        = yandex_iam_service_account_key.terraform.private_key
  })
  sensitive = true
}

output "backend_credentials" {
  description = "Статические S3-реквизиты удалённого backend."
  value = {
    bucket     = yandex_storage_bucket.terraform_state.bucket
    access_key = yandex_iam_service_account_static_access_key.terraform_state.access_key
    secret_key = yandex_iam_service_account_static_access_key.terraform_state.secret_key
    endpoint   = "https://storage.yandexcloud.net"
    region     = "ru-central1"
  }
  sensitive = true
}

output "state_bucket_name" {
  description = "Имя бакета с состоянием основной инфраструктуры."
  value       = yandex_storage_bucket.terraform_state.bucket
}

output "registry_writer_service_account_id" {
  description = "ID CI-аккаунта; передаётся в infrastructure и получает роль только на registry."
  value       = yandex_iam_service_account.registry_writer.id
}

output "registry_writer_key_json" {
  description = "Готовое содержимое JSON-ключа для docker login в CI приложения."
  value = jsonencode({
    id                 = yandex_iam_service_account_key.registry_writer.id
    service_account_id = yandex_iam_service_account.registry_writer.id
    created_at         = yandex_iam_service_account_key.registry_writer.created_at
    key_algorithm      = yandex_iam_service_account_key.registry_writer.key_algorithm
    public_key         = yandex_iam_service_account_key.registry_writer.public_key
    private_key        = yandex_iam_service_account_key.registry_writer.private_key
  })
  sensitive = true
}
