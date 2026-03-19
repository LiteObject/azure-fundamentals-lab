# Lab 7: RBAC and Managed Identities

## Understanding Azure RBAC and Managed Identities
Azure Role-Based Access Control (RBAC) provides fine-grained access management for Azure resources. Managed Identities eliminate the need for credentials in code by providing Azure services with automatically managed identities in Microsoft Entra ID. Together, they are Azure's equivalent of AWS IAM.

## Learning Objectives
By the end of this lab, you will:
- Understand Azure RBAC roles and assignments
- Create and use User-Assigned Managed Identities
- Implement least-privilege access principles
- Create custom role definitions
- Configure diagnostic settings for audit logging
- Integrate RBAC with resources from previous labs

## Prerequisites
- Completed [Lab 6: Azure Blob Storage](lab-06-blob-storage.md)
- Understanding of identity and access control concepts

## Cost Information
**Estimated Additional Monthly Cost: $0**
- RBAC and Managed Identities are free
- Azure Activity Log is free for 90 days
- Log Analytics (if used for auditing): ~$2.76/GB ingested

## Architecture Overview
This lab adds comprehensive identity and access management:
- User-Assigned Managed Identities for different workloads
- RBAC role assignments following least-privilege
- Custom role definitions for application-specific needs
- Activity Log configuration for audit trails

```mermaid
graph TB
    subgraph RG["Resource Group"]
        subgraph IAM["Identity & Access Management"]
            AppID["App Identity"]
            OpsID["Ops Identity"]
            CR["Custom Role"]
        end

        VMSS["VM Scale Set"]
        SA["Blob Storage"]
        KV["Key Vault"]
        MySQL[("MySQL Server")]

        subgraph Audit["Audit Trail"]
            AL["Activity Log"]
            LA["Log Analytics"]
        end
    end

    AppID -->|Storage Blob Data Contributor| SA
    AppID -->|Key Vault Secrets User| KV
    OpsID -->|Reader| RG
    CR -->|custom permissions| RG
    AppID -.->|assigned to| VMSS
    AL --> LA

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class AppID,OpsID,CR,AL,LA new
    class VMSS,SA,KV,MySQL existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Managed Identities

**Add to your `main.tf`:**

```hcl
# =============================================================================
# MANAGED IDENTITIES
# =============================================================================

# Application identity — for VMs/VMSS that need storage + database access
resource "azurerm_user_assigned_identity" "app_identity" {
  name                = "${var.project_name}-app-identity"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  tags = {
    Name    = "${var.project_name}-app-identity"
    Purpose = "Application workload identity"
  }
}

# Monitoring identity — for services that collect metrics and logs
resource "azurerm_user_assigned_identity" "monitoring_identity" {
  name                = "${var.project_name}-monitoring-identity"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  tags = {
    Name    = "${var.project_name}-monitoring-identity"
    Purpose = "Monitoring and observability"
  }
}
```

## RBAC Role Assignments

**Add to your `main.tf`:**

```hcl
# =============================================================================
# RBAC ROLE ASSIGNMENTS
# =============================================================================

# --- Application Identity Roles ---

# Storage: Blob Data Contributor (read/write blobs)
resource "azurerm_role_assignment" "app_blob_contributor" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.app_identity.principal_id
}

# Database: Reader on the resource group (for discovery)
resource "azurerm_role_assignment" "app_rg_reader" {
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.app_identity.principal_id
}

# Key Vault: Secrets User (read secrets for DB connection strings)
resource "azurerm_role_assignment" "app_keyvault_reader" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app_identity.principal_id
}

# --- Monitoring Identity Roles ---

# Monitoring: Monitoring Reader (read metrics and diagnostic settings)
resource "azurerm_role_assignment" "monitoring_reader" {
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Monitoring Reader"
  principal_id         = azurerm_user_assigned_identity.monitoring_identity.principal_id
}

# Monitoring: Log Analytics Reader
resource "azurerm_role_assignment" "monitoring_log_reader" {
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = azurerm_user_assigned_identity.monitoring_identity.principal_id
}
```

## Custom Role Definition

**Add to your `main.tf`:**

```hcl
# =============================================================================
# CUSTOM ROLE DEFINITION
# =============================================================================

data "azurerm_subscription" "current" {}

# Custom role: Application Operator
# Combines specific permissions needed by the application
resource "azurerm_role_definition" "app_operator" {
  name        = "${var.project_name}-app-operator"
  scope       = data.azurerm_subscription.current.id
  description = "Custom role for application operations - read VMs, manage blobs, read Key Vault secrets"

  permissions {
    actions = [
      # Read compute resources
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachineScaleSets/read",
      "Microsoft.Compute/virtualMachineScaleSets/virtualMachines/read",

      # Read networking
      "Microsoft.Network/loadBalancers/read",
      "Microsoft.Network/virtualNetworks/read",

      # Read monitoring data
      "Microsoft.Insights/metrics/read",
      "Microsoft.Insights/diagnosticSettings/read",
    ]

    not_actions = []

    data_actions = [
      # Blob read/write
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read",
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/write",
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/delete",

      # Key Vault secrets read
      "Microsoft.KeyVault/vaults/secrets/getSecret/action",
    ]

    not_data_actions = []
  }

  assignable_scopes = [
    data.azurerm_subscription.current.id
  ]
}

# Assign custom role to application identity
resource "azurerm_role_assignment" "app_operator_assignment" {
  scope              = azurerm_resource_group.main.id
  role_definition_id = azurerm_role_definition.app_operator.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.app_identity.principal_id
}
```

## Activity Log and Diagnostic Settings

**Add to your `main.tf`:**

```hcl
# =============================================================================
# ACTIVITY LOG — AUDIT TRAIL (equivalent of AWS CloudTrail)
# =============================================================================

# Log Analytics Workspace for audit logs
resource "azurerm_log_analytics_workspace" "audit" {
  name                = "${var.project_name}-audit-logs"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30

  tags = {
    Name    = "${var.project_name}-audit-logs"
    Purpose = "Security and compliance auditing"
  }
}

# Send Activity Log to Log Analytics
resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "${var.project_name}-activity-log"
  target_resource_id         = "/subscriptions/${data.azurerm_subscription.current.subscription_id}"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.audit.id

  enabled_log {
    category = "Administrative"
  }

  enabled_log {
    category = "Security"
  }

  enabled_log {
    category = "Policy"
  }
}

# Diagnostic settings for Storage Account
resource "azurerm_monitor_diagnostic_setting" "storage_diagnostics" {
  name                       = "${var.project_name}-storage-diag"
  target_resource_id         = "${azurerm_storage_account.main.id}/blobServices/default"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.audit.id

  enabled_log {
    category = "StorageRead"
  }

  enabled_log {
    category = "StorageWrite"
  }

  enabled_log {
    category = "StorageDelete"
  }

  metric {
    category = "Transaction"
    enabled  = true
  }
}
```

## Update Outputs

**Add RBAC-related outputs:**

```hcl
# =============================================================================
# RBAC OUTPUTS
# =============================================================================

output "app_identity_client_id" {
  description = "Client ID of the application managed identity"
  value       = azurerm_user_assigned_identity.app_identity.client_id
}

output "app_identity_principal_id" {
  description = "Principal ID of the application managed identity"
  value       = azurerm_user_assigned_identity.app_identity.principal_id
}

output "monitoring_identity_client_id" {
  description = "Client ID of the monitoring managed identity"
  value       = azurerm_user_assigned_identity.monitoring_identity.client_id
}

output "audit_log_analytics_workspace_id" {
  description = "Log Analytics workspace ID for audit logs"
  value       = azurerm_log_analytics_workspace.audit.id
}
```

## Deploy RBAC Configuration

```bash
terraform plan
terraform apply
```

## Verification and Testing

### Lab Exercise 7A: View Managed Identities

1. **List managed identities:**
   ```bash
   az identity list \
     --resource-group azure-lab-rg \
     --output table
   ```

2. **View identity details:**
   ```bash
   az identity show \
     --name azure-lab-app-identity \
     --resource-group azure-lab-rg \
     --output json
   ```

### Lab Exercise 7B: View Role Assignments

1. **List all role assignments in the resource group:**
   ```bash
   az role assignment list \
     --resource-group azure-lab-rg \
     --output table
   ```

2. **List assignments for a specific identity:**
   ```bash
   az role assignment list \
     --assignee $(terraform output -raw app_identity_principal_id) \
     --output table
   ```

3. **View the custom role definition:**
   ```bash
   az role definition list \
     --custom-role-only true \
     --output table
   ```

### Lab Exercise 7C: Test RBAC Permissions

1. **Verify storage access via managed identity:**
   ```bash
   # Get the identity's client ID
   CLIENT_ID=$(terraform output -raw app_identity_client_id)
   echo "App Identity Client ID: $CLIENT_ID"
   ```

2. **View role assignments on storage account:**
   ```bash
   az role assignment list \
     --scope $(az storage account show \
       --name $(terraform output -raw storage_account_name) \
       --resource-group azure-lab-rg \
       --query id -o tsv) \
     --output table
   ```

### Lab Exercise 7D: Query Activity Logs

1. **View recent activity logs:**
   ```bash
   az monitor activity-log list \
     --resource-group azure-lab-rg \
     --start-time $(date -u -d '1 hour ago' '+%Y-%m-%dT%H:%M:%SZ') \
     --output table
   ```

2. **Filter for write operations only:**
   ```bash
   az monitor activity-log list \
     --resource-group azure-lab-rg \
     --start-time $(date -u -d '1 hour ago' '+%Y-%m-%dT%H:%M:%SZ') \
     --query "[?operationName.value=='Microsoft.Authorization/roleAssignments/write']" \
     --output table
   ```

3. **Query Log Analytics (after data ingestion):**
   ```bash
   az monitor log-analytics query \
     --workspace $(terraform output -raw audit_log_analytics_workspace_id) \
     --analytics-query "AzureActivity | where CategoryValue == 'Administrative' | project TimeGenerated, OperationNameValue, CallerIpAddress, ActivityStatusValue | order by TimeGenerated desc | take 20" \
     --output table
   ```

## Understanding the Components

### Azure RBAC vs AWS IAM Comparison
| Feature | Azure RBAC | AWS IAM |
|---------|-----------|---------|
| Identity | Managed Identity | IAM Role |
| Policies | Role Definitions | IAM Policies |
| Assignment | Role Assignment at scope | Policy Attachment |
| Scope Hierarchy | Management Group → Subscription → Resource Group → Resource | Account → OU (Organizations) |
| Service Identity | System/User-Assigned Managed Identity | Instance Profile / Service Role |
| Audit Trail | Activity Log + Log Analytics | CloudTrail |
| Custom Policies | Custom Role Definitions | Custom IAM Policies |
| Federation | Microsoft Entra ID | IAM Identity Center (SSO) |

### Built-in RBAC Roles Used
| Role | Scope | Purpose |
|------|-------|---------|
| Reader | Resource Group | Read-only access to all resources |
| Storage Blob Data Contributor | Storage Account | Read/write blob data |
| Key Vault Secrets User | Key Vault | Read secret values |
| Monitoring Reader | Resource Group | Read monitoring data |
| Log Analytics Reader | Resource Group | Query log data |

### Managed Identity Types
| Type | Use Case | Lifecycle |
|------|----------|-----------|
| System-Assigned | Single resource, tight coupling | Tied to the resource |
| User-Assigned | Multiple resources, shared identity | Independent lifecycle |

## Best Practices Implemented

1. **Least Privilege**: Each identity gets only the roles it needs
2. **User-Assigned Identities**: Reusable across resources with independent lifecycle
3. **Custom Roles**: Scoped to specific actions needed by the application
4. **Audit Logging**: Activity logs sent to Log Analytics for security monitoring
5. **No Credentials in Code**: Managed Identities eliminate passwords and keys
6. **Scope Minimization**: Roles assigned at narrowest possible scope

## Troubleshooting

### Common Issues

1. **Role assignment takes time to propagate:**
   - RBAC changes can take up to 5 minutes
   - Wait and retry the operation

2. **"Authorization failed" errors:**
   - Verify the correct role is assigned
   - Check the scope — resource-level vs resource-group-level
   - Ensure the identity is assigned to the VM/VMSS

3. **Custom role creation fails:**
   - Ensure `assignable_scopes` includes the subscription
   - Role names must be unique within the tenant
   - Check for conflicting `not_actions`

4. **Activity Log data not appearing:**
   - Log ingestion takes 5-15 minutes
   - Verify diagnostic settings are configured
   - Check Log Analytics workspace is receiving data

## Clean Up

```bash
terraform destroy
```

> **Note:** Custom role definitions may need to be deleted separately if role assignments exist outside the resource group.

## Next Steps
- Proceed to [Lab 8: Azure Monitor](lab-08-monitor.md)
- Learn about comprehensive monitoring, alerting, and dashboards
- Complete the Azure Fundamentals Lab series

## Additional Resources
- [Azure RBAC Documentation](https://learn.microsoft.com/azure/role-based-access-control/)
- [Managed Identities Overview](https://learn.microsoft.com/azure/active-directory/managed-identities-azure-resources/overview)
- [Azure Activity Log](https://learn.microsoft.com/azure/azure-monitor/essentials/activity-log)
- [Custom Role Definitions](https://learn.microsoft.com/azure/role-based-access-control/custom-roles)
