# Module
[![GitHub tag](https://img.shields.io/github/tag/qbeyond/terraform-module-template.svg)](https://registry.terraform.io/modules/qbeyond/terraform-module-template/provider/latest)
[![License](https://img.shields.io/github/license/qbeyond/terraform-module-template.svg)](https://github.com/qbeyond/terraform-module-template/blob/main/LICENSE)

---

Terraform module to deploy a basic Azure Monitor baseline for a Log Analytics Workspace, including an Action Group, Scheduled Query Alerts, and built-in Data Collection Rules.

## Overview

This module provides a lightweight Azure Monitor baseline for managed workloads.

It focuses on:
- Scheduled Query Alerts v2
- Action Group email notifications
- Built-in Data Collection Rules for VM Insights, Windows Event Logs, and Linux Syslog
- Optional managed identities for alert rules
- Optional additional Data Collection Rules

The module declares Terraform `>= 1.5.0` and AzureRM `>= 3.100.0`. It has been successfully tested with AzureRM 4.x. This does not imply compatibility with every future AzureRM release. The unused AzAPI 1.x provider dependency has been removed.

`log_analytics_workspace` is the required object containing `id`, `name`, `resource_group_name`, `location`, and `workspace_id`.

## VM Insights DCR creation

The Boolean input `create_vm_insights_dcr` controls whether the module creates its own VM Insights DCR:

| Configuration | Behavior |
|---|---|
| Variable omitted | Creates the VM Insights DCR |
| `create_vm_insights_dcr = true` | Creates the VM Insights DCR |
| `create_vm_insights_dcr = false` | Does not create the VM Insights DCR |

The default is `true`, preserving the original standalone deployment behavior.

Set `create_vm_insights_dcr = false` when another Terraform module, such as an Azure Landing Zone Management module, already manages the centralized VM Insights DCR.

### Standalone deployment

In a standalone deployment, omit the variable or set it explicitly:

```hcl
module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"

  log_analytics_workspace = var.log_analytics_workspace
  create_vm_insights_dcr  = true

  active_services = {
    managed_os = true
  }

  email_receivers = [
    {
      name          = "monitoring-team"
      email_address = "monitoring@example.com"
    }
  ]

  tags = var.tags
}
```

Standalone and CAF deployments can create their own VM Insights DCR when required.

When `create_vm_insights_dcr = true`, `vminsights_dcr_id` returns the created DCR resource ID. When it is `false`, the module skips creation and returns `null`.

## Integration with Cloud Adoption Framework (CAF) Landing Zones

CAF-based deployments require Azure Policy configuration to deploy monitoring agents and associate the required monitoring infrastructure. The Azure archetypes and policy resources are maintained in [qbeyond/terraform-azurerm-archetype-lib](https://github.com/qbeyond/terraform-azurerm-archetype-lib).

### Required CAF policy resources

| Policy resource | Azure Policy resource type |
|---|---|
| `QBY-Deploy-AzureMonitorAgent` | `policyDefinitions` |
| `QBY-Deploy-DependencyAgent` | `policyDefinitions` |
| `QBY-Deploy-VM-Monitoring` | `policySetDefinitions` |
| `QBY-Deploy-VM-Monitoring` | `policyAssignments` |

`QBY-Deploy-VM-Monitoring` represents two distinct Azure Policy resources:

- The policy set definition is an initiative that groups the Azure Monitor Agent, Dependency Agent, VM Insights DCR association, and supporting policies.
- The policy assignment assigns that initiative to an Azure scope.

### CAF monitoring responsibilities

- `QBY-Deploy-AzureMonitorAgent` deploys the Azure Monitor Agent extension on eligible Windows and Linux virtual machines, Virtual Machine Scale Sets, and Azure Arc-enabled machines.
- `QBY-Deploy-DependencyAgent` deploys the Dependency Agent extension on eligible Windows and Linux virtual machines, Virtual Machine Scale Sets, and Azure Arc-enabled machines.
- `QBY-Deploy-VM-Monitoring` policy set definition groups the relevant monitoring policies and passes the VM Insights DCR resource ID and effect to the association policies.
- `QBY-Deploy-VM-Monitoring` policy assignment assigns the monitoring initiative to the intended Azure scope.

Deploying the Azure Monitor Agent or Dependency Agent does not automatically associate a VM with a DCR. The CAF policy set definition does include built-in VM Insights DCR association policies for Linux and Windows machines, using the `vmInsightsDcrId` assignment parameter. The consuming CAF Landing Zone must configure the assignment parameter with the correct VM Insights DCR resource ID and DeployIfNotExists effect.

The QBeyond module does not create or assign these CAF policies. The consuming CAF Landing Zone remains responsible for assignment scopes, managed identity permissions, remediation, and the DCR association configuration.

## Integration with Azure Verified Modules (AVM) Landing Zones

AVM-based Landing Zones commonly deploy centralized monitoring infrastructure through the Management AVM. This can include a Log Analytics Workspace, VM Insights DCR, Azure Monitor Agent identity, Azure Policy monitoring assignments, and VM Insights DCR associations. The QBeyond module can reuse this infrastructure without recreating it.

The consuming AVM Landing Zone may also provide managed identities and Azure Policy governance. The QBeyond module integrates with those existing resources rather than duplicating them.

### Required Microsoft ALZ monitoring policy assignments

The consuming AVM Landing Zone must configure these existing Microsoft ALZ monitoring assignments:

| Policy assignment | Intended coverage |
|---|---|
| `Deploy-VM-Monitoring` | Azure Virtual Machines |
| `Deploy-VMSS-Monitoring` | Virtual Machine Scale Sets |
| `Deploy-vmHybr-Monitoring` | Azure Arc-enabled or hybrid servers |

These assignments are part of the consuming Landing Zone's Azure Policy governance. They are not automatically created by the QBeyond module.

The relevant monitoring initiatives must be configured with the correct existing VM Insights DCR resource ID. The assignment names alone do not guarantee that the expected DCR is associated.

### VM Insights DCR Association and Azure Monitor Agent Onboarding

Azure Monitor Agent, the VM Insights DCR, and the DCR association are separate responsibilities:

- The Management AVM creates the centralized VM Insights DCR.
- Azure Policy receives the existing DCR resource ID through `dcrResourceId` and evaluates eligible machines in the assignment scope.
- DeployIfNotExists policies deploy missing monitoring components and create DCR associations.
- AMA uses the associated DCR to determine which telemetry to collect.
- Monitoring data is sent to the configured Log Analytics Workspace.

The process is:

1. The Management AVM creates or owns the VM Insights DCR.
2. The monitoring initiative receives that DCR resource ID through its assignment parameters.
3. Azure Policy evaluates eligible machines.
4. DeployIfNotExists policies deploy missing AMA components and DCR associations.
5. Existing machines may require Azure Policy remediation after assignment.

AMA does not automatically create DCR associations. An association must be created by Azure Policy or another authorized deployment mechanism.

For the AVM `Deploy-VM-Monitoring` assignment, the relevant implementation parameters include:

| Parameter | Example | Purpose |
|---|---|---|
| `bringYourOwnUserAssignedManagedIdentity` | `true` | Reuse an existing user-assigned managed identity |
| `restrictBringYourOwnUserAssignedIdentityToSubscription` | `false` | Permit a cross-subscription identity configuration, subject to permissions |
| `userAssignedIdentityResourceId` | `"<existing-AMA-identity-resource-id>"` | Identify the managed identity |
| `dcrResourceId` | `"<existing-vm-insights-dcr-resource-id>"` | Identify the VM Insights DCR to associate |
| `enableProcessesAndDependencies` | `true` | Legacy dependency-monitoring parameter |
| `scopeToSupportedImages` | `false` | Configure supported-image filtering behavior |
| `effect` | `DeployIfNotExists` | Enable deployment of missing monitoring components |

The following mapping highlights the two critical parameters:

```hcl
dcrResourceId = "<existing-vm-insights-dcr-resource-id>"
effect        = "DeployIfNotExists"
```

These are illustrative parameter values, not a complete policy assignment. Exact parameters depend on the selected initiative version. Legacy parameters such as `enableProcessesAndDependencies` are not mandatory for new deployments. The DeployIfNotExists effect requires appropriate assignment identity permissions and may require remediation for existing machines.

### Required q.beyond AVM monitoring policies

The AVM integration additionally requires the following q.beyond policy assignments, maintained in
[qbeyond/terraform-azurerm-avm-lib-policies-alz](https://github.com/qbeyond/terraform-azurerm-avm-lib-policies-alz):

- `QBY-Assoc-Syslog01`
- `QBY-Assoc-Syslog02`
- `QBY-Assoc-WinEvent`

The intended policy-to-DCR mapping is:

| Policy assignment | Data Collection Rule |
|---|---|
| `QBY-Assoc-WinEvent` | `dcr-prd-win-EventLogBasic-01` |
| `QBY-Assoc-Syslog01` | `dcr-prd-ux-Syslog-01` |
| `QBY-Assoc-Syslog02` | `dcr-prd-ux-Syslog-02` |

The module creates these DCRs. The AVM Landing Zone manages the corresponding policy assignments and must provide each assignment with the correct DCR resource ID. Assignment scopes, permissions, and remediation requirements remain responsibilities of the consuming Landing Zone. The module itself does not create DCR associations.

### Reuse existing AVM resources

In an AVM deployment, configure `create_vm_insights_dcr = false` to prevent duplicate creation of the VM Insights DCR:

```hcl
module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"

  log_analytics_workspace = var.log_analytics_workspace
  create_vm_insights_dcr  = true

  active_services = {
    managed_os = true
  }

  email_receivers = [
    {
      name          = "monitoring-team"
      email_address = "monitoring@example.com"
    }
  ]

  additional_data_collection_rules = {}
  tags = var.tags
}
```

In this configuration:

- The existing ALZ Management AVM retains ownership of its VM Insights DCR.
- QBeyond does not import or modify that DCR.
- Existing Azure Policy assignments can continue managing Azure Monitor Agent deployment and DCR associations.
- QBeyond continues creating monitoring alerts, the Windows Event DCR, Linux Syslog DCRs, and additional DCRs configured through `additional_data_collection_rules`.

Disabling VM Insights DCR creation does not automatically configure Azure Policy assignments or DCR associations. Those associations must remain or be configured externally.

### Realistic AVM Terraform example

The following example reuses a Management AVM Log Analytics Workspace and an existing user-assigned managed identity. It assigns both Log Analytics Reader access to the workspace and Reader access at the root Management Group, disables duplicate VM Insights DCR creation, and preserves the RBAC dependencies.

```hcl
module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"

  count = var.management_resources_enabled ? 1 : 0

  providers = {
    azurerm = azurerm.management
  }

  log_analytics_workspace = {
    id                  = module.management_resources[0].log_analytics_workspace.id
    name                = module.management_resources[0].log_analytics_workspace.name
    resource_group_name = module.management_resources[0].resource_group.name
    location            = module.config.outputs.management_resource_settings.location
    workspace_id        = module.management_resources[0].log_analytics_workspace.workspace_id
  }

  create_vm_insights_dcr = false
  tags                   = local.management_tags

  active_services = {
    active_directory = true
    managed_os       = true
    mssql            = true
  }

  email_receivers = var.monitoring_email_receivers

  alert_rule_identity = {
    type         = "UserAssigned"
    identity_ids = [module.management_resources[0].user_assigned_identity_ids["ama"].id]
  }

  depends_on = [
    azurerm_role_assignment.alert_monitoring_log_reader,
    azurerm_role_assignment.alert_monitoring_reader
  ]
}

data "azurerm_user_assigned_identity" "ama" {
  count    = var.management_resources_enabled ? 1 : 0
  provider = azurerm.management

  name = basename(
    module.management_resources[0].user_assigned_identity_ids["ama"].id
  )

  resource_group_name = module.management_resources[0].resource_group.name
}

resource "azurerm_role_assignment" "alert_monitoring_log_reader" {
  count                = var.management_resources_enabled ? 1 : 0
  provider             = azurerm.management
  scope                = module.management_resources[0].log_analytics_workspace.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = data.azurerm_user_assigned_identity.ama[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "alert_monitoring_reader" {
  count                = var.management_resources_enabled ? 1 : 0
  provider             = azurerm.management
  scope                = data.azurerm_management_group.root.id
  role_definition_name = "Reader"
  principal_id         = data.azurerm_user_assigned_identity.ama[0].principal_id
  principal_type       = "ServicePrincipal"
}
```

This example assumes the consuming root module already defines `module.management_resources`, `module.config`, `azurerm.management`, `data.azurerm_management_group.root`, `var.management_resources_enabled`, `local.management_tags`, and `var.monitoring_email_receivers`. These are not universal AVM interfaces; they belong to this example's root-module architecture.

Email receivers use the existing variable structure:

```hcl
variable "monitoring_email_receivers" {
  description = "Approved email receivers for the QBeyond Basic Monitoring action group. An empty list leaves email notifications unconfigured."

  type = list(object({
    name                    = string
    email_address           = string
    use_common_alert_schema = optional(bool, true)
  }))

  default = []
}
```

Addresses in examples should be treated as placeholders. Approved recipients must be configured before notifications are enabled.

## Resource ownership and DCR responsibilities

### CAF integration

- CAF archetypes and policies manage monitoring onboarding.
- QBeyond Basic Monitoring provides alerting and DCR definitions.
- DCR associations and agent deployment depend on the configured CAF policies.

### AVM integration

- Management AVM: owns the centralized Log Analytics Workspace and existing management monitoring infrastructure.
- Existing VM Insights DCR: remains owned by the Management AVM when `create_vm_insights_dcr = false`.
- Microsoft ALZ monitoring policies: support onboarding for Azure VMs, VMSS, and hybrid resources.
- q.beyond AVM policies: support associations for Windows Event, Linux Syslog-01, and Linux Syslog-02 DCRs.
- QBeyond Basic Monitoring: creates Scheduled Query Alerts, the Action Group, the Windows Event DCR, Linux Syslog DCRs, and additional configured DCRs.

Defining a DCR does not automatically associate it with a monitored machine.

| DCR | Responsibility |
|---|---|
| VM Insights DCR | Created by QBeyond by default; optionally skipped in AVM environments |
| Windows Event DCR | Created by QBeyond |
| Linux Syslog-01 DCR | Created by QBeyond |
| Linux Syslog-02 DCR | Created by QBeyond |
| Additional DCRs | Created when configured with `additional_data_collection_rules` |

The module does not automatically associate these DCRs with VMs. DCR associations must be managed externally, for example through Azure Policy.

The module exposes:

- `windows_dcr_ids`: the Windows Event DCR ID.
- `linux_dcr_ids`: the Linux Syslog-01 and Syslog-02 DCR IDs.
- `vminsights_dcr_id`: the module-created VM Insights DCR ID, or `null` when creation is disabled.
- `scheduled_query_rules_v2`: the created Scheduled Query Alert V2 resources.
- `action_group_id`: the created Action Group ID.

When `create_vm_insights_dcr = true`, `vminsights_dcr_id` returns the created DCR resource ID. When `create_vm_insights_dcr = false`, it returns `null`. Callers using an existing AVM-managed DCR should obtain its ID from the owning AVM module or another authoritative source.

## Terraform state compatibility

The module contains a `moved` block that supports migrating the existing VM Insights resource address:

- From `azurerm_monitor_data_collection_rule.vm_insight`
- To `azurerm_monitor_data_collection_rule.vm_insight[0]`

This migration preserves the existing standalone resource address and state ownership while introducing the conditional `count` argument.

If an existing deployment changes from VM Insights DCR creation to reuse mode, review the Terraform plan carefully. Setting `create_vm_insights_dcr = false` disables configuration of the module-managed DCR and may propose deleting the existing module-managed resource. Disabling creation does not automatically remove a resource safely from Terraform state; use a separate migration procedure if the DCR must be preserved.

> Note:
> The content below is autogenerated by terraform-docs. Do not edit the section between the markers manually.

<!-- BEGIN_TF_DOCS -->
# Usage

## Example with AVM System Assigned Identity

```hcl
############################################
# QBeyond Basic Monitoring
# AVM + System-Assigned Managed Identity
############################################

module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"
  version = "1.2.0"

  providers = {
    azurerm = azurerm.management
  }

  # Reuse the existing AVM Log Analytics Workspace.

  log_analytics_workspace = {
    id                  = module.management_resources[0].log_analytics_workspace.id
    name                = module.management_resources[0].log_analytics_workspace.name
    resource_group_name = module.management_resources[0].resource_group.name
    location            = module.config.outputs.management_resource_settings.location
    workspace_id        = module.management_resources[0].log_analytics_workspace.workspace_id
  }

  # VM Insights DCR is already managed by AVM.
  # Prevent duplicate creation.

  create_vm_insights_dcr = false

  # Existing management resource tags.

  tags = local.management_tags

  # Windows monitoring services.

  active_services = {
    active_directory = true
    managed_os       = true
    mssql            = true
  }

  # Approved email receivers.

  email_receivers = [
    {
      name          = "ITTeam"
      email_address = "it@business.com"
    }
  ]

  # Each scheduled query alert receives
  # its own System-Assigned Managed Identity.

  alert_rule_identity = {
    type = "SystemAssigned"
  }
}


############################################
# Log Analytics Reader
# For each Scheduled Query Alert identity
############################################

resource "azurerm_role_assignment" "monitoring_smi_log_reader" {
  provider             = azurerm.management
  for_each             = module.alz-basic-monitoring.scheduled_query_rules_v2
  scope                = module.management_resources[0].log_analytics_workspace.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = each.value.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}


############################################
# Management Group Reader
# For Azure Resource Graph discovery
############################################

resource "azurerm_role_assignment" "monitoring_smi_reader" {
  provider             = azurerm.management
  for_each             = module.alz-basic-monitoring.scheduled_query_rules_v2
  scope                = data.azurerm_management_group.root.id
  role_definition_name = "Reader"
  principal_id         = each.value.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}
```

## Example with AVM User Assigned Identity

```hcl
############################################
# Existing AMA Managed Identity
############################################

data "azurerm_user_assigned_identity" "ama" {
  provider = azurerm.management

  name = basename(
    module.management_resources[0].user_assigned_identity_ids["ama"].id
  )

  resource_group_name = module.management_resources[0].resource_group.name
}


############################################
# Monitoring Identity Permissions
############################################

# Allow the monitoring identity to query
# the existing Log Analytics Workspace.

resource "azurerm_role_assignment" "alert_monitoring_log_reader" {
  provider = azurerm.management

  scope = module.management_resources[0].log_analytics_workspace.id

  role_definition_name = "Log Analytics Reader"
  principal_id         = data.azurerm_user_assigned_identity.ama[0].principal_id
  principal_type       = "ServicePrincipal"
}


# Allow the monitoring identity to discover
# resources across the Landing Zone hierarchy.

resource "azurerm_role_assignment" "alert_monitoring_reader" {
  provider = azurerm.management

  scope = data.azurerm_management_group.root.id

  role_definition_name = "Reader"
  principal_id         = data.azurerm_user_assigned_identity.ama[0].principal_id
  principal_type       = "ServicePrincipal"
}


############################################
# QBeyond Basic Monitoring
############################################

module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"
  version = "1.2.0"

  providers = {
    azurerm = azurerm.management
  }

  # Reuse the existing AVM Log Analytics Workspace.

  log_analytics_workspace = {
    id                  = module.management_resources[0].log_analytics_workspace.id
    name                = module.management_resources[0].log_analytics_workspace.name
    resource_group_name = module.management_resources[0].resource_group.name
    location            = module.config.outputs.management_resource_settings.location
    workspace_id        = module.management_resources[0].log_analytics_workspace.workspace_id
  }

  # The Landing Zone already manages the VM Insights DCR.
  # Disable duplicate creation.

  create_vm_insights_dcr = false

  # Apply the existing management resource tags.

  tags = local.management_tags

  # Enable monitoring for selected Windows services.

  active_services = {
    active_directory = true
    managed_os       = true
    mssql            = true
  }

  # Approved monitoring notification recipients.

  email_receivers = [
    {
      name          = "ITTeam"
      email_address = "it@business.com"
    }
  ]

  # Reuse the existing AMA user-assigned identity
  # for scheduled-query alert execution.

  alert_rule_identity = {
    type = "UserAssigned"

    identity_ids = [
      module.management_resources[0].user_assigned_identity_ids["ama"].id
    ]
  }

  # Ensure required RBAC assignments exist
  # before creating the monitoring alerts.

  depends_on = [
    azurerm_role_assignment.alert_monitoring_log_reader,
    azurerm_role_assignment.alert_monitoring_reader
  ]
}
```

## Example with CAF System Assigned Identity

```hcl
locals {
  subscription_id_management = "subscription_id"
  default_location           = "germanywestcentral"
  automation_account_name    = "aac-Management-Management-prd-01"
  management_rg_name         = "rg-Management-prd-01"
  management_law_name        = "law-CLIENT_NAME-Management-Managment-01"
  management_group_id        = "alz"

  tags = {
    environment = "prd"
  }

}

# CAF Module Outputs
locals {
  law_output  = module.caf.azurerm_log_analytics_workspace["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.OperationalInsights/workspaces/${local.management_law_name}"]
  rg_output   = module.caf.azurerm_resource_group["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}"]
  aac_output  = module.caf.azurerm_automation_account["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.Automation/automationAccounts/${local.automation_account_name}"]
  lals_output = module.caf.azurerm_log_analytics_linked_service["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.OperationalInsights/workspaces/${local.management_law_name}/linkedServices/Automation"]
}

locals {
  active_services = {
    managed_os = true
  }
}

module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"
  version = "1.2.0"

  log_analytics_workspace = local.law_output
  tags                    = local.tags
  active_services         = local.active_services
  
  alert_rule_identity = {
    type = "SystemAssigned"
  }

  email_receivers = [
    {
      name          = "ITTeam"
      email_address = "it@business.com"
    }
  ]

  additional_queries = {
    "alr-prd-unix_heartbeat_time_generated-01" : {
      description                       = "Alert when filesystem of Windows runs out of space"
      query_path                        = "${path.module}/queries/unix_heartbeat_time_generated.kusto"
      time_window                       = "P2D"
      frequency                         = "PT5M"
      query_time_range_override         = "P2D"
      mute_actions_after_alert_duration = "P1D"
    }
  }
}

resource "azurerm_role_assignment" "monitoring_law_reader" {
  for_each             = module.alz-basic-monitoring.scheduled_query_rules_v2
  scope                = local.law_output.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = try(each.value.identity[0].principal_id, null)
}

resource "azurerm_role_assignment" "monitoring_reader" {
  for_each             = module.alz-basic-monitoring.scheduled_query_rules_v2
  scope                = local.law_output.id
  role_definition_name = "Reader"
  principal_id         = try(each.value.identity[0].principal_id, null)
}
```

## Example with CAF User Assigned Identity

```hcl
locals {
  subscription_id_management = "subscription_id"
  default_location           = "germanywestcentral"
  automation_account_name    = "aac-Management-Management-prd-01"
  management_rg_name         = "rg-Management-prd-01"
  management_law_name        = "law-CLIENT_NAME-Management-Managment-01"
  management_group_id        = "alz"

  tags = {
    environment = "prd"
  }
}

# CAF Module Outputs
locals {
  law_output  = module.caf.azurerm_log_analytics_workspace["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.OperationalInsights/workspaces/${local.management_law_name}"]
  rg_output   = module.caf.azurerm_resource_group["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}"]
  aac_output  = module.caf.azurerm_automation_account["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.Automation/automationAccounts/${local.automation_account_name}"]
  lals_output = module.caf.azurerm_log_analytics_linked_service["management"]["/subscriptions/${local.subscription_id_management}/resourceGroups/${local.management_rg_name}/providers/Microsoft.OperationalInsights/workspaces/${local.management_law_name}/linkedServices/Automation"]
}

locals {
  active_services = {
    managed_os = true
  }
}

resource "azurerm_user_assigned_identity" "monitoring_umi" {
  name                = "umi-prd-ManagementMonitoring-01"
  location            = local.default_location
  resource_group_name = local.rg_output.name
}

resource "azurerm_role_assignment" "alert_monitoring_log_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = azurerm_user_assigned_identity.monitoring_umi.principal_id
}

resource "azurerm_role_assignment" "alert_monitoring_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.monitoring_umi.principal_id
}

module "alz-basic-monitoring" {
  source  = "qbeyond/alz-basic-monitoring/azurerm"
  version = "1.2.0"

  log_analytics_workspace = local.law_output
  tags                    = local.tags
  active_services         = local.active_services
  
  alert_rule_identity = {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.monitoring_umi.principal_id] # umi-prd-ManagementMonitoring-01 (Object ID)
  }

  email_receivers = [
    {
      name          = "ITTeam"
      email_address = "it@business.com"
    }
  ]
}
```

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >=1.5.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 3.100.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_log_analytics_workspace"></a> [log\_analytics\_workspace](#input\_log\_analytics\_workspace) | <pre>Log Analytics Worksapce that all VMs are connected to for monitoring.<br/>{<br/>  id                  = ID of the Log Analytics Workspace.<br/>  name                = Name of the Log Analytics Workspace.<br/>  resource_group_name = Resource group name of the Log Analytics Workspace.<br/>  location            = Location of the Log Analytics Workspace.<br/>  workspace_id        = Workspace ID of the Log Analytics Workspace.<br/>}</pre> | <pre>object({<br/>    id                  = string<br/>    name                = string<br/>    resource_group_name = string<br/>    location            = string<br/>    workspace_id        = string<br/>  })</pre> | n/a | yes |
| <a name="input_active_services"></a> [active\_services](#input\_active\_services) | <pre>Services to receive event monitoring.<br/>{<br/>  active_directory = Enable monitoring for Azure AD.<br/>  managed_os       = Enable monitoring for Managed OS.<br/>  mssql            = Enable monitoring for Azure SQL and SQL on VMs.<br/>}</pre> | <pre>object({<br/>    active_directory = optional(bool, false)<br/>    managed_os       = optional(bool, false)<br/>    mssql            = optional(bool, false)<br/>  })</pre> | `{}` | no |
| <a name="input_additional_data_collection_rules"></a> [additional\_data\_collection\_rules](#input\_additional\_data\_collection\_rules) | <pre>Additional data collection rules to create.<br/>{<br/>  name        = Name of the data collection rule.<br/>  kind        = Kind of the data collection rule. Possible values are "Linux" and "Windows". Default is "Linux".<br/>  description = Description of the data collection rule.<br/>  tags        = Tags to assign to the data collection rule.<br/><br/>  destinations = {<br/>    azure_monitor_metrics = {<br/>      name = Name of the Azure Monitor Metrics destination.<br/>    }<br/>    event_hub = {<br/>      name         = Name of the Event Hub destination.<br/>      event_hub_id = Resource ID of the Event Hub namespace.<br/>    }<br/>    event_hub_direct = {<br/>      name         = Name of the Event Hub Direct destination.<br/>      event_hub_id = Resource ID of the Event Hub namespace.<br/>    }<br/>    log_analytics = {<br/>      name                  = Name of the Log Analytics destination.<br/>      workspace_resource_id = Resource ID of the Log Analytics workspace.<br/>    }<br/>    monitor_account = {<br/>      name               = Name of the Monitor Account destination.<br/>      monitor_account_id = Resource ID of the Monitor Account.<br/>    }<br/>    storage_blob = {<br/>      name               = Name of the Storage Blob destination.<br/>      storage_account_id = Resource ID of the Storage Account.<br/>      container_name     = Name of the Blob container.<br/>    }<br/>    storage_blob_direct = {<br/>      name               = Name of the Storage Blob Direct destination.<br/>      storage_account_id = Resource ID of the Storage Account.<br/>      container_name     = Name of the Blob container.<br/>    }<br/>    storage_table_direct = {<br/>      name               = Name of the Storage Table Direct destination.<br/>      storage_account_id = Resource ID of the Storage Account.<br/>      table_name         = Name of the Table.<br/>    }<br/>  }<br/><br/>  data_sources = {<br/>    data_import = {<br/>      event_hub_data_sources = [<br/>        {<br/>          name           = Name of the Event Hub data source.<br/>          stream         = Stream to which data will be sent. E.g. "Microsoft-Event".<br/>          consumer_group = Consumer group for the Event Hub.<br/>        }<br/>      ]<br/>    }<br/><br/>    extension = [<br/>      {<br/>        extension_name = Name of the extension. E.g. "DependencyAgent".<br/>        name           = Name of the data source.<br/>        streams        = List of streams to which data will be sent. E.g. ["Microsoft-ServiceMap"].<br/>      }<br/>    ]<br/><br/>    iis_log = [<br/>      {<br/>        name            = Name of the IIS log data source.<br/>        streams         = List of streams to which data will be sent. E.g. ["Microsoft-IISLog"].<br/>        log_directories = List of directories where IIS logs are located.<br/>      }<br/>    ]<br/>    log_file = [<br/>      {<br/>        name          = Name of the log file data source.<br/>        streams       = List of streams to which data will be sent. E.g. ["Microsoft-WindowsEvent"].<br/>        file_patterns = List of file patterns to include. E.g. ["/var/log/syslog*"].<br/>        format        = Format of the log file. E.g. "Syslog", "JSON", "CEF".<br/>      }<br/>    ]<br/><br/>    performance_counter = [<br/>      {<br/>        name                          = Name of the performance counter data source.<br/>        streams                       = List of streams to which data will be sent. E.g. ["Microsoft-InsightsMetrics"].<br/>        counter_specifiers            = List of performance counter specifiers.<br/>        sampling_frequency_in_seconds = Sampling frequency in seconds.<br/>      }<br/>    ]<br/><br/>    platform_telemetry = [<br/>      {<br/>        name    = Name of the platform telemetry data source.<br/>        streams = List of streams to which data will be sent. E.g. ["Microsoft-PlatformTelemetry"].<br/>      }<br/>    ]<br/><br/>    prometheus_forwarder = [<br/>      {<br/>        name    = Name of the Prometheus forwarder data source.<br/>        streams = List of streams to which data will be sent. E.g. ["Microsoft-PrometheusMetrics"].<br/>      }<br/>    ]<br/><br/>    syslog = [<br/>      {<br/>        name           = Name of the syslog data source.<br/>        streams        = List of streams to which data will be sent. E.g. ["Microsoft-Syslog"].<br/>        facility_names = List of facility names to include. E.g. ["auth", "cron"].<br/>        log_levels     = List of log levels to include. E.g. ["emerg", "alert", "crit", "err"].<br/>      }<br/>    ]<br/><br/>    windows_event_log = [<br/>      {<br/>        name           = Name of the Windows event log data source.<br/>        streams        = List of streams to which data will be sent. E.g. ["Microsoft-Event"].<br/>        x_path_queries = List of XPath queries to filter events.<br/>      }<br/>    ]<br/><br/>    windows_firewall_log = [<br/>      {<br/>        name    = Name of the Windows firewall log data source.<br/>        streams = List of streams to which data will be sent. E.g. ["Microsoft-WindowsFirewall"].<br/>      }<br/>    ]<br/>  }<br/><br/>  data_flow = [<br/>    {<br/>      streams      = List of streams to route. E.g. ["Microsoft-Event"].<br/>      destinations = List of destination names to which data will be sent.<br/>      built_in_transform = Built-in transform to apply to the input stream.<br/>      transform_kql = KQL query that transform the input stream. Used instead of "built_in_transform"<br/>      output_stream = Name of the output stream after the transform.<br/>    }<br/>  ]<br/><br/>  identity = {<br/>    type         = Type of managed identity. Possible values are "SystemAssigned", "UserAssigned" and "SystemAssigned, UserAssigned".<br/>    identity_ids = List of user assigned identity IDs if type includes "UserAssigned".<br/>  }<br/>}</pre> | <pre>map(object({<br/>    name        = string<br/>    kind        = optional(string)<br/>    description = optional(string)<br/>    tags        = optional(map(string), {})<br/><br/>    destinations = object({<br/>      azure_monitor_metrics = optional(object({ name = string }), null)<br/>      event_hub             = optional(object({ name = string, event_hub_id = string }), null)<br/>      event_hub_direct      = optional(object({ name = string, event_hub_id = string }), null)<br/>      log_analytics         = optional(object({ name = string, workspace_resource_id = string }), null)<br/>      monitor_account       = optional(object({ name = string, monitor_account_id = string }), null)<br/>      storage_blob          = optional(object({ name = string, storage_account_id = string, container_name = string }), null)<br/>      storage_blob_direct   = optional(object({ name = string, storage_account_id = string, container_name = string }), null)<br/>      storage_table_direct  = optional(object({ name = string, storage_account_id = string, table_name = string }), null)<br/>    })<br/><br/>    data_sources = optional(object({<br/>      data_import = optional(object({<br/>        event_hub_data_sources = object({<br/>          name           = string<br/>          stream         = string<br/>          consumer_group = optional(string)<br/>        })<br/>      }), null)<br/><br/>      extension = optional(list(object({<br/>        extension_name     = string<br/>        name               = string<br/>        streams            = list(string)<br/>        extension_json     = optional(string)<br/>        input_data_sources = optional(list(string))<br/>      })), [])<br/><br/>      iis_log = optional(list(object({<br/>        name            = string<br/>        streams         = list(string)<br/>        log_directories = optional(list(string))<br/>      })), [])<br/><br/>      log_file = optional(list(object({<br/>        name          = string<br/>        streams       = list(string)<br/>        file_patterns = list(string)<br/>        format        = string<br/>      })), [])<br/><br/>      performance_counter = optional(list(object({<br/>        name                          = string<br/>        streams                       = list(string)<br/>        counter_specifiers            = list(string)<br/>        sampling_frequency_in_seconds = number<br/>      })), [])<br/><br/>      platform_telemetry = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/>      })), [])<br/><br/>      prometheus_forwarder = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/>      })), [])<br/><br/>      syslog = optional(list(object({<br/>        name           = string<br/>        streams        = list(string)<br/>        facility_names = list(string)<br/>        log_levels     = list(string)<br/>      })), [])<br/><br/>      windows_event_log = optional(list(object({<br/>        name           = string<br/>        streams        = list(string)<br/>        x_path_queries = list(string)<br/>      })), [])<br/><br/>      windows_firewall_log = optional(list(object({<br/>        name    = string<br/>        streams = list(string)<br/>      })), [])<br/>    }), {})<br/><br/>    data_flow = list(object({<br/>      streams            = list(string)<br/>      destinations       = list(string)<br/>      output_stream      = optional(string)<br/>      built_in_transform = optional(string)<br/>      transform_kql      = optional(string)<br/>    }))<br/><br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string), [])<br/>    }), null)<br/>  }))</pre> | `{}` | no |
| <a name="input_additional_queries"></a> [additional\_queries](#input\_additional\_queries) | <pre>List of additional alert rule queries to create with a file path, description and time_window.<br/>{<br/>  "query_path"                        = Path to the kusto query file.<br/>  "description"                       = Description of the alert rule.<br/>  "time_window"                       = Time window for the alert rule,                                e.g. "PT5M", "P1D",                           "P2D".<br/>  "frequency"                         = Frequency of evaluation,                                       e.g. "PT5M", "PT15M".<br/>  "non_productive"                    = If true,                                                       the alert will use the non productive action group.<br/>  "display_name"                      = Optional display name for the alert rule. If not set,          the resource name will be used.<br/>  "query_time_range_override"         = Optional time range override for the query,                    e.g. "P1D",  "P2D". If not set,               the time_window will be used.<br/>  "enabled"                           = Optional If the rule is enabled. Default is true.<br/>  "severity"                          = Optional Severity of the alert rule. Default is 0.<br/>  "skip_query_validation"             = Optional If true,                                              the query validation will be skipped. Default is true.<br/>  "target_resource_types"             = Optional List of resource types to target. If not set,         the default resource types will be used.<br/>  "mute_actions_after_alert_duration" = Optional duration to mute actions after an alert is triggered, e.g. "PT1H", "P1D". Possible values are PT5M, PT10M, PT15M, PT30M, PT45M, PT1H, PT2H, PT3H, PT4H, PT5H, PT6H, P1D and P2D.<br/>  "include_failing_periods"           = Optional object to include failing periods in the alert rule.<br/>    {<br/>      minimum_failing_periods_to_trigger_alert = number of failing periods to trigger the alert.<br/>      number_of_evaluation_periods             = number of evaluation periods to consider.<br/>    }<br/><br/>  "identity"   = Optional object to include a managed identity in the additional query.<br/>    {<br/>      type = managed identity type (UserAssigned or SystemAssigned)<br/>      identity_ids             = An optional list with the ids of the managed identity we want to associate.<br/>    }<br/>}</pre> | <pre>map(object({<br/>    query_path                        = optional(string)<br/>    description                       = optional(string)<br/>    time_window                       = optional(string)<br/>    frequency                         = optional(string)<br/>    non_productive                    = optional(bool, false)<br/>    display_name                      = optional(string)<br/>    query_time_range_override         = optional(string)<br/>    enabled                           = optional(bool)<br/>    severity                          = optional(number)<br/>    skip_query_validation             = optional(bool)<br/>    target_resource_types             = optional(list(string))<br/>    mute_actions_after_alert_duration = optional(string)<br/>    include_failing_periods = optional(object({<br/>      minimum_failing_periods_to_trigger_alert = number<br/>      number_of_evaluation_periods             = number<br/>    }))<br/><br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string), [])<br/>    }), null)<br/>  }))</pre> | `{}` | no |
| <a name="input_alert_rule_identity"></a> [alert\_rule\_identity](#input\_alert\_rule\_identity) | Managed Identity for the scheduled query alert rules.<br/>- type: "SystemAssigned" or "UserAssigned"<br/>- identity\_ids: Azure resource IDs of User Assigned Identities. Required only when type is "UserAssigned".<br/><br/>Set to null to deploy alert rules without a managed identity. | <pre>object({<br/>    type         = string<br/>    identity_ids = optional(list(string), [])<br/>  })</pre> | `null` | no |
| <a name="input_create_vm_insights_dcr"></a> [create\_vm\_insights\_dcr](#input\_create\_vm\_insights\_dcr) | Whether to create the VM Insights DCR. Set to false when the DCR is already managed by an Azure Landing Zone. | `bool` | `true` | no |
| <a name="input_email_receivers"></a> [email\_receivers](#input\_email\_receivers) | Email recipient list for the Action Group. Each item must include a unique name and email address. | <pre>list(object({<br/>    name                    = string<br/>    email_address           = string<br/>    use_common_alert_schema = optional(bool, true)<br/>  }))</pre> | `[]` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags that will be assigned to all resources. | `map(string)` | `{}` | no |
## Outputs

| Name | Description |
|------|-------------|
| <a name="output_action_group_id"></a> [action\_group\_id](#output\_action\_group\_id) | The id of the action group created for the event pipeline. |
| <a name="output_linux_dcr_ids"></a> [linux\_dcr\_ids](#output\_linux\_dcr\_ids) | Map of DCRs and their resource IDs that should be associated to linux VMs. |
| <a name="output_scheduled_query_rules_v2"></a> [scheduled\_query\_rules\_v2](#output\_scheduled\_query\_rules\_v2) | A map of the Scheduled Query Rule Alert V2 resources. Contains the full configuration for each alert, including the rendered KQL queries, action groups, and evaluation settings. |
| <a name="output_vminsights_dcr_id"></a> [vminsights\_dcr\_id](#output\_vminsights\_dcr\_id) | Resource ID of the VM Insights DCR created by this module, or null when creation is disabled. |
| <a name="output_windows_dcr_ids"></a> [windows\_dcr\_ids](#output\_windows\_dcr\_ids) | Map of DCRs and their resource IDs that should be associated to windows VMs. |


    # Resource types

    | Type | Used |
    |------|------|
      | [azurerm_monitor_action_group](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_action_group) | 1 |
      | [azurerm_monitor_data_collection_rule](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | 5 |
      | [azurerm_monitor_scheduled_query_rules_alert_v2](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_scheduled_query_rules_alert_v2) | 1 |

    **`Used` only includes resource blocks.** `for_each` and `count` meta arguments, as well as resource blocks of modules are not considered.
  
## Modules

No modules.


    # Resources by Files

      ## data_collection_rules.tf

      | Name | Type |
      |------|------|
          | [azurerm_monitor_data_collection_rule.additional_data_collection_rules](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
          | [azurerm_monitor_data_collection_rule.event_log](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
          | [azurerm_monitor_data_collection_rule.syslog](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
          | [azurerm_monitor_data_collection_rule.syslog_notice](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
          | [azurerm_monitor_data_collection_rule.vm_insight](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |

      ## main.tf

      | Name | Type |
      |------|------|
          | [azurerm_monitor_action_group.eventnotification](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_action_group) | resource |
          | [azurerm_monitor_scheduled_query_rules_alert_v2.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_scheduled_query_rules_alert_v2) | resource |
          | [azurerm_subscription.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/subscription) | data source |
  
<!-- END_TF_DOCS -->

## Contribute

Please use Pull Requests to contribute.

When a new feature or fix is ready to be released, create a new GitHub release and adhere to [Semantic Versioning 2.0.0](https://semver.org/lang/de/spec/v2.0.0.html).