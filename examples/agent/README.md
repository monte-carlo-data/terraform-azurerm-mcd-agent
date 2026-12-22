# Agent Sample

This example deploys an Agent.

## Prerequisites

See the Prerequisites subsection in the module.

## Usage

To provision this example and access (test) the agent locally:

```
make exec
```

Note that this convenience command auto-approves the plan, and executes a test request. To review
interactively please use `terraform plan + apply` instead.

The agent goes to `ARM_SUBSCRIPTION_ID` or the Azure CLI's default subscription unless you set the `subscription_id`
variable (e.g. `terraform apply -var subscription_id=<SUBSCRIPTION_ID>`). See "Choosing the subscription" in the module
README.

`make test` looks up the function key with the Azure CLI in its default subscription; if you deployed elsewhere, run
`az account set --subscription <SUBSCRIPTION_ID>` first.

See [here](https://github.com/monte-carlo-data/apollo-agent) for agent usage and docs. You should be able to use any
endpoint as documented.

And don't forget to delete any resources when you're done (e.g. `terraform destroy`).

## Addendum

During development, you might want configure Terraform Cloud as the backend. To do so you can add the following snippet:

```
terraform {
  cloud {
    organization = "<org>"

    workspaces {
      name = "<workspace>"
    }
  }
}
```

This also requires you to execute `terraform login` before initializing. You will also either have to update the
working directory to include the agent module or set the execution mode to "Local".