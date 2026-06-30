output "AZURE_CONTAINER_REGISTRY_NAME" {
  value = azurerm_container_registry.main.name
}

output "AZURE_CONTAINER_REGISTRY_ENDPOINT" {
  value = azurerm_container_registry.main.login_server
}

output "AZURE_AKS_CLUSTER_NAME" {
  value = azurerm_kubernetes_cluster.main.name
}

output "AZURE_AKS_RESOURCE_GROUP" {
  value = azurerm_resource_group.main.name
}

output "APPLICATION_NAME" {
  value = local.name
}

output "WEB_HTTP_PORT" {
  value = 80
}
