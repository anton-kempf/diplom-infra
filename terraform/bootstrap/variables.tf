variable "cloud_id" {
  description = "Идентификатор облака Yandex Cloud."
  type        = string

  validation {
    condition     = length(trimspace(var.cloud_id)) > 0
    error_message = "cloud_id не может быть пустым."
  }
}

variable "folder_id" {
  description = "Идентификатор каталога, в котором будет развёрнут дипломный стенд."
  type        = string

  validation {
    condition     = length(trimspace(var.folder_id)) > 0
    error_message = "folder_id не может быть пустым."
  }
}

variable "default_zone" {
  description = "Зона по умолчанию для провайдера. Bootstrap не создаёт зональные ресурсы."
  type        = string
  default     = "ru-central1-d"

  validation {
    condition     = contains(["ru-central1-a", "ru-central1-b", "ru-central1-d"], var.default_zone)
    error_message = "default_zone должна быть ru-central1-a, ru-central1-b или ru-central1-d."
  }
}

variable "project_name" {
  description = "Короткий префикс имён ресурсов."
  type        = string
  default     = "diplom"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,31}[a-z0-9]$", var.project_name))
    error_message = "project_name должен содержать 3-33 строчных латинских символа, цифры или дефисы."
  }
}

variable "state_bucket_name" {
  description = "Глобально уникальное имя бакета Object Storage для основного terraform state."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket_name))
    error_message = "state_bucket_name должен быть допустимым DNS-именем длиной 3-63 символа."
  }
}

variable "state_bucket_max_size_bytes" {
  description = "Лимит размера бакета состояния в байтах."
  type        = number
  default     = 1073741824

  validation {
    condition     = var.state_bucket_max_size_bytes >= 1048576
    error_message = "Лимит бакета должен быть не меньше 1 MiB."
  }
}
