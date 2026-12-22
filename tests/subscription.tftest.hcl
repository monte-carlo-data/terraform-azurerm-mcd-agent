# The optional subscription_id input pins the subscription the module's own azurerm provider
# deploys into. Runs offline against mocked providers:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "random" {}

run "subscription_id_defaults_to_null" {
  command = plan

  assert {
    condition     = var.subscription_id == null
    error_message = "subscription_id must default to null so existing callers keep today's provider behavior"
  }
}

run "subscription_id_accepts_a_guid" {
  command = plan

  variables {
    subscription_id = "00000000-0000-0000-0000-000000000000"
  }

  assert {
    condition     = var.subscription_id == "00000000-0000-0000-0000-000000000000"
    error_message = "subscription_id was not accepted"
  }
}

run "subscription_id_rejects_a_name" {
  command = plan

  variables {
    subscription_id = "My Subscription"
  }

  expect_failures = [var.subscription_id]
}

# The provider configuration is not observable under mocked providers, so this is a text check on
# provider.tf: it fails if the line that passes the input to the module's azurerm provider is removed.
# Whether Azure then deploys into that subscription can only be confirmed with a real plan.
run "subscription_id_is_passed_to_the_azurerm_provider" {
  command = plan

  assert {
    condition     = can(regex("(?s)provider\\s+\"azurerm\"\\s*\\{[^}]*\\n\\s*subscription_id\\s*=\\s*var\\.subscription_id\\s*\\n", file("${path.module}/provider.tf")))
    error_message = "provider.tf must set subscription_id = var.subscription_id on the module's azurerm provider"
  }
}

run "subscription_output_reports_the_resolved_subscription" {
  command = plan

  override_data {
    target = data.azurerm_subscription.current
    values = {
      subscription_id = "00000000-0000-0000-0000-00000000000a"
      tenant_id       = "00000000-0000-0000-0000-00000000000b"
    }
  }

  assert {
    condition     = output.mcd_agent_subscription_id == "00000000-0000-0000-0000-00000000000a"
    error_message = "mcd_agent_subscription_id must report the subscription the module's provider resolved"
  }
}
