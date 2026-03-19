# Lab 6: Azure Blob Storage

## Understanding Azure Blob Storage
Azure Blob Storage is Microsoft's object storage solution for the cloud. It's optimized for storing massive amounts of unstructured data such as text, binary data, images, and documents. It's the Azure equivalent of AWS S3.

## Learning Objectives
By the end of this lab, you will:
- Understand object storage concepts
- Create and configure Azure Storage Accounts
- Implement blob storage security best practices
- Enable versioning and lifecycle management
- Configure access via Managed Identities
- Upload and manage blobs

## Prerequisites
- Completed [Lab 5: Azure Database for MySQL](lab-05-azure-db.md)
- Understanding of RBAC roles

## Cost Information
**Estimated Additional Monthly Cost: ~$1.00**
- Storage (Hot tier): $0.018/GB per month
- PUT/POST operations: $0.05 per 10,000 requests
- GET operations: $0.004 per 10,000 requests
- **Total**: Very low for typical lab usage (~$1/month)

## Architecture Overview
This lab adds object storage to your infrastructure:
- Storage Account with blob container
- Versioning and soft delete enabled
- Lifecycle management rules
- Managed Identity access from VMs

```mermaid
graph TB
    subgraph RG["Resource Group"]
        subgraph VNet["VNet"]
            VMSS["VM Scale Set"]
        end
        SA["Storage Account"]
        subgraph Blob["Blob Containers"]
            C1["app-data"]
        end
        LC["Lifecycle Rules\nHot to Cool to Archive"]
    end

    VMSS -->|Managed Identity| SA
    SA --> Blob
    LC -.->|manages tiers| C1

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class SA,C1,Blob,LC new
    class VMSS existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Storage Account Configuration

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE STORAGE ACCOUNT
# =============================================================================

# Storage Account for application data
resource "azurerm_storage_account" "main" {
  name                     = "${replace(var.project_name, "-", "")}sa${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"  # Locally redundant (use GRS for production)
  account_kind             = "StorageV2"
  min_tls_version          = "TLS1_2"

  # Enable blob versioning
  blob_properties {
    versioning_enabled = true

    # Soft delete for blobs (recover accidentally deleted blobs)
    delete_retention_policy {
      days = 7
    }

    # Soft delete for containers
    container_delete_retention_policy {
      days = 7
    }
  }

  # Deny public access to blobs by default
  allow_nested_items_to_be_public = false

  tags = {
    Name        = "${var.project_name}-storage"
    Environment = "lab"
    Purpose     = "Application data and static content"
  }
}
```

## Blob Container Configuration

**Add to your `main.tf`:**

```hcl
# =============================================================================
# BLOB CONTAINERS
# =============================================================================

# Main application data container
resource "azurerm_storage_container" "app_data" {
  name                  = "app-data"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"  # No anonymous access
}

# Static content container
resource "azurerm_storage_container" "static" {
  name                  = "static-content"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

# Logs container
resource "azurerm_storage_container" "logs" {
  name                  = "logs"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}
```

## Lifecycle Management

**Add to your `main.tf`:**

```hcl
# =============================================================================
# LIFECYCLE MANAGEMENT
# =============================================================================

resource "azurerm_storage_management_policy" "main" {
  storage_account_id = azurerm_storage_account.main.id

  rule {
    name    = "lifecycle-rule"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["app-data/"]
    }

    actions {
      base_blob {
        # Move to Cool tier after 30 days
        tier_to_cool_after_days_since_modification_greater_than = 30
        # Move to Archive tier after 90 days
        tier_to_archive_after_days_since_modification_greater_than = 90
        # Delete after 365 days
        delete_after_days_since_modification_greater_than = 365
      }
      snapshot {
        delete_after_days_since_creation_greater_than = 90
      }
      version {
        delete_after_days_since_creation = 90
      }
    }
  }

  rule {
    name    = "logs-lifecycle-rule"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["logs/"]
    }

    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than = 7
        delete_after_days_since_modification_greater_than = 30
      }
    }
  }
}
```

## Managed Identity for VM Access

**Add to your `main.tf`:**

```hcl
# =============================================================================
# MANAGED IDENTITY FOR STORAGE ACCESS
# =============================================================================

# User-assigned Managed Identity for VMs to access storage
resource "azurerm_user_assigned_identity" "vm_identity" {
  name                = "${var.project_name}-vm-identity"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  tags = {
    Name = "${var.project_name}-vm-identity"
  }
}

# Assign "Storage Blob Data Contributor" role to the managed identity
resource "azurerm_role_assignment" "vm_storage_contributor" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.vm_identity.principal_id
}

# Assign "Storage Blob Data Reader" role as well
resource "azurerm_role_assignment" "vm_storage_reader" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.vm_identity.principal_id
}
```

## Sample Blob Objects

**Add some sample objects:**

```hcl
# =============================================================================
# SAMPLE BLOB OBJECTS
# =============================================================================

# Upload sample static content
resource "azurerm_storage_blob" "sample_html" {
  name                   = "sample.html"
  storage_account_name   = azurerm_storage_account.main.name
  storage_container_name = azurerm_storage_container.static.name
  type                   = "Block"
  content_type           = "text/html"
  source_content         = <<-HTML
    <!DOCTYPE html>
    <html>
    <head><title>Sample Static Content</title></head>
    <body>
        <h1>Hello from Azure Blob Storage!</h1>
        <p>This is a sample static file stored in Blob Storage.</p>
    </body>
    </html>
  HTML
}

# Upload sample JSON configuration
resource "azurerm_storage_blob" "sample_config" {
  name                   = "app-config.json"
  storage_account_name   = azurerm_storage_account.main.name
  storage_container_name = azurerm_storage_container.app_data.name
  type                   = "Block"
  content_type           = "application/json"
  source_content = jsonencode({
    app_name         = var.project_name
    environment      = "lab"
    database_enabled = true
    storage_enabled  = true
    features = [
      "vm-scale-sets",
      "load-balancing",
      "database",
      "object-storage"
    ]
  })
}
```

## Update Outputs

**Add storage-related outputs:**

```hcl
# =============================================================================
# STORAGE OUTPUTS
# =============================================================================

output "storage_account_name" {
  description = "Name of the Storage Account"
  value       = azurerm_storage_account.main.name
}

output "storage_primary_blob_endpoint" {
  description = "Primary blob endpoint"
  value       = azurerm_storage_account.main.primary_blob_endpoint
}

output "managed_identity_client_id" {
  description = "Client ID of the VM managed identity"
  value       = azurerm_user_assigned_identity.vm_identity.client_id
}
```

## Deploy the Storage

```bash
terraform plan
terraform apply
```

## Verification and Testing

### Lab Exercise 6A: Storage Account Verification

1. **Verify storage account in Azure Portal:**
   - Go to Storage Accounts → your account
   - Check blob containers are created
   - Verify versioning and soft delete are enabled

2. **List blobs via CLI:**
   ```bash
   az storage blob list \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name static-content \
     --auth-mode login --output table
   ```

### Lab Exercise 6B: Upload and Download Blobs

1. **Upload a file:**
   ```bash
   # Create a test file
   echo "Hello from Azure CLI" > test-upload.txt

   # Upload to blob storage
   az storage blob upload \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-upload.txt \
     --file test-upload.txt \
     --auth-mode login
   ```

2. **Download a file:**
   ```bash
   az storage blob download \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-upload.txt \
     --file downloaded-file.txt \
     --auth-mode login
   ```

3. **List all blobs:**
   ```bash
   az storage blob list \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --auth-mode login --output table
   ```

### Lab Exercise 6C: Versioning Test

1. **Upload a new version of a file:**
   ```bash
   echo "Updated content v2" > test-upload.txt

   az storage blob upload \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-upload.txt \
     --file test-upload.txt \
     --auth-mode login --overwrite
   ```

2. **View blob versions:**
   ```bash
   az storage blob list \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --include v \
     --auth-mode login --output table
   ```

### Lab Exercise 6D: Soft Delete Test

1. **Delete a blob:**
   ```bash
   az storage blob delete \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-upload.txt \
     --auth-mode login
   ```

2. **View soft-deleted blobs:**
   ```bash
   az storage blob list \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --include d \
     --auth-mode login --output table
   ```

3. **Undelete the blob:**
   ```bash
   az storage blob undelete \
     --account-name $(terraform output -raw storage_account_name) \
     --container-name app-data \
     --name test-upload.txt \
     --auth-mode login
   ```

## Understanding the Components

### Storage Account Types
| Account Kind | Use Case | Performance Tiers |
|-------------|----------|-------------------|
| StorageV2 (General Purpose v2) | Most scenarios | Standard, Premium |
| BlobStorage | Blob-only (legacy) | Standard |
| BlockBlobStorage | High-performance blobs | Premium |

### Access Tiers
| Tier | Use Case | Storage Cost | Access Cost |
|------|----------|-------------|-------------|
| Hot | Frequently accessed | Higher | Lower |
| Cool | Infrequently accessed (30+ days) | Lower | Higher |
| Archive | Rarely accessed (180+ days) | Lowest | Highest |

### Azure Blob vs AWS S3 Comparison
| Feature | Azure Blob Storage | AWS S3 |
|---------|-------------------|--------|
| Container | Storage Account + Container | Bucket |
| Tiers | Hot / Cool / Archive | Standard / IA / Glacier |
| Versioning | Blob Versioning | Object Versioning |
| Access Control | RBAC + Managed Identity | IAM Policies + Bucket Policy |
| Static Web Hosting | Static Website in Storage | S3 Static Hosting |
| Lifecycle | Management Policies | Lifecycle Rules |
| Encryption | Enabled by default (AES-256) | AES-256 / KMS |

## Best Practices Implemented

1. **Security**:
   - No public blob access
   - TLS 1.2 enforced
   - Managed Identity for access (no keys)
   - Encryption at rest by default

2. **Data Protection**:
   - Versioning enabled
   - Soft delete for blobs and containers
   - Lifecycle management for cost control

3. **Cost Optimization**:
   - Lifecycle rules to tier data automatically
   - Log data deleted after 30 days
   - LRS replication for lab (use GRS for production)

## Troubleshooting

### Common Issues

1. **Authorization failed:**
   - Ensure RBAC role is assigned (takes up to 5 minutes to propagate)
   - Use `--auth-mode login` instead of storage keys
   - Verify `az login` session is valid

2. **Container not found:**
   - Check storage account name is correct
   - Verify container exists

3. **Lifecycle rules not applying:**
   - Rules run once a day (not immediately)
   - Verify filter prefixes match blob names

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 7: RBAC and Managed Identities](lab-07-rbac.md)
- Learn about comprehensive identity and access management
- Implement production-grade security practices

## Additional Resources
- [Azure Blob Storage Documentation](https://learn.microsoft.com/azure/storage/blobs/)
- [Storage Account Overview](https://learn.microsoft.com/azure/storage/common/storage-account-overview)
- [Blob Storage Best Practices](https://learn.microsoft.com/azure/storage/blobs/storage-performance-checklist)
