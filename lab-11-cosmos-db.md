# Lab 11: Azure Cosmos DB

## Understanding Azure Cosmos DB
Azure Cosmos DB is a globally distributed, multi-model NoSQL database service. It offers single-digit millisecond latency, automatic scaling, and turnkey global distribution with multiple consistency models. It's Azure's answer to AWS DynamoDB, but more flexible — supporting document (NoSQL API), key-value, graph (Gremlin), column-family (Cassandra), and table APIs.

## Learning Objectives
By the end of this lab, you will:
- Understand NoSQL vs relational database trade-offs
- Create and configure a Cosmos DB account with the NoSQL API
- Understand partition keys and data modeling
- Read and write documents using Azure CLI and Data Explorer
- Configure throughput (Request Units) and autoscale
- Implement point-in-time restore and backup
- Compare Cosmos DB consistency models

## Prerequisites
- Completed [Lab 10: Azure Functions](lab-10-azure-functions.md)
- Understanding of JSON and basic database concepts

## Cost Information
**Estimated Additional Monthly Cost: ~$25**
- Cosmos DB Serverless: ~$0.25 per 1M RU (negligible for lab)
- Provisioned throughput (400 RU/s): ~$24/month
- Storage: $0.25/GB per month
- **Serverless mode recommended for lab** (pay-per-request, essentially free at low volume)

## Architecture Overview
This lab adds a globally-capable NoSQL database:
- Cosmos DB Account (NoSQL API) with serverless capacity
- Database and container with partition key design
- Private endpoint for VNet connectivity
- Diagnostic settings for monitoring

```mermaid
graph TB
    subgraph RG["Resource Group"]
        Cosmos[("Cosmos DB Account\nNoSQL API, Serverless")]

        subgraph DB["Database: azure-lab-db"]
            Users["Container: users\nPartition: /userId"]
            Events["Container: events\nPartition: /eventType\nTTL: 30 days"]
        end

        AppSvc["App Service"]
        Func["Azure Functions"]
        MI["Managed Identity"]
        LA["Log Analytics"]
    end

    Cosmos --> DB
    AppSvc --> Cosmos
    Func --> Cosmos
    MI -->|RBAC: Data Contributor| Cosmos
    Cosmos -->|diagnostics| LA

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class Cosmos,DB,Users,Events new
    class AppSvc,Func,MI,LA existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## When to Use Which Database?

| Database | Type | Use Case | Azure Service |
|----------|------|----------|---------------|
| Relational (Lab 5) | SQL, ACID, joins | Structured data, transactions | Azure DB for MySQL |
| Document/NoSQL (this lab) | Flexible schema, JSON | User profiles, catalogs, IoT | Cosmos DB |
| Key-Value | Simple lookups | Session stores, caching | Cosmos DB Table API / Redis |
| Graph | Relationships | Social networks, recommendations | Cosmos DB Gremlin API |

## Cosmos DB Account

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE COSMOS DB — NOSQL DATABASE
# =============================================================================

resource "azurerm_cosmosdb_account" "main" {
  name                = "${var.project_name}-cosmos-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"  # NoSQL API

  # Serverless capacity mode (pay-per-request, ideal for lab)
  capacity {
    total_throughput_limit = -1  # Serverless: no limit
  }

  # Consistency policy
  consistency_policy {
    consistency_level = "Session"  # Default, best for most apps
  }

  # Primary geo-location
  geo_location {
    location          = azurerm_resource_group.main.location
    failover_priority = 0
  }

  # Backup policy (continuous backup for point-in-time restore)
  backup {
    type = "Continuous"
    tier = "Continuous7Days"
  }

  # Disable key-based authentication in favor of RBAC (best practice)
  # local_authentication_disabled = true  # Uncomment for production

  # Network rules — restrict access
  is_virtual_network_filter_enabled = false  # Set true with VNet rules in production
  public_network_access_enabled     = true   # Set false with private endpoints in production

  tags = {
    Name        = "${var.project_name}-cosmos"
    Environment = "lab"
  }
}
```

## Database and Container

**Add to your `main.tf`:**

```hcl
# =============================================================================
# COSMOS DB DATABASE AND CONTAINER
# =============================================================================

# SQL Database
resource "azurerm_cosmosdb_sql_database" "main" {
  name                = "azure-lab-db"
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
}

# Container for application data (e.g., user profiles)
resource "azurerm_cosmosdb_sql_container" "users" {
  name                = "users"
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  database_name       = azurerm_cosmosdb_sql_database.main.name

  # Partition key — critical for performance and scalability
  partition_key_paths = ["/userId"]

  # Default TTL: -1 means no automatic expiry (set per-item if needed)
  default_ttl = -1

  # Indexing policy
  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/*"
    }

    excluded_path {
      path = "/\"_etag\"/?"
    }
  }

  # Unique key constraint
  unique_key {
    paths = ["/email"]
  }
}

# Container for events/logs (with TTL for automatic cleanup)
resource "azurerm_cosmosdb_sql_container" "events" {
  name                = "events"
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  database_name       = azurerm_cosmosdb_sql_database.main.name

  partition_key_paths = ["/eventType"]

  # Auto-expire events after 30 days (in seconds)
  default_ttl = 2592000

  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/eventType/?"
    }

    included_path {
      path = "/timestamp/?"
    }

    excluded_path {
      path = "/*"
    }
  }
}
```

## RBAC Access for Managed Identity

**Add to your `main.tf`:**

```hcl
# =============================================================================
# COSMOS DB RBAC ROLE ASSIGNMENT
# =============================================================================

# Grant the app identity data read/write access
resource "azurerm_cosmosdb_sql_role_assignment" "app_contributor" {
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  # Built-in "Cosmos DB Built-in Data Contributor" role
  role_definition_id = "${azurerm_cosmosdb_account.main.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"
  principal_id       = azurerm_user_assigned_identity.app_identity.principal_id
  scope              = azurerm_cosmosdb_account.main.id
}
```

## Diagnostic Settings

**Add to your `main.tf`:**

```hcl
# =============================================================================
# COSMOS DB DIAGNOSTICS
# =============================================================================

resource "azurerm_monitor_diagnostic_setting" "cosmos_diagnostics" {
  name                       = "${var.project_name}-cosmos-diag"
  target_resource_id         = azurerm_cosmosdb_account.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "DataPlaneRequests"
  }

  enabled_log {
    category = "QueryRuntimeStatistics"
  }

  metric {
    category = "Requests"
    enabled  = true
  }
}
```

## Update Outputs

```hcl
# =============================================================================
# COSMOS DB OUTPUTS
# =============================================================================

output "cosmosdb_account_name" {
  description = "Cosmos DB account name"
  value       = azurerm_cosmosdb_account.main.name
}

output "cosmosdb_endpoint" {
  description = "Cosmos DB endpoint URI"
  value       = azurerm_cosmosdb_account.main.endpoint
}

output "cosmosdb_database_name" {
  description = "Cosmos DB database name"
  value       = azurerm_cosmosdb_sql_database.main.name
}
```

## Deploy

```bash
terraform plan
terraform apply
```

> **Note:** Cosmos DB account creation can take 5-10 minutes.

## Verification and Testing

### Lab Exercise 11A: Explore the Cosmos DB Account

1. **View account details:**
   ```bash
   az cosmosdb show \
     --name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --output table
   ```

2. **List databases:**
   ```bash
   az cosmosdb sql database list \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --output table
   ```

3. **List containers:**
   ```bash
   az cosmosdb sql container list \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --output table
   ```

### Lab Exercise 11B: Insert Documents

1. **Insert a user document:**
   ```bash
   az cosmosdb sql container create-item \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name users \
     --body '{
       "id": "user-001",
       "userId": "user-001",
       "name": "Alice Johnson",
       "email": "alice@example.com",
       "role": "developer",
       "skills": ["terraform", "azure", "python"],
       "createdAt": "2026-03-19T10:00:00Z"
     }'
   ```

2. **Insert another user:**
   ```bash
   az cosmosdb sql container create-item \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name users \
     --body '{
       "id": "user-002",
       "userId": "user-002",
       "name": "Bob Smith",
       "email": "bob@example.com",
       "role": "architect",
       "skills": ["azure", "kubernetes", "networking"],
       "createdAt": "2026-03-19T11:00:00Z"
     }'
   ```

3. **Insert an event document (with TTL):**
   ```bash
   az cosmosdb sql container create-item \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name events \
     --body '{
       "id": "evt-001",
       "eventType": "user.login",
       "userId": "user-001",
       "timestamp": "2026-03-19T10:05:00Z",
       "metadata": { "ip": "10.0.1.50", "userAgent": "Mozilla/5.0" }
     }'
   ```

### Lab Exercise 11C: Query Documents

1. **Query all users:**
   ```bash
   az cosmosdb sql query \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name users \
     --query-text "SELECT * FROM c" \
     --output json
   ```

2. **Query with a filter:**
   ```bash
   az cosmosdb sql query \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name users \
     --query-text "SELECT c.name, c.role FROM c WHERE c.role = 'developer'" \
     --output json
   ```

3. **Query with ARRAY_CONTAINS:**
   ```bash
   az cosmosdb sql query \
     --account-name $(terraform output -raw cosmosdb_account_name) \
     --resource-group azure-lab-rg \
     --database-name azure-lab-db \
     --container-name users \
     --query-text "SELECT c.name, c.skills FROM c WHERE ARRAY_CONTAINS(c.skills, 'azure')" \
     --output json
   ```

### Lab Exercise 11D: Data Explorer (Portal)

1. Navigate to the Azure Portal → Cosmos DB account
2. Open **Data Explorer**
3. Browse the `users` container
4. Run SQL queries interactively
5. Observe the RU charge for each query (shown in Query Stats)

## Understanding the Components

### Partition Key Design
The partition key is the **most important design decision** in Cosmos DB:

| Strategy | Partition Key | Pros | Cons |
|----------|--------------|------|------|
| User ID | `/userId` | Even distribution, user-scoped queries | Cross-user queries need fan-out |
| Event Type | `/eventType` | Good for event streaming | Hot partitions if one type dominates |
| Tenant ID | `/tenantId` | Natural multi-tenancy | Large tenants = hot partitions |

**Rules of thumb:**
- High cardinality (many distinct values)
- Even distribution of reads/writes
- Frequently used in WHERE clauses

### Consistency Levels
| Level | Guarantee | Latency | Use Case |
|-------|-----------|---------|----------|
| Strong | Linearizable reads | Highest | Financial transactions |
| Bounded Staleness | Reads lag by K versions or T time | High | Leaderboards |
| **Session** (default) | Read-your-own-writes | Medium | **Most applications** |
| Consistent Prefix | No out-of-order reads | Low | Social feeds |
| Eventual | No ordering guarantee | Lowest | View counters |

### Azure Cosmos DB vs AWS DynamoDB Comparison
| Feature | Azure Cosmos DB | AWS DynamoDB |
|---------|----------------|--------------|
| APIs | NoSQL, MongoDB, Cassandra, Gremlin, Table | DynamoDB API only |
| Consistency | 5 tunable levels | Strong or Eventual |
| Global Distribution | Turnkey multi-region writes | Global Tables |
| Throughput | RU/s (provisioned or serverless) | RCU/WCU (provisioned or on-demand) |
| Serverless | Yes | Yes (on-demand mode) |
| Change Feed | Built-in | DynamoDB Streams |
| TTL | Per-container or per-item | Per-item |
| Backup | Continuous (point-in-time) | On-demand + PITR |
| Indexing | Automatic (all properties) | Primary key + GSI/LSI |
| Query Language | SQL-like syntax | PartiQL / Key-Value |

### Request Units (RU)
A Request Unit is a normalized measure of request cost:
- Point read (1 KB document by ID + partition key): **1 RU**
- Insert (1 KB document): **~5 RU**
- Simple query: **~3 RU**
- Complex cross-partition query: **varies widely**

## Best Practices Implemented

1. **Serverless Mode**: Cost-effective for lab/dev workloads
2. **Session Consistency**: Best balance for most applications
3. **Meaningful Partition Keys**: `/userId` and `/eventType` for even distribution
4. **TTL on Events**: Automatic cleanup of stale data
5. **Unique Keys**: Prevent duplicate emails in users container
6. **Targeted Indexing**: Exclude unnecessary paths in events container
7. **Continuous Backup**: Point-in-time restore capability
8. **RBAC Access**: Managed Identity with built-in data contributor role

## Troubleshooting

### Common Issues

1. **"Request rate too large" (429 error):**
   - You've exceeded provisioned RU/s
   - In serverless mode, this shouldn't happen under normal load
   - Solution: Reduce query complexity or wait for retry

2. **Cross-partition query is slow:**
   - Query doesn't include the partition key in the WHERE clause
   - Solution: Include partition key or redesign data model

3. **Document not found:**
   - You must provide both `id` and the partition key value for point reads
   - Cosmos DB `id` is unique only within a partition

4. **High RU cost for queries:**
   - Check indexing policy — missing indexes cause full scans
   - Use `SELECT` specific fields instead of `SELECT *`
   - Filter on the partition key whenever possible

5. **Account creation is slow:**
   - Cosmos DB accounts take 5-10 minutes to provision
   - This is normal; be patient

## Clean Up

```bash
terraform destroy
```

## Congratulations!

You've completed the full Azure Fundamentals Lab series! Here's everything you've built:

| Lab | Topic | Service Category |
|-----|-------|-----------------|
| 1 | VNet Networking | IaaS — Networking |
| 2 | Virtual Machines | IaaS — Compute |
| 3 | Load Balancing | IaaS — Networking |
| 4 | VM Scale Sets | IaaS — Compute |
| 5 | Azure Database for MySQL | PaaS — Relational Database |
| 6 | Blob Storage | PaaS — Storage |
| 7 | RBAC & Managed Identities | Security & Identity |
| 8 | Azure Monitor | Operations & Monitoring |
| 9 | App Service | PaaS — Compute |
| 10 | Azure Functions | Serverless — Compute |
| **11** | **Cosmos DB** | **PaaS — NoSQL Database** |

You now have hands-on experience across the full Azure spectrum: **IaaS, PaaS, Serverless, Security, and Operations**.

## Next Steps
- Get certified: [AZ-900: Azure Fundamentals](https://learn.microsoft.com/certifications/azure-fundamentals/)
- Level up: [AZ-104: Azure Administrator](https://learn.microsoft.com/certifications/azure-administrator/)
- Explore: [Azure Kubernetes Service (AKS)](https://learn.microsoft.com/azure/aks/)
- Build: [Azure DevOps CI/CD Pipelines](https://learn.microsoft.com/azure/devops/)

## Additional Resources
- [Azure Cosmos DB Documentation](https://learn.microsoft.com/azure/cosmos-db/)
- [Cosmos DB Capacity Calculator](https://cosmos.azure.com/capacitycalculator/)
- [Data Modeling in Cosmos DB](https://learn.microsoft.com/azure/cosmos-db/nosql/modeling-data)
- [Partition Key Best Practices](https://learn.microsoft.com/azure/cosmos-db/partitioning-overview)
