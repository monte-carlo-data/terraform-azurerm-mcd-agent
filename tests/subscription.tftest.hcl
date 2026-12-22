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
