variable "environment_name" {
  description = "Name of the azd environment. Used to derive resource names."
  type        = string
}

variable "location" {
  description = "Azure region for all resources."
  type        = string
}

variable "subscription_id" {
  description = "Azure subscription ID used by the AzureRM provider."
  type        = string
}

variable "local_ip_address" {
  description = "Public IPv4 address allowed to push images to ACR. Leave empty to auto-detect the deploying machine's public IP."
  type        = string
  default     = ""
}

variable "mongodb_uri" {
  description = "Externally provisioned MongoDB or Atlas connection string."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.mongodb_uri) > 0
    error_message = "mongodb_uri must be set. Run: azd env set MONGODB_URI '<mongodb-connection-string>'"
  }
}

variable "port" {
  description = "API container port."
  type        = string
  default     = "3001"
}

variable "mongodb_db_name" {
  description = "MongoDB database name."
  type        = string
  default     = "atlas_ha_demo"
}

variable "mongodb_collection_name" {
  description = "MongoDB collection name."
  type        = string
  default     = "resilience_events"
}

variable "app_region" {
  description = "Region displayed by the app and emitted in workload events. Defaults to the deployment location when empty."
  type        = string
  default     = ""
}

variable "app_cloud_provider" {
  description = "Cloud provider displayed by the app."
  type        = string
  default     = "azure"
}

variable "atlas_public_key" {
  description = "Atlas Admin API public key."
  type        = string
  default     = ""
  sensitive   = true
}

variable "atlas_private_key" {
  description = "Atlas Admin API private key."
  type        = string
  default     = ""
  sensitive   = true
}

variable "atlas_project_id" {
  description = "Atlas project ID."
  type        = string
  default     = ""
}

variable "atlas_cluster_name" {
  description = "Atlas cluster name."
  type        = string
  default     = ""
}

variable "atlas_api_base_url" {
  description = "Atlas Admin API base URL."
  type        = string
  default     = "https://cloud.mongodb.com/api/atlas/v2"
}

variable "enable_atlas_control_plane" {
  description = "Enable Atlas cluster info and control-plane features."
  type        = bool
  default     = false
}

variable "enable_destructive_actions" {
  description = "Enable failover and outage actions."
  type        = bool
  default     = false
}

variable "default_read_preference" {
  description = "Default read preference for workloads."
  type        = string
  default     = "primary"
}

variable "default_write_concern" {
  description = "Default write concern for workloads."
  type        = string
  default     = "majority"
}

variable "default_workload_concurrency" {
  description = "Default number of workload workers."
  type        = number
  default     = 5
}

variable "default_workload_interval_ms" {
  description = "Default delay between workload operations per worker."
  type        = number
  default     = 200
}

variable "api_cpu" {
  description = "API container vCPU allocation."
  type        = number
  default     = 0.5
}

variable "api_memory" {
  description = "API container memory allocation."
  type        = string
  default     = "1Gi"
}

variable "web_cpu" {
  description = "Web container vCPU allocation."
  type        = number
  default     = 0.25
}

variable "web_memory" {
  description = "Web container memory allocation."
  type        = string
  default     = "0.5Gi"
}

variable "availability_zones" {
  description = "Availability zones for the NAT public IP. Empty means Azure chooses zone behavior."
  type        = list(string)
  default     = []
}

variable "log_analytics_retention_days" {
  description = "Log Analytics retention in days."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags to apply to Azure resources."
  type        = map(string)
  default     = {}
}

