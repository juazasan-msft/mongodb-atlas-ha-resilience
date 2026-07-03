output "AZURE_RESOURCE_GROUP" {
  value = azurerm_resource_group.main.name
}

output "AZURE_CONTAINER_REGISTRY_NAME" {
  value = azurerm_container_registry.main.name
}

output "AZURE_CONTAINER_REGISTRY_ENDPOINT" {
  value = azurerm_container_registry.main.login_server
}

output "APPLICATION_NAME" {
  value = local.name
}

output "API_CONTAINER_APP_NAME" {
  value = azurerm_container_app.api.name
}

output "WEB_CONTAINER_APP_NAME" {
  value = azurerm_container_app.web.name
}

output "API_URL" {
  value = "https://${azurerm_container_app.api.ingress[0].fqdn}"
}

output "WEB_URL" {
  value = "https://${azurerm_container_app.web.ingress[0].fqdn}"
}

output "NAT_PUBLIC_IP" {
  value = azurerm_public_ip.nat.ip_address
}

output "WEB_HTTP_TARGET_PORT" {
  value = 80
}

output "API_HTTP_TARGET_PORT" {
  value = 3001
}

