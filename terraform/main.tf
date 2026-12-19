terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.120.0"
    }
  }
}

provider "yandex" {
  zone      = var.zone
  folder_id = var.folder_id
}

# ---------- Ищем существующую сеть и подсеть ----------
data "yandex_vpc_network" "existing" {
  name = var.network_name
}

data "yandex_vpc_subnet" "existing" {
  name = var.subnet_name
}

# ---------- Security Group ----------
resource "yandex_vpc_security_group" "k8s_sg" {
  name       = "k8s-sg"
  network_id = data.yandex_vpc_network.existing.id

  ingress {
    protocol          = "TCP"
    from_port         = 0
    to_port           = 65535
    v4_cidr_blocks    = ["0.0.0.0/0"]
  }
  ingress {
    protocol          = "ANY"
    from_port         = 0
    to_port           = 65535
    predefined_target = "self_security_group"
  }
  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------- Service Account и роли ----------
resource "yandex_iam_service_account" "k8s_sa" {
  name = "k8s-sa"
}

resource "yandex_resourcemanager_folder_iam_member" "k8s_admin" {
  folder_id = var.folder_id
  role      = "k8s.clusters.agent"
  member    = "serviceAccount:${yandex_iam_service_account.k8s_sa.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "k8s_nodes_agent" {
  folder_id = var.folder_id
  role      = "k8s.tunnelClusters.agent"
  member    = "serviceAccount:${yandex_iam_service_account.k8s_sa.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "vpc_admin" {
  folder_id = var.folder_id
  role      = "vpc.admin"
  member    = "serviceAccount:${yandex_iam_service_account.k8s_sa.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "images_puller" {
  folder_id = var.folder_id
  role      = "container-registry.images.puller"
  member    = "serviceAccount:${yandex_iam_service_account.k8s_sa.id}"
}

# ---------- Container Registry ----------
resource "yandex_container_registry" "lab_cr" {
  name = "lab-registry"
}

# ---------- Managed Kubernetes ----------
resource "yandex_kubernetes_cluster" "lab_cluster" {
  name       = "lab-k8s"
  network_id = data.yandex_vpc_network.existing.id

  master {
    public_ip = true

    zonal {
      zone      = data.yandex_vpc_subnet.existing.zone
      subnet_id = data.yandex_vpc_subnet.existing.id
    }

    security_group_ids = [yandex_vpc_security_group.k8s_sg.id]

    maintenance_policy {
      auto_upgrade = true
    }
  }

  service_account_id      = yandex_iam_service_account.k8s_sa.id
  node_service_account_id = yandex_iam_service_account.k8s_sa.id

  release_channel = "REGULAR"

   timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }
}

# ---------- Node Group с preemptible узлами и SSD ----------
resource "yandex_kubernetes_node_group" "lab_nodes" {
  cluster_id = yandex_kubernetes_cluster.lab_cluster.id
  name       = "lab-nodes"

  instance_template {
    platform_id = "standard-v3"

    resources {
      cores  = 2
      memory = 2
    }

    boot_disk {
      type = "network-hdd"
      size = 30
    }

    network_interface {
      nat                = true
      subnet_ids         = [data.yandex_vpc_subnet.existing.id]
      security_group_ids = [yandex_vpc_security_group.k8s_sg.id]
    }

    scheduling_policy {
      preemptible = true
    }
  }

  scale_policy {
    fixed_scale { size = 1 }
  }

  allocation_policy {
    location { zone = data.yandex_vpc_subnet.existing.zone }
  }

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }
}

# ---------- Managed PostgreSQL ----------
resource "yandex_mdb_postgresql_cluster" "lab_pg" {
  name        = "lab-postgres"
  environment = "PRESTABLE"
  network_id  = data.yandex_vpc_network.existing.id

  config {
    version = "15"
    resources {
      resource_preset_id = "s2.micro"
      disk_size          = 10
      disk_type_id       = "network-ssd"
    }
  }

  host {
    zone      = data.yandex_vpc_subnet.existing.zone
    subnet_id = data.yandex_vpc_subnet.existing.id
  }
}

resource "yandex_mdb_postgresql_user" "db_user" {
  cluster_id = yandex_mdb_postgresql_cluster.lab_pg.id
  name       = "db_user"
  password   = var.db_password
}

resource "yandex_mdb_postgresql_database" "app_db" {
  cluster_id = yandex_mdb_postgresql_cluster.lab_pg.id
  name       = "app_db"
  owner      = yandex_mdb_postgresql_user.db_user.name
  depends_on = [yandex_mdb_postgresql_user.db_user]
}