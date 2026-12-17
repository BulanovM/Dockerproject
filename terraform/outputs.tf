output "registry_id" {
  value = yandex_container_registry.lab_cr.id
}

output "cluster_name" {
  value = yandex_kubernetes_cluster.lab_cluster.name
}

output "postgres_fqdn" {
  value = yandex_mdb_postgresql_cluster.lab_pg.host[0].fqdn
}
