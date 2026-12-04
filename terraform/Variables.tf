variable "project_name" {
  description = "Project name used to build Azure resource names."
  type        = string
  default     = "dabtec"
}

variable "resource_group_name" {
  description = "Name of the Azure resource group."
  type        = string
  default     = "abi-southafrica"
}

variable "location" {
  description = "Azure region for the resource group."
  type        = string
  default     = "southafricanorth"
}

variable "tags" {
  description = "Common tags applied to all resources."
  type        = map(string)
  default = {
    environment = "Dev"
    owner       = "Dabtech"
  }
}

# ACR
variable "acr_sku" {
  description = "SKU for Azure Contrainer Registry (Basic, Standard, Premium)"
  type        = string
  default     = "Basic"
}

#AKS
variable "aks_node_count" {
  description = "Number of nodes in the defaultAKS node pool."
  type        = number
  default     = 1
}

variable "aks_vm_size" {
  description = "VM size for AKS nodes."
  type        = string
  default     = "Standard_D4s_v5"
}

# Key Vault
variable "key_sku" {
  description = "SKU for Azure Key Vault (Standard, Premium)"
  type        = string
  default     = "Standard"
}

# Storage
variable "storage_replication_type" {
  description = "Replication type for the storage Account (LRS, GRS, RAGRS)"
  type        = string
  default     = "LRS"
}


