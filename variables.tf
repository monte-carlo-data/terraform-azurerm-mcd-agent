variable "disable_public_inbound" {
  description = <<EOF
    Disable inbound public network access. Setting this to true requires enabling the use of Azure Private Endpoints (Private Link).

    See details here: https://docs.getmontecarlo.com/docs/azure-private-link
  EOF
  type        = bool
  default     = false

}

variable "image" {
  description = "The image for the agent."
  type        = string
  default     = "montecarlodata/agent:latest-azure"
}

variable "location" {
  description = "The Azure location (region) to deploy resources into."
  type        = string
  default     = "EAST US"
}

variable "remote_upgradable" {
  description = <<EOF
    Allow the agent image to be remotely upgraded by Monte Carlo.

    Note that this sets a lifecycle to ignore any changes in Terraform to fields like the image used after the initial deployment.

    If not set to 'true' you will be responsible for upgrading the image (e.g. specifying a new tag) for any bug fixes and improvements.

    Changing this value after initial deployment will replace your agent and require (re)registration.
  EOF
  type        = bool
  default     = true
}

variable "subnet_id" {
  description = <<EOF
    Optionally connect the agent to a Virtual Network by specifying a subnet.

    Note that the subnet must already be delegated to "Microsoft.Web/serverFarms" or the deployment will fail.

    The ID can be retrieved using the command `az network vnet subnet list`.
  EOF
  type        = string
  default     = null
}

variable "existing_resource_group_name" {
  type        = string
  default     = null
  description = <<EOF
    The name of an existing resource group to use for the agent. If not specified a new resource group will be created.

    NOTE: We strongly recommend that you do not share resource groups with other jobs, as Monte Carlo might overwrite existing data.
  EOF
}

variable "auth_type" {
  description = <<EOF
    The authentication method for Monte Carlo Platform to invoke the agent.

    - "AZURE_FUNCTION_APP_KEY" (default): Uses the Function App's host key via x-functions-key header.
    - "AZURE_FUNCTION_SERVICE_PRINCIPAL": Uses OAuth 2.0 client credentials grant with a service
      principal. Creates an Entra ID app registration for the Function App, enables Easy Auth,
      and creates a caller service principal with a client secret.

    Note that "AZURE_FUNCTION_SERVICE_PRINCIPAL" requires the deploying identity to have permissions
    to create app registrations and service principals in Entra ID. The client secret is stored in
    Terraform state — use a secure backend.
  EOF
  type        = string
  default     = "AZURE_FUNCTION_APP_KEY"
  validation {
    condition     = contains(["AZURE_FUNCTION_APP_KEY", "AZURE_FUNCTION_SERVICE_PRINCIPAL"], var.auth_type)
    error_message = "auth_type must be AZURE_FUNCTION_APP_KEY or AZURE_FUNCTION_SERVICE_PRINCIPAL."
  }
}

variable "existing_storage_accounts" {
  type = object({
    agent_durable_function_storage_account_name       = string # Storage account used by the Azure Durable Functions
    agent_durable_function_storage_account_access_key = string # The access key for the durable function storage account
    agent_durable_function_storage_account_share_name = string # The name of the storage account share for Azure Durable Functions
    agent_data_storage_account_name                   = string # Storage account used by the MC agent
    agent_data_storage_container_name                 = string # Container used by the MC agent
    private_access                                    = bool   # Whether the access to the storage accounts should use private networking. If true WEBSITE_CONTENTOVERVNET is set to 1 and WEBSITE_CONTENTSHARE to the name of the share.
  })
  sensitive   = true
  default     = null
  description = <<EOF
    Optionally use existing storage accounts for the agent. If not specified new storage accounts will be created.

    NOTE: We strongly recommend that you do not share storage accounts with other jobs, as Monte Carlo might overwrite existing data.
  EOF
}

variable "additional_env_vars" {
  type        = map(string)
  default     = {}
  description = <<EOF
    Additional environment variables to set on the agent, as a map of name to value.

    Advanced/optional; used to enable optional agent features.
  EOF
}

variable "image_registry" {
  description = <<EOF
    The container registry host to pull the agent image from, without a scheme (e.g. "myregistry.azurecr.io").
    Defaults to Docker Hub. The repository and tag are still set with `image`.

    Note that the registry is only read when the Function App is created; changing it later has no effect.
  EOF
  type        = string
  default     = "docker.io"
  nullable    = false
  validation {
    condition     = length(var.image_registry) > 0 && !can(regex("^[a-zA-Z]+://", var.image_registry)) && !endswith(var.image_registry, "/")
    error_message = "image_registry must be a registry host without a scheme or trailing slash, e.g. myregistry.azurecr.io."
  }
}

variable "image_registry_username" {
  description = "Username for a private image registry. Requires image_registry_password. Leave unset to pull anonymously or with a managed identity."
  type        = string
  default     = null
  validation {
    condition     = var.image_registry_username == null || try(length(var.image_registry_username) > 0, false)
    error_message = "image_registry_username must not be empty; leave it unset instead."
  }
}

variable "image_registry_password" {
  description = "Password (or token) for a private image registry. Requires image_registry_username. Stored in Terraform state."
  type        = string
  default     = null
  sensitive   = true
  validation {
    condition     = var.image_registry_password == null || try(length(var.image_registry_password) > 0, false)
    error_message = "image_registry_password must not be empty; leave it unset instead."
  }
}

variable "image_registry_use_managed_identity" {
  description = <<EOF
    Pull the agent image using the agent's user-assigned managed identity (e.g. from Azure Container Registry).
    The identity needs the AcrPull role on the registry: set image_registry_acr_id to have this module grant it,
    or grant it yourself (see the mcd_agent_service_identity_principal_id output).

    Cannot be combined with image_registry_username/image_registry_password.
  EOF
  type        = bool
  default     = false
  nullable    = false
}

variable "image_registry_acr_id" {
  description = <<EOF
    Resource ID of an Azure Container Registry to grant the agent's managed identity AcrPull on.
    Requires image_registry_use_managed_identity = true.

    The value must be known at plan time (e.g. from a data source or a registry created in another
    configuration). If the registry is created in the same configuration, leave this unset and create the
    AcrPull role assignment yourself.
  EOF
  type        = string
  default     = null
}

variable "subscription_id" {
  description = <<EOF
    The ID of the Azure subscription to deploy the agent into.

    This module configures its own azurerm provider, so nothing in your own provider block applies to it. If not set,
    the provider falls back to the ARM_SUBSCRIPTION_ID environment variable and then, with Azure CLI authentication,
    to the CLI's default subscription. Must be known at plan time. Set it when creating the agent and do not change it
    afterwards: changing it does not move an existing agent.
  EOF
  type        = string
  default     = null

  validation {
    condition     = var.subscription_id == null || can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be a subscription ID (a GUID), not a subscription name."
  }
}
