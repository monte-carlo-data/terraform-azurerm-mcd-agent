# Monte Carlo Azure Agent Module

This module deploys Monte Carlo's [containerized agent](https://hub.docker.com/r/montecarlodata/agent) on Azure
functions, along with storage, roles etc.

See [here](https://docs.getmontecarlo.com/docs/platform-architecture) for architecture details and alternative
deployment options.

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/downloads) (>= 1.3)
- [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/).
  [Authentication reference](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs)
- For `AZURE_FUNCTION_SERVICE_PRINCIPAL` auth: the deploying identity must have permissions to create
  app registrations and service principals in Entra ID

## Usage

Basic usage of this module:

```
module "apollo" {
  source = "monte-carlo-data/mcd-agent/azurerm"

  subscription_id = "<your-subscription-id>"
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
```

### Choosing the subscription

This module configures its own `azurerm` and `azuread` providers, so **nothing in your own `provider "azurerm"`
block applies to it**: not `subscription_id`, `tenant_id`, authentication arguments (`client_id`, `use_oidc`,
`use_msi`, ...) or `features`. The module authenticates from the `ARM_*` environment variables or the Azure CLI,
and deploys into, in order:

1. the `subscription_id` input, if set (recommended);
2. otherwise the `ARM_SUBSCRIPTION_ID` environment variable;
3. otherwise, when authenticating with the Azure CLI, the CLI's default subscription (`az account show`). Other
   authentication methods fail without a subscription.

Without the input, the module keeps this default resolution even if your own provider block names another
subscription. If you have access to more than one subscription, set `subscription_id` so the agent cannot land in
whichever subscription the CLI defaults to, and check the `mcd_agent_subscription_id` output after applying. The
value must be known at plan time (a literal or a variable, not an attribute of a resource created in the same
apply). The `azuread` provider uses the tenant of that subscription. With Azure CLI authentication, `azurerm`
versions before 3.108.0 do not pass the subscription to the CLI, so a subscription in a tenant other than the CLI's
default fails at plan: run `az account set --subscription <id>` or set `ARM_TENANT_ID` first.

Set `subscription_id` when you create the agent, and do not change it afterwards. Setting it on an existing
deployment to the subscription the agent already runs in changes nothing. Changing it to another subscription does
not move the agent: resources already in state keep their IDs, while anything created or replaced later goes to the
new subscription, where the agent's resource group does not exist. To use another subscription, deploy a new agent
there.

Because the module configures providers itself:

- Terraform does not allow `count`, `for_each` or `depends_on` on the `module` block.
- The module requires `azurerm` 3.x (`>= 3.75, < 4.0.0`). A configuration can use only one version of a provider, so
  a root module that needs `azurerm` 4.x cannot use this module.

After which you must register your agent with Monte Carlo. See
[here](https://docs.getmontecarlo.com/docs/create-and-register-an-azure-agent) for more details, options, and
documentation.

### Service Principal Auth

To use OAuth 2.0 service principal authentication instead of the default Function App host key:

```
module "apollo" {
  source    = "monte-carlo-data/mcd-agent/azurerm"
  auth_type = "AZURE_FUNCTION_SERVICE_PRINCIPAL"
}

# These values are provided to Monte Carlo when registering the agent
output "sp_credentials" {
  value = {
    tenant_id     = module.apollo.mcd_agent_sp_tenant_id
    client_id     = module.apollo.mcd_agent_sp_client_id
    client_secret = module.apollo.mcd_agent_sp_client_secret
    audience      = module.apollo.mcd_agent_sp_audience
  }
  sensitive = true
}
```

This creates Entra ID app registrations, enables Easy Auth on the Function App, and outputs the
credentials needed to register the agent with auth type `AZURE_FUNCTION_SERVICE_PRINCIPAL`.

**Note:** The client secret is stored in Terraform state. Use a secure backend to protect sensitive
state data.

### Private image registry

By default the agent image is pulled anonymously from Docker Hub. To pull it from another registry,
such as an Azure Container Registry (ACR), set `image_registry` and `image` (repository and tag
inside that registry), plus one way to authenticate:

```
data "azurerm_container_registry" "agent" {
  name                = "<ACR_NAME>"
  resource_group_name = "<ACR_RESOURCE_GROUP>"
}

module "apollo" {
  source = "monte-carlo-data/mcd-agent/azurerm"

  image                               = "mcd-agent/agent:<VERSION>-azure"
  image_registry                      = data.azurerm_container_registry.agent.login_server
  image_registry_use_managed_identity = true                                     # pull with the agent's identity
  image_registry_acr_id               = data.azurerm_container_registry.agent.id # grant it AcrPull
  remote_upgradable                   = false
}
```

For a registry that is not ACR, use `image_registry_username` and `image_registry_password` instead
of the managed identity (managed identity pull is not supported for Docker Hub). See `examples/private_registry` for a complete example.

Limitations:

- **The registry is fixed when the agent is created.** The module ignores later changes to the
  registry URL (a workaround for an azurerm provider issue), so changing `image_registry` on an
  existing agent does not move it. Create a new agent instead.
- **Use `remote_upgradable = false`.** Monte Carlo-initiated upgrades point at Docker Hub images,
  and the agent only accepts an upgrade from the registry it is running from, so remote upgrades of
  an agent running from a private registry are rejected. Upgrade by pushing the new image to your
  registry and changing `image`. With `remote_upgradable = true` Terraform also ignores later
  changes to `image`, `image_registry_username` and `image_registry_password`.
- The `AcrPull` role assignment can take a few minutes to propagate. If the agent's first start
  fails with an image pull error, restart the Function App once the role is in place.
- `image_registry_password` is stored in Terraform state. Use a secure backend, or prefer the
  managed identity.

Note that this module is configured to delete all resources when the resource group is deleted (e.g. via terraform
destroy). Please take appropriate measures and review your resources before doing so.
See [here](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/guides/features-block#prevent_deletion_if_contains_resources)
for additional details.

### Uninstalling

**Treat `terraform destroy` as permanent.** It deletes the agent's storage accounts together with the data in them.
Copy anything you need first.

**Scope of the destroy.** A plain `terraform destroy` destroys everything in your root configuration. If the agent is
one module among other resources, destroy only the module, e.g. `terraform destroy -target='module.apollo'` for a
module block named `apollo`. Removing the module block from your configuration and applying does not work: the module
declares its own `azurerm` and `azuread` provider configurations, and Terraform cannot destroy resources whose provider
configuration was removed with them.

Destroy does not need the storage emptied first and the module has no input to set for it: Azure deletes a storage
account or blob container together with the blobs in it, and the module's own provider block deletes its resource
group even when it holds resources Terraform does not manage.

What `terraform destroy` deletes, and what it leaves:

- **Storage accounts created by the module** are deleted with their containers and blobs. The module does not enable
  blob or container soft delete, so the data is not kept as soft-deleted blobs. Azure may be able to
  [recover a deleted storage account](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-recover)
  on a best-effort basis within 14 days of the deletion, so do not rely on it. Recovery needs the account's resource
  group to exist; in the default setup destroy deletes that group too, and it must be recreated
  before a recovery can be attempted. If the data must be gone right away, do not count on the group's deletion to
  prevent a recovery.
- **The resource group created by the module** is deleted with every resource in it, including resources Terraform
  does not manage. Azure may add some to the group on its own: a `Failure Anomalies - <Application Insights name>`
  alert rule and an `Application Insights Smart Detection` action group. Anything you added to the group yourself is
  deleted too.
- **With `existing_resource_group_name`**, the module does not delete the group. Resources Azure added to it (see
  above) can stay; delete them yourself if you no longer want them. If your own configuration manages the group (an
  `azurerm_resource_group` in your root module, as in `examples/private_storage`), destroy deletes it with *your*
  `provider "azurerm"` block, whose `features.resource_group.prevent_deletion_if_contains_resources` defaults to
  `true`: while anything Terraform does not manage is left in the group, the provider keeps checking it for up to
  10 minutes (destroy has not hung) and then fails with an error listing those resources. Either delete those
  leftovers and run `terraform destroy` again, or set `prevent_deletion_if_contains_resources = false` in your own
  provider block, as `examples/private_storage/provider.tf` does, if everything in the group may be deleted.
- **With `existing_storage_accounts`**, the module creates no storage, so it deletes none. If your own configuration
  manages those accounts, destroy deletes them, and their data, in the same run; otherwise the data stays and you
  delete it yourself.
- **With `auth_type = "AZURE_FUNCTION_SERVICE_PRINCIPAL"`**, the module's Entra ID app registrations are deleted.
  Entra ID keeps deleted app registrations under "Deleted applications" for 30 days before removing them for good.

Destroy can still fail on settings added outside this module, such as a management lock on the group or a storage
account, a legal hold or immutability policy on a container, an Azure Policy that denies deletes, or a storage account
firewall. The provider deletes the blob container through the storage account's data plane endpoint
(`<account>.blob.core.windows.net`), so network rules added to the account can block the destroy when the machine
running Terraform is not allowed through. The module itself adds no network rules to the storage accounts it creates
(`disable_public_inbound` applies to the Function App only). With `existing_storage_accounts` and private storage, the
same applies to any `azurerm_storage_container` your own configuration manages; `examples/private_storage` creates its
container with `azapi` through the management plane instead. Remove those settings, or run Terraform from a network
that can reach the account, first.

## Inputs

| **Name**                     | **Description**                                                                                                                                                                                                                                                                                                                                                                                                                      | **Type** | **Default**                       |
|------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------|-----------------------------------|
| auth_type                    | The authentication method for Monte Carlo Platform to invoke the agent. `AZURE_FUNCTION_APP_KEY` uses the Function App's host key. `AZURE_FUNCTION_SERVICE_PRINCIPAL` uses OAuth 2.0 client credentials grant with Entra ID.                                                                                                                                                                                                         | string   | AZURE_FUNCTION_APP_KEY            |
| additional_env_vars          | Additional environment variables to set on the agent, as a map of name to value. Advanced/optional; used to enable optional agent features.                                                                                                                                                                                                                                                                                         | map(string) | {}                             |
| disable_public_inbound       | Disable inbound public network access. Setting this to true requires enabling the use of Azure Private Endpoints (Private Link). See details here: https://docs.getmontecarlo.com/docs/azure-private-link                                                                                                                                                                                                                            | bool     | false                             |
| image                        | The image for the agent.                                                                                                                                                                                                                                                                                                                                                                                                             | string   | montecarlodata/agent:latest-azure |
| image_registry               | The container registry host to pull the agent image from, without a scheme (e.g. `myregistry.azurecr.io`). Only read when the agent is created. See "Private image registry".                                                                                                                                                                                                                                                 | string   | docker.io                         |
| image_registry_username      | Username for a private image registry. Requires `image_registry_password`. Cannot be combined with `image_registry_use_managed_identity`.                                                                                                                                                                                                                                                                                             | string   | null                              |
| image_registry_password      | Password (or token) for a private image registry (sensitive). Requires `image_registry_username`. Stored in Terraform state.                                                                                                                                                                                                                                                                                                       | string   | null                              |
| image_registry_use_managed_identity | Pull the agent image with the agent's user-assigned managed identity (e.g. from ACR). The identity needs `AcrPull` on the registry: set `image_registry_acr_id` or grant it yourself (see the `mcd_agent_service_identity_principal_id` output).                                                                                                                                                                          | bool     | false                             |
| image_registry_acr_id        | Resource ID of an Azure Container Registry on which to grant the agent's managed identity `AcrPull`. Requires `image_registry_use_managed_identity = true`. Must be known at plan time (e.g. from a data source).                                                                                                                                                                                                                                                                          | string   | null                              |
| location                     | The Azure location (region) to deploy the agent into.                                                                                                                                                                                                                                                                                                                                                                                | string   | EAST US                           |
| remote_upgradable            | Allow the agent image to be remotely upgraded by Monte Carlo. Note that this sets a lifecycle to ignore any changes in Terraform to fields like the image used after the initial deployment. If not set to 'true' you will be responsible for upgrading the image (e.g. specifying a new tag) for any bug fixes and improvements. Changing this value after initial deployment will replace your agent and require (re)registration. | bool     | true                              |
| subnet_id                    | Optionally connect the agent to a Virtual Network by specifying a subnet. Note that the subnet must already be delegated to "Microsoft.Web/serverFarms" or the deployment will fail. The ID can be retrieved using the command `az network vnet subnet list`.                                                                                                                                                                        | string   | null                              |
| subscription_id              | The ID of the Azure subscription to deploy the agent into; must be known at plan time. Your own provider block does not apply to this module; if not set, the provider falls back to `ARM_SUBSCRIPTION_ID` and then, with Azure CLI authentication, to the CLI's default subscription. Set it when creating the agent; do not change it afterwards. See "Choosing the subscription".                                                                                                                                                 | string   | null                              |
| existing_resource_group_name | Optionally use an existing resource group for the agent. If not specified a new resource group will be created. NOTE: We strongly recommend that you do not share resource groups with other jobs, as Monte Carlo might overwrite existing data.                                                                                                                                                                                     | string   | null                              |
| existing_storage_accounts    | Optionally use existing storage accounts for the agent. If not specified new storage accounts will be created. NOTE: We strongly recommend that you do not share storage accounts with other jobs, as Monte Carlo might overwrite existing data.                                                                                                                                                                                     | object   | null                              |

## Outputs

| **Name**                                | **Description**                                                               |
|-----------------------------------------|-------------------------------------------------------------------------------|
| mcd_agent_function_url                  | The URL for the agent.                                                        |
| mcd_agent_function_name                 | Agent function name.                                                          |
| mcd_agent_resource_group_name           | Agent service resource group.                                                 |
| mcd_agent_service_identity_principal_id | Agent service principal id.                                                   |
| mcd_agent_auth_type                     | The auth type configured for this agent deployment.                           |
| mcd_agent_sp_tenant_id                  | Entra ID tenant ID for service principal auth. Null if using app key auth.    |
| mcd_agent_sp_client_id                  | Caller service principal client ID. Null if using app key auth.               |
| mcd_agent_sp_client_secret              | Caller service principal client secret (sensitive). Null if using app key auth.|
| mcd_agent_sp_audience                   | Function App audience URI for service principal auth. Null if using app key auth.|
| mcd_agent_subscription_id               | The ID of the Azure subscription the agent was deployed into.                 |

## Releases and Development

The README and sample agent in the `examples/agent` directory is a good starting point to familiarize
yourself with using the agent.

Note that all Terraform files must conform to the standards of `terraform fmt` and
the [standard module structure](https://developer.hashicorp.com/terraform/language/modules/develop).
CircleCI will sanity check formatting and for valid tf config files, and run the offline tests in `tests/`
(`terraform test` with mocked providers; needs Terraform >= 1.11 locally, unlike the module itself).
It is also recommended you use Terraform Cloud as a backend.
Otherwise, as normal, please follow Monte Carlo's code guidelines during development and review.

When ready to release simply add a new version tag, e.g. v0.0.42, and push that tag to GitHub.
See additional
details [here](https://developer.hashicorp.com/terraform/registry/modules/publish#releasing-new-versions).

## License

See [LICENSE](LICENSE) for more information.

## Security

See [SECURITY](SECURITY.md) for more information.