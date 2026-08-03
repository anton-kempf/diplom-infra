locals {
  workers = {
    worker-1 = {
      zone       = "ru-central1-a"
      subnet_key = "a"
    }
    worker-2 = {
      zone       = "ru-central1-b"
      subnet_key = "b"
    }
  }

  ssh_metadata = {
    "ssh-keys"           = "${var.ssh_user}:${trimspace(var.ssh_public_key)}"
    "serial-port-enable" = "0"
  }
}

resource "yandex_vpc_address" "control_plane" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-control-plane-public-ip"
  description = "Stable public IPv4 for SSH, Kubernetes API and certificate SAN"
  labels      = merge(local.common_labels, { role = "control-plane" })

  external_ipv4_address {
    zone_id = "ru-central1-d"
  }
}

data "yandex_compute_image" "node_os" {
  family = var.image_family
}

resource "yandex_compute_instance" "control_plane" {
  folder_id                 = var.folder_id
  name                      = "${var.project_name}-control-plane"
  hostname                  = "${var.project_name}-control-plane"
  description               = "Regular control-plane node and SSH jump host"
  zone                      = "ru-central1-d"
  platform_id               = var.platform_id
  allow_stopping_for_update = true
  labels                    = merge(local.common_labels, { role = "control-plane" })

  resources {
    cores         = var.control_plane_resources.cores
    memory        = var.control_plane_resources.memory
    core_fraction = var.control_plane_resources.core_fraction
  }

  scheduling_policy {
    preemptible = false
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      image_id = data.yandex_compute_image.node_os.id
      size     = var.control_plane_resources.disk_size
      type     = var.control_plane_resources.disk_type
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.cluster["d"].id
    nat                = true
    nat_ip_address     = yandex_vpc_address.control_plane.external_ipv4_address[0].address
    ipv4               = true
    security_group_ids = [yandex_vpc_security_group.control_plane.id]
  }

  metadata = local.ssh_metadata

  lifecycle {
    # A newer image in the family must not replace an existing cluster node.
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}

resource "yandex_compute_instance" "worker" {
  for_each = local.workers

  folder_id                 = var.folder_id
  name                      = "${var.project_name}-${each.key}"
  hostname                  = "${var.project_name}-${each.key}"
  description               = "Private preemptible Kubernetes ${each.key}"
  zone                      = each.value.zone
  platform_id               = var.platform_id
  allow_stopping_for_update = true
  labels                    = merge(local.common_labels, { role = "worker" })

  resources {
    cores         = var.worker_resources.cores
    memory        = var.worker_resources.memory
    core_fraction = var.worker_resources.core_fraction
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      image_id = data.yandex_compute_image.node_os.id
      size     = var.worker_resources.disk_size
      type     = var.worker_resources.disk_type
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.cluster[each.value.subnet_key].id
    nat                = false
    ipv4               = true
    security_group_ids = [yandex_vpc_security_group.worker.id]
  }

  metadata = local.ssh_metadata

  lifecycle {
    # OS upgrades are performed deliberately, not by an unrelated CI run.
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}
