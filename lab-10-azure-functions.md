# Lab 10: Azure Functions

## Understanding Azure Functions
Azure Functions is Azure's serverless compute service. You write small pieces of code ("functions") that run in response to events — HTTP requests, timer schedules, queue messages, blob uploads, and more. Azure manages all the infrastructure: provisioning, scaling, and patching. It's the Azure equivalent of AWS Lambda.

## Learning Objectives
By the end of this lab, you will:
- Understand serverless computing concepts
- Create a Function App with Terraform
- Deploy HTTP-triggered and timer-triggered functions
- Connect functions to Storage and database resources
- Understand consumption vs. dedicated hosting plans
- Monitor function execution with Application Insights

## Prerequisites
- Completed [Lab 9: Azure App Service](lab-09-app-service.md)
- Basic understanding of HTTP APIs

## Cost Information
**Estimated Additional Monthly Cost: ~$0-2**
- **Flex Consumption Plan**: Pay per execution (first 1M executions/month free)
- Storage Account (required): ~$1/month
- Application Insights: ~$1/month at low volume
- **For lab workloads, this is essentially free**

## Architecture Overview
This lab introduces serverless event-driven compute:
- Function App with Flex Consumption plan
- HTTP-triggered function (REST API endpoint)
- Timer-triggered function (scheduled task)
- Integration with Blob Storage and database
- Application Insights for monitoring

```mermaid
graph TB
    Internet((Internet))
    Timer((Timer))

    subgraph RG["Resource Group"]
        FuncApp["Function App\nFlex Consumption"]
        FuncSA["Functions Storage"]
        AI["Application Insights"]

        Blob["Blob Storage"]
        LA["Log Analytics"]
    end

    Internet -->|HTTP trigger| FuncApp
    Timer -->|Timer trigger| FuncApp
    Blob -->|Blob trigger| FuncApp
    FuncApp --> FuncSA
    AI -->|telemetry| FuncApp
    FuncApp -->|diagnostics| LA

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class FuncApp,FuncSA,AI new
    class Blob,LA existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## When to Use What?

| Service | Use Case | Pricing | Scaling |
|---------|----------|---------|---------|
| **VMs (Lab 2)** | Full OS control, legacy apps | Per-hour | Manual / VMSS |
| **App Service (Lab 9)** | Web apps, APIs, always-on | Per-plan | Manual / Autoscale |
| **Functions (this lab)** | Event-driven, short tasks | Per-execution | Automatic (0 → N) |

## Function App Infrastructure

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE FUNCTIONS — SERVERLESS COMPUTE
# =============================================================================

# Storage account dedicated to Functions (required for triggers/bindings)
resource "azurerm_storage_account" "functions" {
  name                     = "${replace(var.project_name, "-", "")}func${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  min_tls_version          = "TLS1_2"

  tags = {
    Name    = "${var.project_name}-functions-storage"
    Purpose = "Azure Functions runtime storage"
  }
}

# Application Insights for function monitoring
resource "azurerm_application_insights" "main" {
  name                = "${var.project_name}-appinsights"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  application_type    = "web"
  workspace_id        = azurerm_log_analytics_workspace.main.id

  tags = {
    Name = "${var.project_name}-appinsights"
  }
}
```

## Function App

**Add to your `main.tf`:**

```hcl
# =============================================================================
# FUNCTION APP
# =============================================================================

resource "azurerm_function_app_flex_consumption" "main" {
  name                = "${var.project_name}-func-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  storage_container_type      = "blobContainer"
  storage_account_name        = azurerm_storage_account.functions.name
  storage_account_access_key  = azurerm_storage_account.functions.primary_access_key
  storage_container_name      = azurerm_storage_container.function_deployments.name

  site_config {
    application_stack {
      node {
        version = "20"
      }
    }
  }

  # Application settings
  app_settings = {
    "APPINSIGHTS_INSTRUMENTATIONKEY"        = azurerm_application_insights.main.instrumentation_key
    "APPLICATIONINSIGHTS_CONNECTION_STRING" = azurerm_application_insights.main.connection_string
    "MAIN_STORAGE_CONNECTION"               = azurerm_storage_account.main.primary_connection_string
    "DATABASE_HOST"                         = azurerm_mysql_flexible_server.main.fqdn
  }

  # Managed Identity
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app_identity.id]
  }

  tags = {
    Name = "${var.project_name}-function-app"
  }
}

# Deployment container for function code
resource "azurerm_storage_container" "function_deployments" {
  name                  = "function-deployments"
  storage_account_id    = azurerm_storage_account.functions.id
  container_access_type = "private"
}
```

## Sample Functions

### HTTP-Triggered Function

Create this function code to deploy to the Function App:

```javascript
// HttpTrigger/index.js
module.exports = async function (context, req) {
    context.log("HTTP trigger function processed a request.");

    const name = req.query.name || (req.body && req.body.name);

    const response = {
        status: "success",
        message: name
            ? `Hello, ${name}! Welcome to Azure Functions.`
            : "Hello from Azure Functions! Pass a name in the query string or body.",
        timestamp: new Date().toISOString(),
        environment: process.env.ENVIRONMENT || "production",
    };

    context.res = {
        status: 200,
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(response),
    };
};
```

```json
// HttpTrigger/function.json
{
    "bindings": [
        {
            "authLevel": "function",
            "type": "httpTrigger",
            "direction": "in",
            "name": "req",
            "methods": ["get", "post"]
        },
        {
            "type": "http",
            "direction": "out",
            "name": "res"
        }
    ]
}
```

### Timer-Triggered Function (Scheduled Task)

```javascript
// TimerTrigger/index.js
module.exports = async function (context, myTimer) {
    const timestamp = new Date().toISOString();

    if (myTimer.isPastDue) {
        context.log("Timer function is running late!");
    }

    context.log(`Timer trigger executed at: ${timestamp}`);

    // Example: check storage account health
    context.log("Running scheduled health check...");
    context.log(`Database host: ${process.env.DATABASE_HOST || "not configured"}`);
    context.log(`Storage configured: ${!!process.env.MAIN_STORAGE_CONNECTION}`);
};
```

```json
// TimerTrigger/function.json
{
    "bindings": [
        {
            "name": "myTimer",
            "type": "timerTrigger",
            "direction": "in",
            "schedule": "0 */5 * * * *"
        }
    ]
}
```

### Blob-Triggered Function

```javascript
// BlobTrigger/index.js
module.exports = async function (context, myBlob) {
    context.log(`Blob trigger fired!`);
    context.log(`  Name: ${context.bindingData.name}`);
    context.log(`  Size: ${myBlob.length} bytes`);
    context.log(`  Type: ${context.bindingData.properties.contentType}`);

    // Process the blob (e.g., resize image, parse CSV, index content)
    context.log("Processing blob...");
};
```

```json
// BlobTrigger/function.json
{
    "bindings": [
        {
            "name": "myBlob",
            "type": "blobTrigger",
            "direction": "in",
            "path": "app-data/{name}",
            "connection": "MAIN_STORAGE_CONNECTION"
        }
    ]
}
```

## Diagnostic Settings

**Add to your `main.tf`:**

```hcl
# =============================================================================
# FUNCTION APP DIAGNOSTICS
# =============================================================================

resource "azurerm_monitor_diagnostic_setting" "function_diagnostics" {
  name                       = "${var.project_name}-func-diag"
  target_resource_id         = azurerm_function_app_flex_consumption.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "FunctionAppLogs"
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
# FUNCTIONS OUTPUTS
# =============================================================================

output "function_app_name" {
  description = "Name of the Function App"
  value       = azurerm_function_app_flex_consumption.main.name
}

output "function_app_default_hostname" {
  description = "Default hostname of the Function App"
  value       = azurerm_function_app_flex_consumption.main.default_hostname
}

output "appinsights_instrumentation_key" {
  description = "Application Insights instrumentation key"
  value       = azurerm_application_insights.main.instrumentation_key
  sensitive   = true
}
```

## Deploy

```bash
terraform plan
terraform apply
```

## Verification and Testing

### Lab Exercise 10A: Verify the Function App

1. **List function apps:**
   ```bash
   az functionapp list \
     --resource-group azure-lab-rg \
     --output table
   ```

2. **View function app settings:**
   ```bash
   az functionapp config appsettings list \
     --name $(terraform output -raw function_app_name) \
     --resource-group azure-lab-rg \
     --output table
   ```

### Lab Exercise 10B: Deploy and Test a Function

1. **Create a minimal function project:**
   ```bash
   mkdir azure-functions && cd azure-functions

   # Create host.json
   cat > host.json << 'EOF'
   {
     "version": "2.0",
     "extensionBundle": {
       "id": "Microsoft.Azure.Functions.ExtensionBundle",
       "version": "[4.*, 5.0.0)"
     }
   }
   EOF

   # Create the HTTP function
   mkdir HttpTrigger
   # (copy the HttpTrigger/index.js and function.json from above)
   ```

2. **Deploy using Azure CLI:**
   ```bash
   func azure functionapp publish $(terraform output -raw function_app_name)
   cd ..
   ```

3. **Test the HTTP trigger:**
   ```bash
   # Get the function URL
   FUNC_URL="https://$(terraform output -raw function_app_default_hostname)/api/HttpTrigger"

   # Test without a name
   curl "$FUNC_URL"

   # Test with a name
   curl "$FUNC_URL?name=AzureLearner"
   ```

### Lab Exercise 10C: Monitor Function Executions

1. **View recent invocations in Application Insights:**
   ```bash
   az monitor app-insights query \
     --app $(terraform output -raw function_app_name) \
     --resource-group azure-lab-rg \
     --analytics-query "requests | project timestamp, name, resultCode, duration | order by timestamp desc | take 10" \
     --output table
   ```

2. **View function execution logs:**
   ```bash
   az monitor app-insights query \
     --app $(terraform output -raw function_app_name) \
     --resource-group azure-lab-rg \
     --analytics-query "traces | project timestamp, message | order by timestamp desc | take 20" \
     --output table
   ```

### Lab Exercise 10D: Test Blob Trigger

1. **Upload a blob to trigger the function:**
   ```bash
   echo "Test blob content" > test-blob.txt

   az storage blob upload \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-blob.txt \
     --file test-blob.txt \
     --auth-mode login
   ```

2. **Check function logs for the trigger:**
   ```bash
   az monitor app-insights query \
     --app $(terraform output -raw function_app_name) \
     --resource-group azure-lab-rg \
     --analytics-query "traces | where message contains 'Blob trigger' | project timestamp, message | order by timestamp desc | take 5" \
     --output table
   ```

## Understanding the Components

### Azure Functions vs AWS Lambda Comparison
| Feature | Azure Functions | AWS Lambda |
|---------|----------------|------------|
| Runtime | Function App | Lambda Function |
| Triggers | HTTP, Timer, Blob, Queue, Event Hub, etc. | API Gateway, CloudWatch, S3, SQS, etc. |
| Hosting Plans | Flex Consumption, Dedicated, Premium | On-demand only |
| Max Duration | 5–60 min (plan-dependent) | 15 minutes |
| Local Dev | Azure Functions Core Tools | SAM CLI |
| Monitoring | Application Insights | CloudWatch |
| Cold Start | Varies by plan | ~100ms-1s |
| Bindings | Input/Output bindings (declarative) | Manual SDK calls |

### Hosting Plans
| Plan | Scale | Cold Start | Cost |
|------|-------|------------|------|
| Flex Consumption | 0 → N (auto) | Possible | Pay-per-execution |
| Premium | 1+ → N (pre-warmed) | Minimal | Per-instance + execution |
| Dedicated (App Service) | Manual/Autoscale | None (always on) | Per-plan |

### Common Trigger Types
| Trigger | Fires When | Use Case |
|---------|-----------|----------|
| HTTP | HTTP request received | REST APIs, webhooks |
| Timer | CRON schedule | Scheduled jobs, cleanup |
| Blob | File added/modified | Image processing, ETL |
| Queue | Message added to queue | Async processing |
| Event Hub | Event stream data | Real-time analytics |
| Cosmos DB | Document changed | Change feed processing |

## Best Practices Implemented

1. **Flex Consumption Plan**: Scales to zero, cost-effective for labs
2. **Application Insights**: Full observability of function executions
3. **Managed Identity**: No credentials in app settings
4. **Separate Storage Account**: Functions runtime storage isolated from app data
5. **Extension Bundle**: Automatic binding extensions management
6. **Minimum TLS 1.2**: Secure communication

## Troubleshooting

### Common Issues

1. **Function not triggering:**
   - Check the function app is running: `az functionapp show --name <name>`
   - Verify the correct connection string in app settings
   - For blob triggers, ensure the storage connection is correct

2. **Cold start delays:**
   - Flex Consumption may take 1-3 seconds on first invocation
   - Consider Premium plan for latency-sensitive workloads
   - Use `warmup` trigger type to pre-warm functions

3. **Deployment fails:**
   - Ensure Azure Functions Core Tools is installed: `npm i -g azure-functions-core-tools@4`
   - Check the function runtime version matches your code
   - Verify the storage account is accessible

4. **Application Insights not showing data:**
   - Confirm the instrumentation key is set in app settings
   - Data may take 2-5 minutes to appear
   - Check the correct Application Insights resource

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 11: Azure Cosmos DB](lab-11-cosmos-db.md)
- Learn about globally distributed NoSQL databases
- Complete the Azure Fundamentals Lab series

## Additional Resources
- [Azure Functions Documentation](https://learn.microsoft.com/azure/azure-functions/)
- [Azure Functions Triggers and Bindings](https://learn.microsoft.com/azure/azure-functions/functions-triggers-bindings)
- [Azure Functions Best Practices](https://learn.microsoft.com/azure/azure-functions/functions-best-practices)
- [Azure Functions Core Tools](https://learn.microsoft.com/azure/azure-functions/functions-run-local)
