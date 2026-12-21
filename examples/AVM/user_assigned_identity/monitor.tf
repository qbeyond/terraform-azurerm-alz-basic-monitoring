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
