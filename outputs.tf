output "resource_group_name" {
  value       = azurerm_resource_group.omabank_rg.name
  description = "The name of the resource group"
}

output "kubernetes_cluster_name" {
  value       = azurerm_kubernetes_cluster.omabank_aks.name
  description = "The name of the AKS cluster"
}

output "database_password" {
  value       = random_password.db_pass.result
  sensitive   = true
  description = "The dynamically generated PostgreSQL password"
}
