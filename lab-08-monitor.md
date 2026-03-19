# Lab 8: Azure Monitor

## Understanding Azure Monitor
Azure Monitor is a comprehensive monitoring solution for collecting, analyzing, and acting on telemetry from your Azure resources. It's the Azure equivalent of AWS CloudWatch, providing metrics, logs, alerts, and dashboards in a unified platform.

## Learning Objectives
By the end of this lab, you will:
- Understand Azure Monitor architecture
- Create metric-based alert rules
- Configure Action Groups for notifications
- Set up a Log Analytics workspace and write KQL queries
- Build Azure Monitor dashboards
- Enable diagnostic settings for all resources

## Prerequisites
- Completed [Lab 7: RBAC and Managed Identities](lab-07-rbac.md)
- All previous lab resources deployed

## Cost Information
**Estimated Additional Monthly Cost: ~$5-10**
- Log Analytics: ~$2.76/GB ingested
- Metric alerts: ~$0.10/alert rule per month
- Action Group (email): Free
- Dashboard: Free

## Architecture Overview
This lab adds comprehensive monitoring across your entire infrastructure:
- Azure Monitor metrics and alerts for VMs, VMSS, Load Balancer, and Database
- Log Analytics workspace for centralized logging
- Action Groups for notification routing
- Dashboard for at-a-glance visibility

```mermaid
graph TB
    subgraph RG["Resource Group"]
        subgraph Monitoring["Azure Monitor"]
            Metrics["Metrics"]
            Alerts["Alert Rules\nCPU > 80%"]
            AG["Action Group\nEmail notifications"]
            Dash["Dashboard"]
        end

        LA["Log Analytics\nWorkspace"]

        VMSS["VM Scale Set"]
        LB["Load Balancer"]
        MySQL[("MySQL Server")]
        SA["Storage Account"]
    end

    VMSS -->|diagnostics| LA
    LB -->|diagnostics| LA
    MySQL -->|diagnostics| LA
    SA -->|diagnostics| LA
    Metrics --> Alerts --> AG
    Metrics --> Dash

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class Metrics,Alerts,AG,Dash,LA new
    class VMSS,LB,MySQL,SA existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Log Analytics Workspace

**Add to your `main.tf`:**

```hcl
# =============================================================================
# LOG ANALYTICS WORKSPACE
# =============================================================================

resource "azurerm_log_analytics_workspace" "main" {
  name                = "${var.project_name}-log-analytics"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30

  tags = {
    Name    = "${var.project_name}-log-analytics"
    Purpose = "Centralized monitoring and logging"
  }
}
```

## Action Group (Notification Channel)

**Add to your `main.tf`:**

```hcl
# =============================================================================
# ACTION GROUP (equivalent of AWS SNS Topic for alerts)
# =============================================================================

variable "alert_email" {
  description = "Email address for alert notifications"
  type        = string
  default     = "admin@example.com"
}

resource "azurerm_monitor_action_group" "main" {
  name                = "${var.project_name}-alerts"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = "azlabAlert"

  email_receiver {
    name          = "admin"
    email_address = var.alert_email
  }

  tags = {
    Name = "${var.project_name}-action-group"
  }
}
```

## Metric Alert Rules

**Add to your `main.tf`:**

```hcl
# =============================================================================
# METRIC ALERTS
# =============================================================================

# --- VM Scale Set Alerts ---

# High CPU alert on VMSS
resource "azurerm_monitor_metric_alert" "vmss_high_cpu" {
  name                = "${var.project_name}-vmss-high-cpu"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_linux_virtual_machine_scale_set.web.id]
  description         = "Alert when VMSS average CPU exceeds 80%"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachineScaleSets"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-vmss-high-cpu-alert"
  }
}

# Low CPU alert (for scale-down awareness)
resource "azurerm_monitor_metric_alert" "vmss_low_cpu" {
  name                = "${var.project_name}-vmss-low-cpu"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_linux_virtual_machine_scale_set.web.id]
  description         = "Alert when VMSS average CPU drops below 20%"
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachineScaleSets"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 20
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-vmss-low-cpu-alert"
  }
}

# --- Load Balancer Alerts ---

# Unhealthy backend instances
resource "azurerm_monitor_metric_alert" "lb_unhealthy" {
  name                = "${var.project_name}-lb-unhealthy-hosts"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_lb.web.id]
  description         = "Alert when Load Balancer has unhealthy backend instances"
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"

  criteria {
    metric_namespace = "Microsoft.Network/loadBalancers"
    metric_name      = "DipAvailability"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 100
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-lb-unhealthy-alert"
  }
}

# --- Database Alerts ---

# High CPU on MySQL Flexible Server
resource "azurerm_monitor_metric_alert" "db_high_cpu" {
  name                = "${var.project_name}-db-high-cpu"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_mysql_flexible_server.main.id]
  description         = "Alert when database CPU exceeds 80%"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.DBforMySQL/flexibleServers"
    metric_name      = "cpu_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-db-high-cpu-alert"
  }
}

# High storage usage on MySQL
resource "azurerm_monitor_metric_alert" "db_high_storage" {
  name                = "${var.project_name}-db-high-storage"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_mysql_flexible_server.main.id]
  description         = "Alert when database storage exceeds 80%"
  severity            = 2
  frequency           = "PT15M"
  window_size         = "PT1H"

  criteria {
    metric_namespace = "Microsoft.DBforMySQL/flexibleServers"
    metric_name      = "storage_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-db-high-storage-alert"
  }
}

# Database connection count alert
resource "azurerm_monitor_metric_alert" "db_connections" {
  name                = "${var.project_name}-db-high-connections"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_mysql_flexible_server.main.id]
  description         = "Alert when active database connections exceed 50"
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.DBforMySQL/flexibleServers"
    metric_name      = "active_connections"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 50
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }

  tags = {
    Name = "${var.project_name}-db-connections-alert"
  }
}
```

## Diagnostic Settings for Resources

**Add to your `main.tf`:**

```hcl
# =============================================================================
# DIAGNOSTIC SETTINGS
# =============================================================================

# Load Balancer diagnostics
resource "azurerm_monitor_diagnostic_setting" "lb_diagnostics" {
  name                       = "${var.project_name}-lb-diag"
  target_resource_id         = azurerm_lb.web.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "LoadBalancerAlertEvent"
  }

  enabled_log {
    category = "LoadBalancerProbeHealthStatus"
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}

# MySQL Flexible Server diagnostics
resource "azurerm_monitor_diagnostic_setting" "db_diagnostics" {
  name                       = "${var.project_name}-db-diag"
  target_resource_id         = azurerm_mysql_flexible_server.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "MySqlAuditLogs"
  }

  enabled_log {
    category = "MySqlSlowLogs"
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}

# Network Security Group flow logs
resource "azurerm_monitor_diagnostic_setting" "nsg_diagnostics" {
  name                       = "${var.project_name}-nsg-diag"
  target_resource_id         = azurerm_network_security_group.web.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "NetworkSecurityGroupEvent"
  }

  enabled_log {
    category = "NetworkSecurityGroupRuleCounter"
  }
}
```

## Dashboard

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE MONITOR DASHBOARD
# =============================================================================

resource "azurerm_portal_dashboard" "main" {
  name                = "${var.project_name}-dashboard"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  dashboard_properties = jsonencode({
    lenses = {
      "0" = {
        order = 0
        parts = {
          "0" = {
            position = { x = 0, y = 0, colSpan = 6, rowSpan = 4 }
            metadata = {
              type = "Extension/HubsExtension/PartType/MarkdownPart"
              inputs = []
              settings = {
                content = {
                  settings = {
                    title   = "Azure Fundamentals Lab"
                    subtitle = var.project_name
                    content = <<-MD
                      ## Infrastructure Overview
                      - **VNet**: 10.0.0.0/16 with 4 subnets
                      - **VMSS**: Auto-scaling web tier
                      - **Load Balancer**: Standard LB
                      - **Database**: MySQL Flexible Server
                      - **Storage**: Blob Storage with lifecycle
                      - **Identity**: RBAC + Managed Identities
                    MD
                  }
                }
              }
            }
          }
        }
      }
    }
    metadata = {
      model = {
        timeRange = {
          value = { relative = { duration = 24, timeUnit = 1 } }
          type  = "MsPortalFx.Composition.Configuration.ValueTypes.TimeRange"
        }
      }
    }
  })

  tags = {
    Name = "${var.project_name}-dashboard"
  }
}
```

## Update Outputs

**Add monitoring-related outputs:**

```hcl
# =============================================================================
# MONITORING OUTPUTS
# =============================================================================

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace ID"
  value       = azurerm_log_analytics_workspace.main.id
}

output "log_analytics_workspace_name" {
  description = "Log Analytics workspace name"
  value       = azurerm_log_analytics_workspace.main.name
}

output "action_group_id" {
  description = "Action Group ID"
  value       = azurerm_monitor_action_group.main.id
}

output "dashboard_id" {
  description = "Dashboard resource ID"
  value       = azurerm_portal_dashboard.main.id
}
```

## Deploy Monitoring

```bash
terraform plan
terraform apply
```

## Verification and Testing

### Lab Exercise 8A: View Alert Rules

1. **List all metric alerts:**
   ```bash
   az monitor metrics alert list \
     --resource-group azure-lab-rg \
     --output table
   ```

2. **View a specific alert rule:**
   ```bash
   az monitor metrics alert show \
     --name azure-lab-vmss-high-cpu \
     --resource-group azure-lab-rg \
     --output json
   ```

### Lab Exercise 8B: Query Metrics

1. **View VMSS CPU metrics:**
   ```bash
   az monitor metrics list \
     --resource $(az vmss show --name azure-lab-vmss --resource-group azure-lab-rg --query id -o tsv) \
     --metric "Percentage CPU" \
     --interval PT1M \
     --start-time $(date -u -d '30 minutes ago' '+%Y-%m-%dT%H:%M:%SZ') \
     --output table
   ```

2. **View Load Balancer health probe status:**
   ```bash
   az monitor metrics list \
     --resource $(az network lb show --name azure-lab-lb --resource-group azure-lab-rg --query id -o tsv) \
     --metric "DipAvailability" \
     --interval PT5M \
     --output table
   ```

3. **View database CPU metrics:**
   ```bash
   az monitor metrics list \
     --resource $(az mysql flexible-server show --name azure-lab-mysql --resource-group azure-lab-rg --query id -o tsv) \
     --metric "cpu_percent" \
     --interval PT5M \
     --output table
   ```

### Lab Exercise 8C: Log Analytics Queries (KQL)

1. **Query infrastructure logs:**
   ```bash
   az monitor log-analytics query \
     --workspace $(terraform output -raw log_analytics_workspace_name) \
     --analytics-query "AzureMetrics | where ResourceProvider == 'MICROSOFT.COMPUTE' | summarize avg(Average) by MetricName, bin(TimeGenerated, 5m) | order by TimeGenerated desc | take 20" \
     --output table
   ```

2. **Query NSG flow events:**
   ```bash
   az monitor log-analytics query \
     --workspace $(terraform output -raw log_analytics_workspace_name) \
     --analytics-query "AzureNetworkAnalytics_CL | where SubType_s == 'FlowLog' | summarize count() by SrcIP_s, DestIP_s, DestPort_d | order by count_ desc | take 20" \
     --output table
   ```

3. **Query database slow queries:**
   ```bash
   az monitor log-analytics query \
     --workspace $(terraform output -raw log_analytics_workspace_name) \
     --analytics-query "AzureDiagnostics | where ResourceProvider == 'MICROSOFT.DBFORMYSQL' | where Category == 'MySqlSlowLogs' | project TimeGenerated, query_time_d, sql_text_s | order by query_time_d desc | take 10" \
     --output table
   ```

### Lab Exercise 8D: Trigger a Test Alert

1. **Generate CPU load on VMSS to trigger alert:**
   ```bash
   # Connect to a VMSS instance and run stress test
   az vmss run-command invoke \
     --resource-group azure-lab-rg \
     --name azure-lab-vmss \
     --instance-id 0 \
     --command-id RunShellScript \
     --scripts "sudo apt-get install -y stress-ng && stress-ng --cpu 2 --timeout 300s"
   ```

2. **Monitor the alert state:**
   ```bash
   az monitor metrics alert list \
     --resource-group azure-lab-rg \
     --query "[].{Name:name, Severity:severity, Enabled:enabled}" \
     --output table
   ```

3. **Check fired alerts:**
   ```bash
   az monitor alert list \
     --resource-group azure-lab-rg \
     --output table
   ```

### Lab Exercise 8E: View the Dashboard

1. Navigate to the Azure Portal
2. Go to **Dashboard** → Select the `azure-lab-dashboard`
3. Review the infrastructure overview
4. Pin additional metrics tiles from resource pages

## Understanding the Components

### Azure Monitor vs AWS CloudWatch Comparison
| Feature | Azure Monitor | AWS CloudWatch |
|---------|--------------|----------------|
| Metrics | Azure Metrics | CloudWatch Metrics |
| Logs | Log Analytics (KQL) | CloudWatch Logs (Insights) |
| Alerts | Metric/Log Alerts | CloudWatch Alarms |
| Notifications | Action Groups | SNS Topics |
| Dashboards | Azure Dashboards | CloudWatch Dashboards |
| Query Language | KQL (Kusto) | CloudWatch Insights |
| APM | Application Insights | X-Ray |
| Infrastructure | VM Insights | CloudWatch Agent |

### Alert Severity Levels
| Severity | Level | Use Case |
|----------|-------|----------|
| 0 | Critical | Service down, immediate action needed |
| 1 | Error | Significant issue, prompt action needed |
| 2 | Warning | Potential issue, investigate soon |
| 3 | Informational | Worth noting, no immediate action |
| 4 | Verbose | Detailed monitoring, low priority |

### Key KQL Query Patterns
```kusto
// Count events by category
AzureActivity
| summarize count() by CategoryValue
| order by count_ desc

// Average CPU over time
AzureMetrics
| where MetricName == "Percentage CPU"
| summarize avg(Average) by bin(TimeGenerated, 5m)
| render timechart

// Failed operations
AzureActivity
| where ActivityStatusValue == "Failed"
| project TimeGenerated, OperationNameValue, CallerIpAddress
| order by TimeGenerated desc
```

## Best Practices Implemented

1. **Comprehensive Coverage**: Alerts on CPU, storage, connections, and health probes
2. **Severity-Based Alerts**: Critical for health probes, Warning for resource usage
3. **Centralized Logging**: All resources send diagnostics to Log Analytics
4. **Appropriate Evaluation Windows**: Shorter windows for critical alerts, longer for trends
5. **Action Groups**: Single notification channel for all alerts
6. **Dashboard**: At-a-glance infrastructure visibility

## Troubleshooting

### Common Issues

1. **No metrics data appearing:**
   - Metrics take 1-2 minutes to populate
   - Ensure the resource is running
   - Check the metric namespace matches the resource type

2. **Log Analytics queries return empty:**
   - Log ingestion takes 5-15 minutes
   - Verify diagnostic settings are configured
   - Check the workspace is in the correct region

3. **Alerts not firing:**
   - Verify the alert rule is enabled
   - Check the evaluation window and frequency
   - Ensure the threshold is appropriate
   - Confirm the Action Group has valid email addresses

4. **Dashboard not showing data:**
   - Dashboard tiles may need manual metric configuration
   - Verify resource IDs are correct
   - Check time range settings

## Complete Lab Clean Up

To clean up **all resources** from all labs:

```bash
# Review what will be destroyed
terraform plan -destroy

# Destroy all resources
terraform destroy
```

> **Important:** Verify in the Azure Portal that all resources have been deleted. Some resources like soft-deleted Key Vaults or custom role definitions may need manual purging.

```bash
# Verify no resources remain
az resource list --resource-group azure-lab-rg --output table

# If the resource group still exists, delete it manually
az group delete --name azure-lab-rg --yes --no-wait
```

## Next Steps
- Proceed to [Lab 9: Azure App Service](lab-09-app-service.md)
- Learn about PaaS web hosting — no VMs to manage
- Understand the IaaS vs PaaS trade-offs

## Additional Resources
- [Azure Monitor Documentation](https://learn.microsoft.com/azure/azure-monitor/)
- [Log Analytics Tutorial](https://learn.microsoft.com/azure/azure-monitor/logs/log-analytics-tutorial)
- [KQL Quick Reference](https://learn.microsoft.com/azure/data-explorer/kql-quick-reference)
- [Azure Monitor Best Practices](https://learn.microsoft.com/azure/azure-monitor/best-practices)
