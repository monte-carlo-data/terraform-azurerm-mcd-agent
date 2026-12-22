variable "subscription_id" {
  description = "The ID of the Azure subscription to deploy into. If null, ARM_SUBSCRIPTION_ID or the Azure CLI's default subscription is used."
  type        = string
  default     = null
}

variable "acr_name" {
  description = "Name of an existing Azure Container Registry holding the agent image."
  type        = string
}

variable "acr_resource_group_name" {
  description = "Resource group of the Azure Container Registry."
  type        = string
}

variable "image" {
  description = "Agent image repository and tag inside the registry, e.g. mcd-agent/agent:<version>-azure."
  type        = string
}

# Use the same subscription as the module: the module does not inherit this provider block. The ACR below is
# looked up in this subscription; for an ACR in another subscription, read it through an aliased provider instead.
provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}

data "azurerm_container_registry" "agent" {
  name                = var.acr_name
  resource_group_name = var.acr_resource_group_name
}

module "apollo" {
  source = "../../"

  subscription_id = var.subscription_id

  image                               = var.image
  image_registry                      = data.azurerm_container_registry.agent.login_server
  image_registry_use_managed_identity = true
  image_registry_acr_id               = data.azurerm_container_registry.agent.id

  # Monte Carlo-initiated upgrades use Docker Hub images, which an agent running from a private
  # registry rejects. Upgrade by changing `image` and applying instead.
  remote_upgradable = false
}

output "resource_group" {
  value       = module.apollo.mcd_agent_resource_group_name
  description = "Agent service resource group."
}

output "function_url" {
  value       = module.apollo.mcd_agent_function_url
  description = "The URL for the agent."
}

output "function_name" {
  value       = module.apollo.mcd_agent_function_name
  description = "Agent function name."
}
