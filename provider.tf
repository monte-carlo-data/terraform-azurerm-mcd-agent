provider "azurerm" {
  # Null keeps the provider defaults: ARM_SUBSCRIPTION_ID, then the Azure CLI's default subscription.
  subscription_id = var.subscription_id

  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

provider "azuread" {
  tenant_id = data.azurerm_subscription.current.tenant_id
}