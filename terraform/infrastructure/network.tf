locals {
  subnets = {
    a = {
      zone = "ru-central1-a"
      cidr = var.subnet_cidrs.a
    }
    b = {
      zone = "ru-central1-b"
      cidr = var.subnet_cidrs.b
    }
    d = {
      zone = "ru-central1-d"
      cidr = var.subnet_cidrs.d
    }
  }

  private_subnet_keys = toset(["a", "b"])
  cluster_cidrs       = values(var.subnet_cidrs)
  operator_cidrs      = distinct(concat(var.admin_cidrs, var.ci_cidrs))
  ingress_node_port   = 30080

  common_labels = {
    project    = var.project_name
    managed_by = "terraform"
    component  = "kubernetes"
  }
}

resource "yandex_vpc_network" "cluster" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-network"
  description = "Network for the self-managed diploma Kubernetes cluster"
  labels      = local.common_labels
}

resource "yandex_vpc_gateway" "private_egress" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-nat-gateway"
  description = "Outbound internet for private worker nodes"
  labels      = local.common_labels

  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "private_egress" {
  folder_id  = var.folder_id
  name       = "${var.project_name}-private-egress"
  network_id = yandex_vpc_network.cluster.id
  labels     = local.common_labels

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.private_egress.id
  }
}

resource "yandex_vpc_subnet" "cluster" {
  for_each = local.subnets

  folder_id      = var.folder_id
  name           = "${var.project_name}-${each.value.zone}"
  description    = "Diploma Kubernetes subnet in ${each.value.zone}"
  zone           = each.value.zone
  network_id     = yandex_vpc_network.cluster.id
  v4_cidr_blocks = [each.value.cidr]
  route_table_id = contains(local.private_subnet_keys, each.key) ? yandex_vpc_route_table.private_egress.id : null
  labels         = local.common_labels
}

resource "yandex_vpc_security_group" "control_plane" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-control-plane-sg"
  description = "Control plane: cluster traffic plus restricted SSH and Kubernetes API"
  network_id  = yandex_vpc_network.cluster.id
  labels      = local.common_labels

  ingress {
    description    = "All traffic between cluster subnets"
    protocol       = "ANY"
    v4_cidr_blocks = local.cluster_cidrs
  }

  ingress {
    description    = "SSH from administrator networks"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = var.admin_cidrs
  }

  ingress {
    description    = "Kubernetes API from administrator and CI networks"
    protocol       = "TCP"
    port           = 6443
    v4_cidr_blocks = local.operator_cidrs
  }

  egress {
    description    = "Unrestricted outbound traffic"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_vpc_security_group" "worker" {
  folder_id   = var.folder_id
  name        = "${var.project_name}-worker-sg"
  description = "Workers: internal cluster traffic and ingress-nginx NodePort"
  network_id  = yandex_vpc_network.cluster.id
  labels      = local.common_labels

  ingress {
    description    = "All traffic between cluster subnets"
    protocol       = "ANY"
    v4_cidr_blocks = local.cluster_cidrs
  }

  # Workers have no public addresses. This rule accepts real client source IPs
  # preserved by the public NLB, plus its health probes, on one fixed NodePort.
  ingress {
    description    = "NLB traffic to ingress-nginx"
    protocol       = "TCP"
    port           = local.ingress_node_port
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Unrestricted outbound traffic through the NAT gateway"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
