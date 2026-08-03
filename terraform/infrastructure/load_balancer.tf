resource "yandex_lb_target_group" "ingress" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-ingress-targets"
  description = "Private Kubernetes workers running ingress-nginx"
  region_id   = "ru-central1"
  labels      = local.common_labels

  dynamic "target" {
    for_each = yandex_compute_instance.worker

    content {
      subnet_id = target.value.network_interface[0].subnet_id
      address   = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_lb_network_load_balancer" "ingress" {
  folder_id           = var.folder_id
  name                = "${var.project_name}-ingress-nlb"
  description         = "Public HTTP entry point for ingress-nginx"
  deletion_protection = var.deletion_protection
  labels              = local.common_labels

  listener {
    name        = "http"
    port        = 80
    target_port = local.ingress_node_port
    protocol    = "tcp"

    external_address_spec {
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.ingress.id

    healthcheck {
      name                = "ingress-node-port"
      interval            = 5
      timeout             = 2
      healthy_threshold   = 2
      unhealthy_threshold = 2

      tcp_options {
        port = local.ingress_node_port
      }
    }
  }
}
