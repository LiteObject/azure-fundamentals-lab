# Lab 9: Azure App Service

## Understanding Azure App Service
Azure App Service is a fully managed Platform as a Service (PaaS) for hosting web applications, REST APIs, and mobile back ends. It handles infrastructure management, patching, scaling, and load balancing so you can focus on your application code. There is no AWS equivalent that matches its breadth — it combines aspects of Elastic Beanstalk, Lightsail, and Amplify Hosting.

## Learning Objectives
By the end of this lab, you will:
- Understand PaaS vs IaaS trade-offs
- Create and configure an App Service Plan and Web App
- Deploy a sample application
- Configure custom domain and TLS settings
- Enable autoscaling on App Service
- Integrate App Service with VNet for private backend access
- Set up deployment slots for zero-downtime deployments

## Prerequisites
- Completed [Lab 8: Azure Monitor](lab-08-monitor.md)
- Basic understanding of web applications

## Cost Information
**Estimated Additional Monthly Cost: ~$13**
- App Service Plan (B1 Basic): ~$13/month
- Deployment Slots: Included in Standard tier and above
- **Free Tier**: F1 plan available (limited to 60 CPU-minutes/day, no slots)

## Architecture Overview
This lab introduces PaaS compute alongside the existing IaaS infrastructure:
- App Service Plan (compute pool)
- Web App with application settings
- VNet Integration for private backend access
- Deployment slots for staging/production swap

```mermaid
graph TB
    Internet((Internet))

    subgraph RG["Resource Group"]
        ASP["App Service Plan\nB1 Linux"]
        WebApp["Web App\nNode 20 LTS"]

        subgraph VNet["VNet"]
            subgraph IntSub["App Service Subnet\n10.0.20.0/24"]
                VNetInt["VNet Integration"]
            end
            MySQL[("MySQL Server")]
        end

        LA["Log Analytics"]
    end

    Internet -->|HTTPS| WebApp
    WebApp --> ASP
    WebApp --> VNetInt -->|private access| MySQL
    WebApp -->|diagnostics| LA

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class ASP,WebApp,VNetInt,IntSub new
    class MySQL,LA existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Why PaaS?

| Aspect | IaaS (VMs from Labs 2-4) | PaaS (App Service) |
|--------|--------------------------|---------------------|
| OS Management | You manage | Azure manages |
| Patching | You patch | Azure patches |
| Scaling | VMSS + autoscale config | Built-in autoscale |
| Deployment | SSH + scripts | Git push, CI/CD, ZIP deploy |
| Cost Model | Per-VM (always on) | Per-plan (shared compute) |
| Best For | Custom OS, legacy apps | Modern web apps, APIs |

## App Service Plan

**Add to your `main.tf`:**

```hcl
# =============================================================================
# APP SERVICE PLAN (compute pool for web apps)
# =============================================================================

resource "azurerm_service_plan" "main" {
  name                = "${var.project_name}-plan"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "B1"  # Basic tier: $13/month, supports custom domains

  tags = {
    Name        = "${var.project_name}-app-plan"
    Environment = "lab"
  }
}
```

## Web App

**Add to your `main.tf`:**

```hcl
# =============================================================================
# WEB APP
# =============================================================================

resource "azurerm_linux_web_app" "main" {
  name                = "${var.project_name}-webapp-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  service_plan_id     = azurerm_service_plan.main.id

  site_config {
    # Application stack
    application_stack {
      node_version = "20-lts"
    }

    # Always-on keeps the app warm (requires Basic tier or above)
    always_on = true

    # Health check endpoint
    health_check_path = "/health"

    # Minimum TLS version
    minimum_tls_version = "1.2"
  }

  # Application settings (environment variables)
  app_settings = {
    "WEBSITE_NODE_DEFAULT_VERSION" = "~20"
    "SCM_DO_BUILD_DURING_DEPLOYMENT" = "true"
    "STORAGE_ACCOUNT_NAME" = azurerm_storage_account.main.name
    "DATABASE_HOST"        = azurerm_mysql_flexible_server.main.fqdn
    "ENVIRONMENT"          = "lab"
  }

  # Enable HTTPS-only traffic
  https_only = true

  # Managed Identity for accessing other Azure resources
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app_identity.id]
  }

  tags = {
    Name        = "${var.project_name}-webapp"
    Environment = "lab"
  }
}
```

## VNet Integration

Connect the App Service to your existing VNet for private backend communication:

**Add to your `main.tf`:**

```hcl
# =============================================================================
# VNET INTEGRATION — Private access to DB, Storage, etc.
# =============================================================================

# Dedicated subnet for App Service VNet Integration
resource "azurerm_subnet" "app_service" {
  name                 = "${var.project_name}-appservice-subnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.20.0/24"]

  # Required delegation for App Service
  delegation {
    name = "appservice-delegation"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

# Connect the Web App to the VNet
resource "azurerm_app_service_virtual_network_swift_connection" "main" {
  app_service_id = azurerm_linux_web_app.main.id
  subnet_id      = azurerm_subnet.app_service.id
}
```

## Deployment Slot (Staging)

**Add to your `main.tf`:**

```hcl
# =============================================================================
# DEPLOYMENT SLOT — Zero-downtime deployments
# =============================================================================

# Note: Deployment slots require Standard (S1) tier or above.
# Upgrade sku_name to "S1" in the service plan to enable this.

# resource "azurerm_linux_web_app_slot" "staging" {
#   name           = "staging"
#   app_service_id = azurerm_linux_web_app.main.id
#
#   site_config {
#     application_stack {
#       node_version = "20-lts"
#     }
#     always_on = true
#   }
#
#   app_settings = {
#     "ENVIRONMENT" = "staging"
#   }
#
#   tags = {
#     Name = "${var.project_name}-staging-slot"
#   }
# }
```

> **Note:** Uncomment the slot resource after upgrading the plan SKU to S1 (~$70/month). The B1 tier used in this lab does not support slots.

## Diagnostic Settings

**Add to your `main.tf`:**

```hcl
# =============================================================================
# APP SERVICE DIAGNOSTICS
# =============================================================================

resource "azurerm_monitor_diagnostic_setting" "webapp_diagnostics" {
  name                       = "${var.project_name}-webapp-diag"
  target_resource_id         = azurerm_linux_web_app.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "AppServiceHTTPLogs"
  }

  enabled_log {
    category = "AppServiceConsoleLogs"
  }

  enabled_log {
    category = "AppServiceAppLogs"
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}
```

## Update Outputs

```hcl
# =============================================================================
# APP SERVICE OUTPUTS
# =============================================================================

output "webapp_url" {
  description = "URL of the web application"
  value       = "https://${azurerm_linux_web_app.main.default_hostname}"
}

output "webapp_name" {
  description = "Name of the web application"
  value       = azurerm_linux_web_app.main.name
}
```

## Deploy the App Service

```bash
terraform plan
terraform apply
```

## Verification and Testing

### Lab Exercise 9A: Verify the Web App

1. **Open the web app URL:**
   ```bash
   echo "https://$(terraform output -raw webapp_name).azurewebsites.net"
   ```
   You should see a default placeholder page (no app deployed yet).

2. **Check the app settings:**
   ```bash
   az webapp config appsettings list \
     --name $(terraform output -raw webapp_name) \
     --resource-group azure-lab-rg \
     --output table
   ```

3. **View app service plan details:**
   ```bash
   az appservice plan show \
     --name azure-lab-plan \
     --resource-group azure-lab-rg \
     --output table
   ```

### Lab Exercise 9B: Deploy a Sample App

1. **Create a minimal Node.js app:**
   ```bash
   mkdir sample-app && cd sample-app
   cat > package.json << 'EOF'
   {
     "name": "azure-lab-webapp",
     "version": "1.0.0",
     "scripts": { "start": "node index.js" }
   }
   EOF

   cat > index.js << 'EOF'
   const http = require("http");
   const server = http.createServer((req, res) => {
     if (req.url === "/health") {
       res.writeHead(200, { "Content-Type": "application/json" });
       res.end(JSON.stringify({ status: "healthy" }));
     } else {
       res.writeHead(200, { "Content-Type": "text/html" });
       res.end("<h1>Hello from Azure App Service!</h1>");
     }
   });
   server.listen(process.env.PORT || 8080);
   EOF
   ```

2. **Deploy via ZIP:**
   ```bash
   zip -r app.zip .
   az webapp deploy \
     --name $(terraform output -raw webapp_name) \
     --resource-group azure-lab-rg \
     --src-path app.zip \
     --type zip
   cd ..
   ```

3. **Verify the deployment:**
   ```bash
   curl "https://$(terraform output -raw webapp_name).azurewebsites.net"
   curl "https://$(terraform output -raw webapp_name).azurewebsites.net/health"
   ```

### Lab Exercise 9C: View App Logs

1. **Stream live logs:**
   ```bash
   az webapp log tail \
     --name $(terraform output -raw webapp_name) \
     --resource-group azure-lab-rg
   ```

2. **Query HTTP logs in Log Analytics:**
   ```bash
   az monitor log-analytics query \
     --workspace $(terraform output -raw log_analytics_workspace_name) \
     --analytics-query "AppServiceHTTPLogs | project TimeGenerated, CsMethod, CsUriStem, ScStatus, TimeTaken | order by TimeGenerated desc | take 20" \
     --output table
   ```

### Lab Exercise 9D: Scale the App Service Plan

1. **Scale up (change pricing tier):**
   ```bash
   az appservice plan update \
     --name azure-lab-plan \
     --resource-group azure-lab-rg \
     --sku S1
   ```

2. **Scale out (add instances):**
   ```bash
   az appservice plan update \
     --name azure-lab-plan \
     --resource-group azure-lab-rg \
     --number-of-workers 3
   ```

3. **Scale back down for cost savings:**
   ```bash
   az appservice plan update \
     --name azure-lab-plan \
     --resource-group azure-lab-rg \
     --sku B1 --number-of-workers 1
   ```

## Understanding the Components

### App Service Plan Tiers
| Tier | SKU | Price/Month | Features |
|------|-----|-------------|----------|
| Free | F1 | Free | 60 CPU-min/day, no custom domains |
| Basic | B1 | ~$13 | Custom domains, manual scale |
| Standard | S1 | ~$70 | Autoscale, slots, VNet Integration |
| Premium v3 | P1v3 | ~$135 | Zone redundancy, larger instances |

### Azure App Service vs AWS Comparison
| Feature | Azure App Service | AWS Equivalent |
|---------|-------------------|----------------|
| PaaS Web Hosting | App Service | Elastic Beanstalk |
| Compute Pool | App Service Plan | EB Environment |
| Deployment Slots | Staging/Production Swap | EB Env Swap |
| Custom Domains | Built-in | Route 53 + EB |
| TLS Certificates | Free managed certs | ACM + EB |
| VNet Integration | Swift Connection | VPC Config |
| Scaling | Built-in autoscale | EB Auto Scaling |
| Container Support | Web App for Containers | EB Docker |

## Best Practices Implemented

1. **HTTPS Only**: All traffic forced to HTTPS
2. **TLS 1.2 Minimum**: Modern encryption standards
3. **Health Checks**: Built-in endpoint monitoring
4. **Managed Identity**: No credentials in app settings
5. **VNet Integration**: Private access to backend services
6. **Always On**: Prevents cold starts on Basic tier and above
7. **Diagnostic Logging**: HTTP, console, and app logs to Log Analytics

## Troubleshooting

### Common Issues

1. **App returns 503 Service Unavailable:**
   - Check if the App Service Plan has enough resources
   - Verify the health check endpoint returns 200
   - Review application logs: `az webapp log tail`

2. **Deployment fails:**
   - Ensure `SCM_DO_BUILD_DURING_DEPLOYMENT` is set to `true`
   - Check build logs in the Kudu console (Advanced Tools)
   - Verify the runtime version matches your application

3. **VNet Integration not working:**
   - Confirm the subnet has the `Microsoft.Web/serverFarms` delegation
   - Ensure no NSG rules block outbound traffic from the subnet
   - Verify the subnet has available IP addresses

4. **Environment variables not available:**
   - App Settings are exposed as environment variables at runtime
   - Restart the app after changing settings: `az webapp restart`

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 10: Azure Functions](lab-10-azure-functions.md)
- Learn about event-driven serverless compute
- Understand when to use PaaS vs Serverless

## Additional Resources
- [Azure App Service Documentation](https://learn.microsoft.com/azure/app-service/)
- [App Service Best Practices](https://learn.microsoft.com/azure/app-service/app-service-best-practices)
- [App Service Networking Features](https://learn.microsoft.com/azure/app-service/networking-features)
- [Deployment Best Practices](https://learn.microsoft.com/azure/app-service/deploy-best-practices)
