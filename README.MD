# DabTec Azure infrastructure with Terraform

Engineering walkthrough by Abiodun Ojubanire · Development environment · 3 December 2026

## Project overview

I used Terraform to define an Azure Kubernetes Service (AKS) cluster, an Azure Container Registry (ACR) and a Key Vault in South Africa North. My main constraint was to keep the existing resource group, `abi-southafrica`, and storage account, `abistorage134`, while adding the new services. The storage account is also the intended home for the Terraform state blob.

### How the pieces fit

- The resource group supplies the name and location used by the registry, cluster, vault and storage account. Changing the group name therefore affects several resources.
- The AKS kubelet identity receives `AcrPull` at registry scope so cluster nodes can pull images. The Terraform caller receives `Key Vault Secrets Officer` at vault scope. These are different identities with different jobs.
- Terraform manages the private `tfstate` container. The backend configuration points at the blob `tfstate/terraform.tfstate` in that container.

### What the run established

The initial plan showed 9 additions and 2 destructions. After I corrected the group name and mapped the old storage address to the new one, the reviewed plan showed 7 additions, 2 in-place changes and 0 destructions. The two updates were tags. The seven additions were AKS, ACR, Key Vault, two role assignments, a storage container and a random suffix.

The subsequent apply reached Azure but received HTTP 409 errors for three unregistered resource providers. A successful retry, cluster health check and image pull have yet to be evidenced in this walkthrough. The plan is evidence of the proposed configuration, not proof that workloads ran.

## File guide

Run Terraform from `dabtec-infra/terraform/`. Terraform reads this directory as one root module. The filenames organise the project for people. References between resources establish the dependency order.

- **provider.tf** selects HashiCorp AzureRM, configures `features {}` and reads the current caller through `azurerm_client_config.current`.
- **Variables.tf** declares the project name, existing resource group, region, common tags, ACR SKU, node count, node size, Key Vault SKU input and storage replication type.
- **Local.tf** calculates candidate resource names and generates a five-character suffix. ACR consumes the generated name. The group and storage deliberately use their existing Azure names.
- **Main.tf** binds the Terraform address `azurerm_resource_group.rg` to the group named by `var.resource_group_name`.
- **ACR.tf** defines a Basic registry with `local.acr_name`, enables the admin account and exports the registry name.
- **AKS.tf** defines the system pool, its size and count, a system-assigned identity, and manual node provisioning.
- **Keyvault.tf** declares a Standard vault with RBAC enabled, seven-day soft-delete retention and purge protection disabled.
- **RBAC.tf** grants the two scoped roles. The object ID and scope references connect the assignments to their principals and resources.
- **storage.tf** manages the Standard LRS account and private container, disables anonymous blob access and records the storage resource address move.
- **Backend.tf** identifies the existing account, container and blob key for remote state.
- **Output.tf** exposes the group, region, registry name and endpoint, AKS name and kubelet identity, vault, storage account and container. ACR.tf also exports the registry name under a second output label.
- **.terraform.lock.hcl** records selected provider versions and checksums. At review the versions were AzureRM 5.16.0 and Random 3.9.1. During earlier troubleshooting AzureRM was 5.15.0.

## Preserving the resource group and storage

I kept two naming decisions separate. Terraform's local label identifies an object in code and state. The Azure name identifies the deployed resource. The group must retain both its tracked Terraform address and its Azure name.

```hcl
resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}
```

The project name defaults to `dabtec`. Using `local.rg_name` for this resource would compute `dabtec-rg`. I kept the naming convention in Local.tf but selected the existing group name, `abi-southafrica`, in Main.tf. The other resources read `azurerm_resource_group.rg.name` and `.location`.

### Renaming a Terraform address

I shortened the storage account's Terraform label to `sa` and kept its Azure name `abistorage134`. The following top-level block tells Terraform how to associate the existing state entry with the new address.

```hcl
moved {
  from = azurerm_storage_account.abistorage134
  to   = azurerm_storage_account.sa
}
```

The plan explicitly reported the move. It showed an owner tag being added to the storage account, and environment and owner tags being added to the group. I checked the resource addresses and proposed actions before proceeding.

### Backend dependency

```hcl
backend "azurerm" {
  resource_group_name  = "abi-southafrica"
  storage_account_name = "abistorage134"
  container_name       = "tfstate"
  key                  = "terraform.tfstate"
}
```

This excerpt belongs inside the `terraform` block in Backend.tf. The backend must be reachable during initialisation. For a fresh environment, bootstrap the backend separately. If the container already exists but Terraform proposes creating it, reconcile it with the active state before applying. A local state file alone does not establish which backend a shell is using.

## Compute, registry and identity decisions

### A fixed development pool

```hcl
default_node_pool {
  name       = "default"
  node_count = var.aks_node_count
  vm_size    = var.aks_vm_size
}

node_provisioning_profile {
  mode = "Manual"
}
```

I requested one Standard_D4s_v5 worker in the development configuration. The default pool hosts Kubernetes system workloads. Manual provisioning leaves the pool definition under Terraform control. One worker provides no spare node if it becomes unavailable. Confirm the applicable AKS system-pool minimum, regional SKU availability and quota before deployment. The failed apply did not establish that Azure accepts this pool.

### Registry access from AKS

```hcl
resource "azurerm_role_assignment" "example" {
  principal_id = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  role_definition_name = "AcrPull"
  scope = azurerm_container_registry.acr.id
  skip_service_principal_aad_check = true
}
```

The kubelet needs to retrieve container images. Scoping its permission to the registry avoids granting a role across the entire resource group. The registry uses a sanitised project name and suffix because the Azure registry name accepts alphanumeric characters and must be globally unique. The retained suffix also keeps the name stable across runs using the same state.

### Vault access and configuration follow-up

The saved vault enables `rbac_authorization_enabled = true`. RBAC.tf grants the Terraform caller `Key Vault Secrets Officer` at `azurerm_key_vault.kv.id`. The saved file still contains an access-policy block with no permissions. Removing that redundant block would make the selected authorisation model clearer. The registry admin account remains enabled. Review whether any client needs it once the identity-based pull path is verified.

## Troubleshooting the configuration

### Undeclared input variables

Terraform could not resolve inputs such as `var.tags`. The declarations were one directory above the root module. I moved the entire Variables.tf file beside Main.tf, preserving the declarations. Lesson: declaring an input and using it must happen within the same module boundary, unless values are passed explicitly between modules.

### Undeclared local or resource

`local.rg.name` asked Terraform to look up a local called `rg`. The declared local was `local.rg_name`. Later, I selected `var.resource_group_name` for the existing group. When Main.tf used the resource label `project`, ten references to `azurerm_resource_group.rg` failed. Restoring the declaration label `rg` addressed all ten. In RBAC.tf I also replaced stale `example` references with the actual resource labels `aks`, `acr` and `kv`. Lesson: compare the first declaration with the failing reference before editing every affected file.

### Invalid storage declaration or unsupported argument

I initially wrote `variable "azurerm_storage_account" "sa"`. A resource block creates or manages the object. A variable supplies an input such as the replication type. I changed the declaration to `resource "azurerm_storage_account" "sa"`, pointed the container to `azurerm_storage_account.sa.id` and replaced the unsupported `allow_blob_public_access` argument with `allow_nested_items_to_be_public = false`.

### Invalid ACR name

The expression `"${var.resource_group_name}-acr"` produced `abi-southafrica-acr`, which contains hyphens. I changed ACR.tf to `name = local.acr_name`. A later apply reached Azure with the alphanumeric registry name. A separate registration error then stopped creation.

### Missing AKS provisioning profile

AzureRM 5.15.0 required a separate provisioning profile. Pool scaling arguments had also been placed inside that profile during troubleshooting. I kept the pool size in `default_node_pool` and set `mode = "Manual"` in the sibling `node_provisioning_profile` block. The saved configuration reflects the fixed-node design. The earlier full plan still showed Auto, so a newly generated plan is the relevant check.

## Deployment error and recovery

### Why the plan passed but the apply failed

Azure returned `409 MissingSubscriptionRegistration` when Terraform submitted creation requests for the registry, cluster and vault. The error identified three Azure service namespaces. A plan can calculate proposed changes before Azure evaluates these subscription prerequisites on creation. The Terraform AzureRM plugin and Azure subscription resource-provider registration are distinct.

### Recovery procedure · Git Bash

Confirm the active subscription first. Compare it with the subscription in the error before performing registration. The following is the documented recovery procedure. Its successful execution was not confirmed in the conversation.

```bash
az account show --query "{name:name,id:id}" --output table

for ns in Microsoft.ContainerRegistry Microsoft.ContainerService Microsoft.KeyVault; do
  az provider register --namespace "$ns" --wait || break
  az provider show --namespace "$ns" --query registrationState -o tsv
done
```

Expect Registered for each service. A subscription administrator can register the namespaces if the deployment identity lacks permission. After a partial apply, some of the seven proposed resources may already exist. Terraform needs a fresh plan against the current state.

```bash
cd ~/dabtec-infra/terraform
terraform fmt -check
terraform validate
terraform state list
terraform plan -out=retry.tfplan
terraform show retry.tfplan
```

Review the individual actions. Confirm the existing group and storage are preserved, the intended node provisioning mode appears and the vault uses RBAC. When ready to deploy that reviewed plan, use `terraform apply retry.tfplan`. On a newly checked-out project, initialise with `terraform init` once backend prerequisites are in place. Keep plan files, state, backups, credentials and the .terraform directory out of version control. Retain .terraform.lock.hcl.

## Lessons and verification

- **Read the plan as a change record.** A replacement counts towards both add and destroy totals. The resource-by-resource diff showed why restoring the group name mattered and confirmed the storage address move.
- **Follow the identity through to the resource.** Kubelet access ends at the registry. Secret management ends at the vault. A successful role assignment alone does not prove an application pulled an image or accessed a secret.
- **Distinguish a declared setting from an effective one.** The saved Keyvault.tf hardcodes the Standard SKU despite declaring a key_sku input. Only ACR consumes its generated service name. Changing an unused local or variable has no effect on the deployed resource.
- **Check input normalisation.** Local.tf currently strips characters before lowercasing. The default lowercase project name works. For mixed-case inputs, the improvement below preserves letters before filtering. Review the resulting plan before using it with existing names.

```hcl
# Suggested improvement for Local.tf
name_base = replace(lower(var.project_name), "/[^a-z0-9]/", "")
```

### How to close the project record

Record the registration status, the reviewed retry plan and the final apply summary. After a successful apply, use `terraform output` to check names and endpoints. Verify the intended nodes become Ready and that a workload can pull an image from the registry using the kubelet identity. Verify the intended principal can perform an authorised vault operation. Capture only sanitised results. These checks remain open until performed.

### Source material

The file map and excerpts come from the saved DabTec Terraform root module. The plan counts, address move and 409 errors come from the project chat. Subscription, object and tenant identifiers have been omitted from the examples.

- [HashiCorp — refactor modules with moved blocks](https://developer.hashicorp.com/terraform/language/modules/develop/refactoring)
- [HashiCorp — AzureRM backend](https://developer.hashicorp.com/terraform/language/backend/azurerm)
- [Microsoft Learn — Azure resource provider registration](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/resource-providers-and-types)
- [Microsoft Learn — AKS system node pools](https://learn.microsoft.com/en-us/azure/aks/use-system-pools)


