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
  description = "The local public IPv4 address allowed to push images to ACR and access the Kubernetes API server."
  type        = string
}

variable "node_count" {
  description = "Cluster node count."
  type        = number
  default     = 2
}

variable "node_vm_size" {
  description = "AKS node VM size."
  type        = string
  default     = "Standard_D8ds_v5"
}

variable "availability_zones" {
  description = "Availability zones for the AKS node pool."
  type        = list(string)
  default     = ["1", "3"]
}

variable "kubernetes_version" {
  description = "Kubernetes version. Null means Azure chooses the default supported version."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to Azure resources."
  type        = map(string)
  default     = {}
}
