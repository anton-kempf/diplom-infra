locals {
  ingress_public_ip = one([
    for listener in yandex_lb_network_load_balancer.ingress.listener :
    one(listener.external_address_spec).address if listener.name == "http"
  ])
}

output "control_plane_public_ip" {
  description = "Публичный IPv4 control plane / SSH jump host."
  value       = yandex_compute_instance.control_plane.network_interface[0].nat_ip_address
}

output "control_plane_private_ip" {
  description = "Внутренний IPv4 control plane."
  value       = yandex_compute_instance.control_plane.network_interface[0].ip_address
}

output "worker_private_ips" {
  description = "Внутренние IPv4 worker-узлов; публичных адресов у них нет."
  value = {
    for name, instance in yandex_compute_instance.worker :
    name => instance.network_interface[0].ip_address
  }
}

output "worker_zones" {
  description = "Зоны worker-узлов."
  value = {
    for name, instance in yandex_compute_instance.worker :
    name => instance.zone
  }
}

output "ansible_inventory" {
  description = "Структурированные данные для генератора Ansible inventory."
  value = {
    ssh_user = var.ssh_user
    control_plane = {
      name         = yandex_compute_instance.control_plane.hostname
      ansible_host = yandex_compute_instance.control_plane.network_interface[0].nat_ip_address
      private_ip   = yandex_compute_instance.control_plane.network_interface[0].ip_address
      zone         = yandex_compute_instance.control_plane.zone
    }
    workers = {
      for name, instance in yandex_compute_instance.worker :
      name => {
        name         = instance.hostname
        ansible_host = instance.network_interface[0].ip_address
        private_ip   = instance.network_interface[0].ip_address
        zone         = instance.zone
        proxy_jump   = yandex_compute_instance.control_plane.network_interface[0].nat_ip_address
      }
    }
  }
}

output "ingress_public_ip" {
  description = "Публичный IPv4 Network Load Balancer."
  value       = local.ingress_public_ip
}

output "load_balancer_public_ip" {
  description = "Совместимый alias публичного IPv4 Network Load Balancer."
  value       = local.ingress_public_ip
}

output "ingress_node_port" {
  description = "Фиксированный NodePort ingress-nginx, на который направляет NLB."
  value       = local.ingress_node_port
}

output "app_url" {
  description = "Ожидаемый URL приложения после установки ingress-nginx и Ingress."
  value       = "http://${var.app_subdomain}.${local.ingress_public_ip}.sslip.io"
}

output "grafana_url" {
  description = "Ожидаемый URL Grafana после установки monitoring stack и Ingress."
  value       = "http://${var.grafana_subdomain}.${local.ingress_public_ip}.sslip.io"
}

output "registry_id" {
  description = "ID Yandex Container Registry."
  value       = yandex_container_registry.application.id
}

output "registry_url" {
  description = "Префикс Docker-образов в Container Registry."
  value       = "cr.yandex/${yandex_container_registry.application.id}"
}

output "network_id" {
  description = "ID сети Kubernetes."
  value       = yandex_vpc_network.cluster.id
}

output "subnet_ids" {
  description = "ID подсетей по короткому имени зоны."
  value = {
    for key, subnet in yandex_vpc_subnet.cluster : key => subnet.id
  }
}
