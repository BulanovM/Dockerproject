variable "folder_id" {
  type = string
}

variable "zone" {
  type    = string
  default = "ru-central1-a"
}

variable "k8s_version" {
  type    = string
  default = "1.30"
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "network_name" {
  type        = string
  description = "Имя существующей VPC сети"
}

variable "subnet_name" {
  type        = string
  description = "Имя существующей подсети"
}