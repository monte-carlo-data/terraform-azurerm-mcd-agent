variable "subscription_id" {
  description = "The ID of the Azure subscription to deploy into. If null, ARM_SUBSCRIPTION_ID or the Azure CLI's default subscription is used."
  type        = string
  default     = null
}

module "apollo" {
  source = "../../"

  subscription_id = var.subscription_id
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

output "subscription_id" {
  value       = module.apollo.mcd_agent_subscription_id
  description = "The subscription the agent was deployed into."
}
