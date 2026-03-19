# Lab 5: Azure Database for MySQL

## Understanding Azure Database for MySQL
Azure Database for MySQL is a fully managed relational database service based on the MySQL community edition. It provides built-in high availability, automated backups, patching, and monitoring with no infrastructure to manage.

## Learning Objectives
By the end of this lab, you will:
- Understand managed database services in Azure
- Create an Azure Database for MySQL Flexible Server
- Configure database network security with private access
- Set up server parameters and firewall rules
- Connect applications to the database
- Understand backup and maintenance windows

## Prerequisites
- Completed [Lab 4: VM Scale Sets](lab-04-vmss.md)
- Basic understanding of relational databases

## Cost Information
**Estimated Additional Monthly Cost: ~$15.00**
- MySQL Flexible Server (Burstable B1s): ~$12.50/month
- Storage (20 GB): ~$2.30/month
- Backup storage: First 100% of provisioned storage free
- **Total**: ~$15/month additional

## Architecture Overview
This lab adds a managed database to your infrastructure:
- Azure Database for MySQL Flexible Server in a private subnet
- Private DNS zone for name resolution
- Database server firewall rules
- Secrets stored in Azure Key Vault

```mermaid
graph TB
    subgraph RG["Resource Group"]
        subgraph VNet["VNet 10.0.0.0/16"]
            subgraph Public["Public Subnets"]
                VMSS["VM Scale Set"]
            end
            subgraph DBSub["Database Subnet\n10.0.20.0/24"]
                MySQL[("MySQL Flexible Server\nB_Standard_B1s")]
            end
        end
        KV["Key Vault\nDB credentials"]
        DNS["Private DNS Zone\nmysql.database.azure.com"]
    end

    VMSS --> MySQL
    DNS -.->|resolves| MySQL
    KV -.->|stores secrets for| MySQL

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class MySQL,DBSub,KV,DNS new
    class VMSS existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Database Subnet Configuration

**Add a dedicated database subnet to your `main.tf`:**

```hcl
# =============================================================================
# DATABASE SUBNET
# =============================================================================

# Dedicated subnet for MySQL Flexible Server (requires delegation)
resource "azurerm_subnet" "database" {
  name                 = "${var.project_name}-database"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.20.0/24"]

  # MySQL Flexible Server requires subnet delegation
  delegation {
    name = "mysql-delegation"

    service_delegation {
      name    = "Microsoft.DBforMySQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}
```

## Private DNS Zone

**Add to your `main.tf`:**

```hcl
# =============================================================================
# PRIVATE DNS ZONE
# =============================================================================

# Private DNS zone for MySQL Flexible Server
resource "azurerm_private_dns_zone" "mysql" {
  name                = "${var.project_name}.mysql.database.azure.com"
  resource_group_name = azurerm_resource_group.main.name

  tags = {
    Name = "${var.project_name}-mysql-dns"
  }
}

# Link the Private DNS zone to the VNet
resource "azurerm_private_dns_zone_virtual_network_link" "mysql" {
  name                  = "${var.project_name}-mysql-dns-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.mysql.name
  virtual_network_id    = azurerm_virtual_network.main.id

  tags = {
    Name = "${var.project_name}-mysql-dns-link"
  }
}
```

## Key Vault for Secrets

**Add to your `main.tf`:**

```hcl
# =============================================================================
# KEY VAULT FOR DATABASE SECRETS
# =============================================================================

data "azurerm_client_config" "current" {}

# Generate a random password for the database
resource "random_password" "db_password" {
  length  = 16
  special = true
}

resource "azurerm_key_vault" "main" {
  name                = "${var.project_name}-kv-${random_string.suffix.result}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  # Allow the current user to manage secrets
  access_policy {
    tenant_id = data.azurerm_client_config.current.tenant_id
    object_id = data.azurerm_client_config.current.object_id

    secret_permissions = [
      "Get", "List", "Set", "Delete", "Purge"
    ]
  }

  tags = {
    Name = "${var.project_name}-key-vault"
  }
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# Store database password in Key Vault
resource "azurerm_key_vault_secret" "db_password" {
  name         = "db-admin-password"
  value        = random_password.db_password.result
  key_vault_id = azurerm_key_vault.main.id
}
```

## MySQL Flexible Server

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE DATABASE FOR MYSQL FLEXIBLE SERVER
# =============================================================================

resource "azurerm_mysql_flexible_server" "main" {
  name                   = "${var.project_name}-mysql"
  resource_group_name    = azurerm_resource_group.main.name
  location               = azurerm_resource_group.main.location
  administrator_login    = "mysqladmin"
  administrator_password = random_password.db_password.result

  # Compute configuration
  sku_name = "B_Standard_B1s"  # Burstable tier, cost-effective

  # Storage configuration
  storage {
    size_gb           = 20    # Minimum storage
    auto_grow_enabled = true  # Auto-grow when running low
  }

  # MySQL version
  version = "8.0.21"

  # Network configuration - private access via VNet
  delegated_subnet_id = azurerm_subnet.database.id
  private_dns_zone_id = azurerm_private_dns_zone.mysql.id

  # Backup configuration
  backup_retention_days        = 7
  geo_redundant_backup_enabled = false  # Set to true for production

  # Maintenance window
  maintenance_window {
    day_of_week  = 0  # Sunday
    start_hour   = 4
    start_minute = 0
  }

  # High availability (disabled for cost in lab)
  # high_availability {
  #   mode = "ZoneRedundant"
  # }

  tags = {
    Name        = "${var.project_name}-mysql"
    Environment = "lab"
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.mysql]
}

# Create a database
resource "azurerm_mysql_flexible_database" "main" {
  name                = "labdb"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  charset             = "utf8mb4"
  collation           = "utf8mb4_unicode_ci"
}
```

## MySQL Server Parameters (Optional)

**Add to your `main.tf`:**

```hcl
# =============================================================================
# SERVER PARAMETERS (OPTIONAL)
# =============================================================================

resource "azurerm_mysql_flexible_server_configuration" "slow_query_log" {
  name                = "slow_query_log"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  value               = "ON"
}

resource "azurerm_mysql_flexible_server_configuration" "long_query_time" {
  name                = "long_query_time"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  value               = "2"
}
```

## Update Outputs

**Add database-related outputs:**

```hcl
# =============================================================================
# DATABASE OUTPUTS
# =============================================================================

output "mysql_server_fqdn" {
  description = "MySQL server fully qualified domain name"
  value       = azurerm_mysql_flexible_server.main.fqdn
  sensitive   = true
}

output "mysql_database_name" {
  description = "Name of the database"
  value       = azurerm_mysql_flexible_database.main.name
}

output "mysql_admin_username" {
  description = "Database admin username"
  value       = azurerm_mysql_flexible_server.main.administrator_login
  sensitive   = true
}

output "key_vault_name" {
  description = "Name of the Key Vault storing database secrets"
  value       = azurerm_key_vault.main.name
}
```

## Deploy the Database

```bash
terraform plan
terraform apply
```

**Note**: MySQL Flexible Server deployment can take 5-15 minutes.

## Verification and Testing

### Lab Exercise 5A: Database Connection Test

1. **Get database connection information:**
   ```bash
   # Get MySQL server FQDN (sensitive output)
   terraform output mysql_server_fqdn

   # Get the password from Key Vault
   az keyvault secret show \
     --vault-name $(terraform output -raw key_vault_name) \
     --name db-admin-password \
     --query value --output tsv
   ```

2. **Connect to a VMSS instance:**
   ```bash
   # Run a command on a VMSS instance
   az vmss run-command invoke --resource-group azure-lab-rg \
     --name azure-lab-vmss --instance-id 0 \
     --command-id RunShellScript \
     --scripts "apt-get install -y mysql-client"
   ```

3. **Test database connection from the VM:**
   ```bash
   az vmss run-command invoke --resource-group azure-lab-rg \
     --name azure-lab-vmss --instance-id 0 \
     --command-id RunShellScript \
     --scripts "mysql -h <MYSQL_FQDN> -u mysqladmin -p<PASSWORD> -e 'SELECT 1'"
   ```

### Lab Exercise 5B: Database Operations

1. **Create a sample table and data:**
   ```sql
   -- Once connected to MySQL
   USE labdb;

   CREATE TABLE visitors (
       id INT PRIMARY KEY AUTO_INCREMENT,
       hostname VARCHAR(100),
       visit_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
       ip_address VARCHAR(45)
   );

   -- Insert sample data
   INSERT INTO visitors (hostname, ip_address)
   VALUES ('vmss-instance-0', '10.0.1.5');

   -- Query data
   SELECT * FROM visitors;

   -- Show database info
   SHOW TABLES;
   SELECT DATABASE();
   ```

2. **Test from multiple instances:**
   - Connect to different VMSS instances
   - Insert data from each instance
   - Verify data persistence across instances

### Lab Exercise 5C: Backup and Recovery

1. **Check automated backups in the portal:**
   - Go to Azure Database for MySQL → your server
   - Click "Backup and restore"
   - View available backup points

2. **Restore to a point in time (demonstration):**
   ```bash
   # List available restore points
   az mysql flexible-server backup list \
     --resource-group azure-lab-rg \
     --name azure-lab-mysql --output table
   ```

## Understanding the Components

### Azure Database for MySQL Tiers
| Tier | Use Case | vCores | Storage |
|------|----------|--------|---------|
| Burstable | Dev/test, low CPU | 1-20 | Up to 16 TB |
| General Purpose | Production workloads | 2-96 | Up to 16 TB |
| Business Critical | High performance | 2-96 | Up to 16 TB |

### Private Access vs Public Access
- **Private Access**: Database only accessible within the VNet (more secure)
- **Public Access**: Database accessible via firewall rules from the internet
- **Best Practice**: Use private access for production workloads

### Azure DB vs AWS RDS Comparison
| Feature | Azure Database for MySQL | AWS RDS MySQL |
|---------|------------------------|---------------|
| Deployment | Flexible Server | DB Instance |
| Private Access | Subnet delegation + Private DNS | DB Subnet Group |
| Secrets | Key Vault | Secrets Manager |
| HA | Zone Redundant HA | Multi-AZ |
| Backups | Automated, up to 35 days | Automated, up to 35 days |

## Best Practices Implemented

1. **Security**:
   - Database in private subnet (no public access)
   - Password stored in Key Vault
   - Subnet delegation for network isolation
   - Encrypted storage by default

2. **Availability**:
   - Automated backups
   - Maintenance window during off-peak hours
   - Auto-grow storage to prevent outages

3. **Performance**:
   - Slow query logging enabled
   - Appropriate SKU for workload

## Troubleshooting

### Common Issues

1. **Cannot connect to database:**
   - Verify VM is in the same VNet
   - Check private DNS resolution
   - Ensure subnet delegation is configured

2. **Deployment fails:**
   - Check that the subnet has no other resources
   - Verify subnet delegation is correct
   - Ensure the server name is globally unique

3. **Performance issues:**
   - Review slow query log
   - Consider upgrading SKU tier
   - Check connection pooling settings

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 6: Azure Blob Storage](lab-06-blob-storage.md)
- Learn about object storage
- Integrate storage with your web application

## Additional Resources
- [Azure Database for MySQL Documentation](https://learn.microsoft.com/azure/mysql/)
- [MySQL Flexible Server Overview](https://learn.microsoft.com/azure/mysql/flexible-server/overview)
- [Private Access Documentation](https://learn.microsoft.com/azure/mysql/flexible-server/concepts-networking-vnet)
