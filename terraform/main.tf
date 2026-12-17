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

resource "yandex_vpc_network" "lab_net" {
  name = "lab-network"
}

resource "yandex_vpc_subnet" "lab_subnet" {
  name           = "lab-subnet-a"
  zone           = var.zone
  network_id     = yandex_vpc_network.lab_net.id
  v4_cidr_blocks = ["10.10.0.0/24"]
}

# ---------- Security Group для K8s ----------
resource "yandex_vpc_security_group" "k8s_sg" {
  name        = "k8s-sg"
  network_id  = yandex_vpc_network.lab_net.id

  ingress {
    protocol       = "TCP"
    description    = "Node health checks from load balancer"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    protocol       = "ANY"
    description    = "Intra-node communication"
    from_port      = 0
    to_port        = 65535
    predefined_target = "self_security_group"
  }
  egress {
    protocol       = "ANY"
    description    = "Outbound traffic"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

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
resource "yandex_container_registry" "lab_cr" {
  name = "lab-registry"
}

resource "yandex_kubernetes_cluster" "lab_cluster" {
  name       = "lab-k8s"
  network_id = yandex_vpc_network.lab_net.id

  master {
    version   = var.k8s_version
    public_ip = true

    zonal {
      zone      = yandex_vpc_subnet.lab_subnet.zone
      subnet_id = yandex_vpc_subnet.lab_subnet.id
    }

    security_group_ids = [yandex_vpc_security_group.k8s_sg.id]

    maintenance_policy {
      auto_upgrade = true
    }
  }

  service_account_id      = yandex_iam_service_account.k8s_sa.id
  node_service_account_id = yandex_iam_service_account.k8s_sa.id

  release_channel = "REGULAR"
}

resource "yandex_kubernetes_node_group" "lab_nodes" {
  cluster_id = yandex_kubernetes_cluster.lab_cluster.id
  name       = "lab-nodes"
  version    = var.k8s_version

  instance_template {
    platform_id = "standard-v3"

    resources {
      cores  = 2
      memory = 2
    }

    boot_disk {
      type = "network-hdd"
      size = 32
    }

    network_interface {
      nat                = true
      subnet_ids         = [yandex_vpc_subnet.lab_subnet.id]
      security_group_ids = [yandex_vpc_security_group.k8s_sg.id]
    }
  }

  scale_policy {
    fixed_scale { size = 1 }
  }

  allocation_policy {
    location { zone = var.zone }
  }
}

resource "yandex_mdb_postgresql_cluster" "lab_pg" {
  name        = "lab-postgres"
  environment = "PRESTABLE"
  network_id  = yandex_vpc_network.lab_net.id

  config {
    version = "15"
    resources {
      resource_preset_id = "s2.micro"  # 2 vCPU, 8 GB RAM
      disk_size          = 10 * 1073741824
      disk_type_id       = "network-ssd"
    }
  }

  host {
    zone      = var.zone
    subnet_id = yandex_vpc_subnet.lab_subnet.id
  }
}

resource "yandex_mdb_postgresql_database" "app_db" {
  cluster_id = yandex_mdb_postgresql_cluster.lab_pg.id
  name       = "app_db"
  owner      = "db_user"
  depends_on = [yandex_mdb_postgresql_user.db_user]
}

resource "yandex_mdb_postgresql_user" "db_user" {
  cluster_id = yandex_mdb_postgresql_cluster.lab_pg.id
  name       = "db_user"
  password   = var.db_password
  grants     = ["login"]

  permission {
    database_name = "app_db"
  }
}
