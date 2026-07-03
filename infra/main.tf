resource "random_string" "suffix" {
  length  = 8
  upper   = false
  special = false
}

data "azurerm_client_config" "current" {}

# Detects the public IP of the machine running the deployment (e.g. the developer's
# workstation during `azd provision`) so it can be allowed through the ACR firewall
# for image pushes. Override with var.local_ip_address when running from a fixed host.
data "http" "local_ip" {
  count = var.local_ip_address == "" ? 1 : 0
  url   = "https://api.ipify.org"
}

locals {
  safe_environment_name = lower(replace(var.environment_name, "/[^a-zA-Z0-9-]/", "-"))
  name_token            = substr(local.safe_environment_name, 0, 16)
  name                  = "atlas-${local.name_token}-${random_string.suffix.result}"
  resource_group_name   = "rg-${local.name}"
  acr_name              = "acr${random_string.suffix.result}"
  effective_local_ip    = var.local_ip_address != "" ? var.local_ip_address : chomp(data.http.local_ip[0].response_body)
  local_ip_cidr         = strcontains(local.effective_local_ip, "/") ? local.effective_local_ip : "${local.effective_local_ip}/32"

  effective_app_region = var.app_region != "" ? var.app_region : var.location

  container_apps_subnet_name   = "snet-container-apps"
  private_endpoint_subnet_name = "snet-private-endpoints"

  api_container_app_name = "ca-api-${local.name_token}-${random_string.suffix.result}"
  web_container_app_name = "ca-web-${local.name_token}-${random_string.suffix.result}"

  default_tags = {
    "azd-env-name" = var.environment_name
  }

  tags = merge(local.default_tags, var.tags)

  api_optional_secret_values = merge(
    nonsensitive(var.atlas_public_key) == "" ? {} : { "atlas-public-key" = nonsensitive(var.atlas_public_key) },
    nonsensitive(var.atlas_private_key) == "" ? {} : { "atlas-private-key" = nonsensitive(var.atlas_private_key) }
  )
}

check "atlas_control_plane_configuration" {
  assert {
    condition = !var.enable_atlas_control_plane || (
      nonsensitive(var.atlas_public_key) != "" &&
      nonsensitive(var.atlas_private_key) != "" &&
      var.atlas_project_id != "" &&
      var.atlas_cluster_name != ""
    )
    error_message = "enable_atlas_control_plane is true but one of atlas_public_key, atlas_private_key, atlas_project_id, or atlas_cluster_name is missing."
  }
}

resource "azurerm_resource_group" "main" {
  name     = local.resource_group_name
  location = var.location
  tags     = local.tags
}

resource "azurerm_public_ip" "nat" {
  name                = "${local.name}-nat-pip"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.availability_zones
  tags                = local.tags

  lifecycle {
    ignore_changes = [ip_tags, zones]
  }
}

resource "azurerm_nat_gateway" "main" {
  name                = "${local.name}-nat"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku_name            = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway_public_ip_association" "main" {
  nat_gateway_id       = azurerm_nat_gateway.main.id
  public_ip_address_id = azurerm_public_ip.nat.id
}

resource "azurerm_network_security_group" "container_apps" {
  name                = "${local.name}-aca-nsg"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_network_security_group" "private_endpoints" {
  name                = "${local.name}-pe-nsg"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_virtual_network" "main" {
  name                = "${local.name}-vnet"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = ["10.20.0.0/16"]
  tags                = local.tags
}

resource "azurerm_subnet" "container_apps" {
  name                 = local.container_apps_subnet_name
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.0.0/27"]

  delegation {
    name = "container-apps"

    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = local.private_endpoint_subnet_name
  resource_group_name               = azurerm_resource_group.main.name
  virtual_network_name              = azurerm_virtual_network.main.name
  address_prefixes                  = ["10.20.1.0/27"]
  private_endpoint_network_policies = "NetworkSecurityGroupEnabled"
}

resource "azurerm_subnet_network_security_group_association" "container_apps" {
  subnet_id                 = azurerm_subnet.container_apps.id
  network_security_group_id = azurerm_network_security_group.container_apps.id
}

resource "azurerm_subnet_network_security_group_association" "private_endpoints" {
  subnet_id                 = azurerm_subnet.private_endpoints.id
  network_security_group_id = azurerm_network_security_group.private_endpoints.id
}

resource "azurerm_subnet_nat_gateway_association" "container_apps" {
  subnet_id      = azurerm_subnet.container_apps.id
  nat_gateway_id = azurerm_nat_gateway.main.id
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-${local.name_token}-${random_string.suffix.result}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_analytics_retention_days
  tags                = local.tags
}

resource "azurerm_container_registry" "main" {
  name                          = local.acr_name
  location                      = azurerm_resource_group.main.location
  resource_group_name           = azurerm_resource_group.main.name
  sku                           = "Premium"
  admin_enabled                 = false
  public_network_access_enabled = true
  network_rule_bypass_option    = "None"
  tags                          = local.tags

  network_rule_set {
    default_action = "Deny"

    ip_rule {
      action   = "Allow"
      ip_range = local.local_ip_cidr
    }
  }
}

resource "azurerm_private_dns_zone" "acr" {
  name                = "privatelink.azurecr.io"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "acr" {
  name                  = "${local.name}-acr-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.acr.name
  virtual_network_id    = azurerm_virtual_network.main.id
  registration_enabled  = false
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "acr" {
  name                = "${local.name}-acr-pe"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "${local.name}-acr-pls"
    private_connection_resource_id = azurerm_container_registry.main.id
    subresource_names              = ["registry"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.acr.id]
  }

  depends_on = [
    azurerm_subnet_network_security_group_association.private_endpoints,
    azurerm_private_dns_zone_virtual_network_link.acr
  ]
}

resource "azurerm_user_assigned_identity" "container_apps" {
  name                = "id-${local.name_token}-${random_string.suffix.result}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_role_assignment" "container_apps_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.container_apps.principal_id
}

resource "azurerm_role_assignment" "deployer_acr_push" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPush"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.name_token}-${random_string.suffix.result}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  infrastructure_subnet_id   = azurerm_subnet.container_apps.id
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  tags                       = local.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  depends_on = [
    azurerm_subnet_network_security_group_association.container_apps,
    azurerm_subnet_nat_gateway_association.container_apps,
    azurerm_nat_gateway_public_ip_association.main
  ]
}

resource "azurerm_container_app" "api" {
  name                         = local.api_container_app_name
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = merge(local.tags, { "azd-service-name" = "api" })

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.container_apps.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.container_apps.id
  }

  secret {
    name  = "mongodb-uri"
    value = var.mongodb_uri
  }

  dynamic "secret" {
    for_each = local.api_optional_secret_values

    content {
      name  = secret.key
      value = secret.value
    }
  }

  ingress {
    external_enabled           = false
    target_port                = 3001
    transport                  = "auto"
    allow_insecure_connections = false

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  template {
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "api"
      image  = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
      cpu    = var.api_cpu
      memory = var.api_memory

      env {
        name  = "PORT"
        value = var.port
      }

      env {
        name        = "MONGODB_URI"
        secret_name = "mongodb-uri"
      }

      env {
        name  = "MONGODB_DB_NAME"
        value = var.mongodb_db_name
      }

      env {
        name  = "MONGODB_COLLECTION_NAME"
        value = var.mongodb_collection_name
      }

      env {
        name  = "APP_REGION"
        value = local.effective_app_region
      }

      env {
        name  = "APP_CLOUD_PROVIDER"
        value = var.app_cloud_provider
      }

      dynamic "env" {
        for_each = nonsensitive(var.atlas_public_key) == "" ? [] : [1]

        content {
          name        = "ATLAS_PUBLIC_KEY"
          secret_name = "atlas-public-key"
        }
      }

      dynamic "env" {
        for_each = nonsensitive(var.atlas_private_key) == "" ? [] : [1]

        content {
          name        = "ATLAS_PRIVATE_KEY"
          secret_name = "atlas-private-key"
        }
      }

      env {
        name  = "ATLAS_PROJECT_ID"
        value = var.atlas_project_id
      }

      env {
        name  = "ATLAS_CLUSTER_NAME"
        value = var.atlas_cluster_name
      }

      env {
        name  = "ATLAS_API_BASE_URL"
        value = var.atlas_api_base_url
      }

      env {
        name  = "ENABLE_ATLAS_CONTROL_PLANE"
        value = tostring(var.enable_atlas_control_plane)
      }

      env {
        name  = "ENABLE_DESTRUCTIVE_ACTIONS"
        value = tostring(var.enable_destructive_actions)
      }

      env {
        name  = "DEFAULT_READ_PREFERENCE"
        value = var.default_read_preference
      }

      env {
        name  = "DEFAULT_WRITE_CONCERN"
        value = var.default_write_concern
      }

      env {
        name  = "DEFAULT_WORKLOAD_CONCURRENCY"
        value = tostring(var.default_workload_concurrency)
      }

      env {
        name  = "DEFAULT_WORKLOAD_INTERVAL_MS"
        value = tostring(var.default_workload_interval_ms)
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 3001
        path                    = "/api/health"
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 3001
        path                    = "/api/health"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.container_apps_acr_pull,
    azurerm_private_endpoint.acr
  ]

  lifecycle {
    ignore_changes = [
      template[0].container[0].image
    ]
  }
}

resource "azurerm_container_app" "web" {
  name                         = local.web_container_app_name
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = merge(local.tags, { "azd-service-name" = "web" })

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.container_apps.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.container_apps.id
  }

  ingress {
    external_enabled           = true
    target_port                = 80
    transport                  = "auto"
    allow_insecure_connections = false

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  template {
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "web"
      image  = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
      cpu    = var.web_cpu
      memory = var.web_memory

      env {
        name  = "API_URL"
        value = "https://${azurerm_container_app.api.ingress[0].fqdn}"
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 80
        path                    = "/"
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 80
        path                    = "/"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.container_apps_acr_pull,
    azurerm_private_endpoint.acr,
    azurerm_container_app.api
  ]

  lifecycle {
    ignore_changes = [
      template[0].container[0].image
    ]
  }
}

data "azurerm_monitor_diagnostic_categories" "environment" {
  resource_id = azurerm_container_app_environment.main.id
}

data "azurerm_monitor_diagnostic_categories" "api" {
  resource_id = azurerm_container_app.api.id
}

data "azurerm_monitor_diagnostic_categories" "web" {
  resource_id = azurerm_container_app.web.id
}

resource "azurerm_monitor_diagnostic_setting" "environment_logs" {
  name                           = "send-logs-to-law"
  target_resource_id             = azurerm_container_app_environment.main.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated"

  dynamic "enabled_log" {
    for_each = toset(data.azurerm_monitor_diagnostic_categories.environment.log_category_types)

    content {
      category = enabled_log.value
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "api_logs" {
  name                           = "send-logs-to-law"
  target_resource_id             = azurerm_container_app.api.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated"

  dynamic "enabled_log" {
    for_each = toset(data.azurerm_monitor_diagnostic_categories.api.log_category_types)

    content {
      category = enabled_log.value
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "web_logs" {
  name                           = "send-logs-to-law"
  target_resource_id             = azurerm_container_app.web.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated"

  dynamic "enabled_log" {
    for_each = toset(data.azurerm_monitor_diagnostic_categories.web.log_category_types)

    content {
      category = enabled_log.value
    }
  }
}

