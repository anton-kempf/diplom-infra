variable "cloud_id" {
  description = "Идентификатор облака Yandex Cloud."
  type        = string

  validation {
    condition     = length(trimspace(var.cloud_id)) > 0
    error_message = "cloud_id не может быть пустым."
  }
}

variable "folder_id" {
  description = "Идентификатор каталога Yandex Cloud."
  type        = string

  validation {
    condition     = length(trimspace(var.folder_id)) > 0
    error_message = "folder_id не может быть пустым."
  }
}

variable "project_name" {
  description = "Короткий префикс имён всех ресурсов."
  type        = string
  default     = "diplom"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,31}[a-z0-9]$", var.project_name))
    error_message = "project_name должен содержать 3-33 строчных латинских символа, цифры или дефисы."
  }
}

variable "admin_cidrs" {
  description = "IPv4 CIDR администратора: SSH к control plane и доступ к Kubernetes API."
  type        = list(string)

  validation {
    condition = length(var.admin_cidrs) > 0 && alltrue([
      for cidr in var.admin_cidrs : can(cidrhost(cidr, 0))
    ])
    error_message = "admin_cidrs должен содержать хотя бы один корректный CIDR."
  }
}

variable "ci_cidrs" {
  description = "Дополнительные IPv4 CIDR CI только для Kubernetes API; SSH остаётся доступен лишь admin_cidrs."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for cidr in var.ci_cidrs : can(cidrhost(cidr, 0))
    ])
    error_message = "Каждый элемент ci_cidrs должен быть корректным CIDR."
  }
}

variable "ssh_user" {
  description = "Linux-пользователь для cloud-init и Ansible."
  type        = string
  default     = "ubuntu"

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,30}$", var.ssh_user))
    error_message = "ssh_user имеет недопустимый формат."
  }
}

variable "ssh_public_key" {
  description = "Открытый SSH-ключ, который будет записан в metadata всех ВМ."
  type        = string

  validation {
    condition     = can(regex("^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp(256|384|521)) ", trimspace(var.ssh_public_key)))
    error_message = "ssh_public_key должен быть открытым ключом OpenSSH."
  }
}

variable "subnet_cidrs" {
  description = "CIDR трёх подсетей в зонах a, b и d."
  type = object({
    a = string
    b = string
    d = string
  })
  default = {
    a = "10.10.1.0/24"
    b = "10.10.2.0/24"
    d = "10.10.3.0/24"
  }

  validation {
    condition = length(distinct(values(var.subnet_cidrs))) == 3 && alltrue([
      for cidr in values(var.subnet_cidrs) : can(cidrhost(cidr, 0))
    ])
    error_message = "Подсети должны иметь три различных корректных CIDR."
  }
}

variable "platform_id" {
  description = "Платформа Compute Cloud для всех узлов."
  type        = string
  default     = "standard-v3"
}

variable "image_family" {
  description = "Семейство публичного Linux-образа для узлов Kubernetes."
  type        = string
  default     = "ubuntu-2204-lts"
}

variable "control_plane_resources" {
  description = "Ресурсы обычной (непрерываемой) ВМ control plane."
  type = object({
    cores         = number
    memory        = number
    core_fraction = number
    disk_size     = number
    disk_type     = string
  })
  default = {
    cores         = 2
    memory        = 4
    core_fraction = 20
    disk_size     = 30
    disk_type     = "network-hdd"
  }

  validation {
    condition = (
      var.control_plane_resources.cores >= 2 &&
      var.control_plane_resources.memory >= 4 &&
      contains([20, 50, 100], var.control_plane_resources.core_fraction) &&
      var.control_plane_resources.disk_size >= 20 &&
      contains(["network-hdd", "network-ssd"], var.control_plane_resources.disk_type)
    )
    error_message = "Control plane: минимум 2 vCPU, 4 GB RAM, диск от 20 GB; core_fraction 20/50/100."
  }
}

variable "worker_resources" {
  description = "Ресурсы каждой из двух прерываемых ВМ worker."
  type = object({
    cores         = number
    memory        = number
    core_fraction = number
    disk_size     = number
    disk_type     = string
  })
  default = {
    cores         = 2
    memory        = 4
    core_fraction = 20
    disk_size     = 30
    disk_type     = "network-hdd"
  }

  validation {
    condition = (
      var.worker_resources.cores >= 2 &&
      var.worker_resources.memory >= 4 &&
      contains([20, 50, 100], var.worker_resources.core_fraction) &&
      var.worker_resources.disk_size >= 20 &&
      contains(["network-hdd", "network-ssd"], var.worker_resources.disk_type)
    )
    error_message = "Worker: минимум 2 vCPU, 4 GB RAM, диск от 20 GB; core_fraction 20/50/100."
  }
}

variable "registry_writer_service_account_id" {
  description = "ID созданного bootstrap-аккаунта, которому разрешена отправка образов в registry."
  type        = string

  validation {
    condition     = length(trimspace(var.registry_writer_service_account_id)) > 0
    error_message = "registry_writer_service_account_id не может быть пустым."
  }
}

variable "container_registry_name" {
  description = "Имя Container Registry; null формирует имя из project_name."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = (
      var.container_registry_name == null ||
      can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.container_registry_name))
    )
    error_message = "container_registry_name должен быть допустимым именем Yandex Cloud."
  }
}

variable "app_subdomain" {
  description = "Первая метка hostname приложения в sslip.io."
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]$|^[a-z]$", var.app_subdomain))
    error_message = "app_subdomain должен быть корректной DNS-меткой."
  }
}

variable "grafana_subdomain" {
  description = "Первая метка hostname Grafana в sslip.io."
  type        = string
  default     = "grafana"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]$|^[a-z]$", var.grafana_subdomain))
    error_message = "grafana_subdomain должен быть корректной DNS-меткой."
  }
}

variable "deletion_protection" {
  description = "Защита NLB от удаления. Для учебного стенда по умолчанию выключена."
  type        = bool
  default     = false
}
