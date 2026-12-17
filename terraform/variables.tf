variable "folder_id" {
  type = string
}

variable "zone" {
  type    = string
  default = "ru-central1-a"
}

variable "k8s_version" {
  type    = string
  default = "1.29"
}

variable "db_password" {
  type      = string
  sensitive = true
}
