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
