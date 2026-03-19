# Azure Fundamentals Lab

A comprehensive, hands-on learning repository for mastering Azure cloud infrastructure using Terraform. This lab series takes you from basic networking concepts to production-ready, monitored infrastructure through practical exercises.

## Learning Path Overview

This lab series is designed as a progressive learning experience. Each lab builds upon the previous one, culminating in a complete, production-ready Azure infrastructure.

### Lab Series

| Lab | Focus Area | Duration | Cost Impact |
|-----|------------|----------|-------------|
| [Lab 1: VNet Networking](lab-01-vnet.md) | Foundation networking, subnets, routing | 30 mins | Free |
| [Lab 2: VM Compute](lab-02-vm.md) | Virtual machines, NSGs, SSH access | 45 mins | ~$15/month |
| [Lab 3: Load Balancing](lab-03-lb.md) | Azure Load Balancer, high availability | 30 mins | ~$20/month |
| [Lab 4: VM Scale Sets](lab-04-vmss.md) | Dynamic scaling, autoscale rules | 45 mins | Variable |
| [Lab 5: Azure Database](lab-05-azure-db.md) | Managed MySQL, backups, private access | 30 mins | ~$15/month |
| [Lab 6: Blob Storage](lab-06-blob-storage.md) | Object storage, versioning, lifecycle | 30 mins | ~$5/month |
| [Lab 7: RBAC & Identity](lab-07-rbac.md) | Role assignments, managed identities, Entra ID | 45 mins | Free |
| [Lab 8: Azure Monitor](lab-08-monitor.md) | Dashboards, alerts, Log Analytics | 60 mins | ~$5/month |
| [Lab 9: App Service](lab-09-app-service.md) | PaaS web hosting, deployment, VNet integration | 45 mins | ~$13/month |
| [Lab 10: Azure Functions](lab-10-azure-functions.md) | Serverless compute, triggers, bindings | 45 mins | ~$0-2/month |
| [Lab 11: Cosmos DB](lab-11-cosmos-db.md) | NoSQL database, partitioning, global distribution | 45 mins | ~$0-25/month |

**Total Estimated Cost**: ~$75-120/month for complete infrastructure

### Architecture Diagram

```mermaid
graph TB
    Internet((Internet))

    Internet -->|HTTP| LB
    Internet -->|HTTPS| AppSvc
    Internet -->|HTTPS| Func

    subgraph AZ["Resource Group: azure-lab-rg"]
        LB["Load Balancer\nLab 3"]

        subgraph VNet["VNet 10.0.0.0/16 — Lab 1"]
            subgraph pub["Public Subnets"]
                VMSS["VM Scale Set\nLabs 2 & 4"]
            end
            subgraph priv["Private Subnets"]
                MySQL[("MySQL Server\nLab 5")]
            end
            subgraph appsub["Integration Subnet"]
                VNetInt["VNet Integration"]
            end
        end

        AppSvc["App Service\nLab 9"]
        Func["Azure Functions\nLab 10"]
        KV["Key Vault\nLab 5"]
        Blob["Blob Storage\nLab 6"]
        Cosmos[("Cosmos DB\nLab 11")]
        MI["Managed Identity & RBAC\nLab 7"]
        Monitor["Azure Monitor\nLab 8"]
        LA["Log Analytics\nLab 8"]
        AI["App Insights\nLab 10"]
    end

    LB --> VMSS
    VMSS --> MySQL
    AppSvc --> VNetInt --> MySQL
    Func --> Blob
    Func --> Cosmos
    AppSvc --> Cosmos
    KV -.->|secrets| MySQL
    MI -.->|auth| VMSS
    MI -.->|auth| AppSvc
    MI -.->|auth| Func
    Monitor --> LA
    AI --> Func
    AI --> AppSvc
```

## Quick Start Guide

### Prerequisites Checklist

- [ ] **Azure Account** with an active subscription ([Free Account](https://azure.microsoft.com/free/))
- [ ] **Azure CLI** installed and configured ([Installation Guide](https://learn.microsoft.com/cli/azure/install-azure-cli))
- [ ] **Terraform** v1.0+ installed ([Download](https://developer.hashicorp.com/terraform/downloads))
- [ ] **SSH key pair** for VM access
- [ ] **Text editor** (VS Code recommended)

### Initial Setup

1. **Clone this repository**:
   ```bash
   git clone https://github.com/YourUsername/azure-fundamentals-lab
   cd azure-fundamentals-lab
   ```

2. **Log in to Azure**:
   ```bash
   az login
   # Or use a specific tenant: az login --tenant <TENANT_ID>
   ```

3. **Verify setup**:
   ```bash
   az account show
   terraform version
   ```

### Azure Subscription Configuration

#### Set Active Subscription:
```bash
az account set --subscription "Your-Subscription-Name-or-ID"
```

#### For PowerShell (Windows):
```powershell
$env:ARM_SUBSCRIPTION_ID = "your-subscription-id"
```

#### Alternative: Direct Provider Configuration
```hcl
provider "azurerm" {
  features {}
  subscription_id = "your-subscription-id"
}
```

## Azure Fundamentals

### Core Azure Concepts

#### **Regions and Availability Zones**
- **Region**: Physical locations worldwide (e.g., East US, West Europe)
- **Availability Zone**: Isolated data centers within a region (typically 3 per region)
- **Best Practice**: Deploy across multiple AZs for high availability

#### **Azure Global Infrastructure**
```
Region (East US)
├── Availability Zone 1
├── Availability Zone 2
└── Availability Zone 3
```

#### **Azure Service Categories**
- **Compute**: Virtual Machines, Functions, Container Apps, AKS
- **Storage**: Blob Storage, Files, Queue, Table
- **Database**: Azure SQL, Azure Database for MySQL/PostgreSQL, Cosmos DB
- **Networking**: Virtual Network, Load Balancer, Application Gateway, Front Door
- **Security**: Entra ID, RBAC, Key Vault, Defender for Cloud

### Azure Well-Architected Framework

Our labs implement the five pillars:

1. **Operational Excellence** - Monitoring, automation, improvement
2. **Security** - RBAC, encryption, network security
3. **Reliability** - Availability Zones, scaling, backup
4. **Performance Efficiency** - Right-sizing, monitoring
5. **Cost Optimization** - Resource management, monitoring

## Terraform Fundamentals

### Infrastructure as Code Benefits
- **Version Control**: Track infrastructure changes
- **Reproducibility**: Consistent environments
- **Collaboration**: Team-based infrastructure management
- **Documentation**: Self-documenting infrastructure

### Terraform Workflow
```bash
terraform init      # Initialize working directory
terraform plan      # Preview changes
terraform apply     # Create/update infrastructure
terraform destroy   # Remove infrastructure
```

### Terraform Best Practices Implemented
- **State Management**: Remote state with locking
- **Module Structure**: Reusable, maintainable code
- **Variable Management**: Environment-specific configurations
- **Output Values**: Important resource information
- **Tagging Strategy**: Consistent resource identification

### Key Terraform Concepts

#### **Resources**
```hcl
resource "azurerm_linux_virtual_machine" "example" {
  name                = "example-vm"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  size                = "Standard_B1s"

  tags = {
    Environment = "lab"
  }
}
```

#### **Variables**
```hcl
variable "vm_size" {
  description = "Azure VM size"
  type        = string
  default     = "Standard_B1s"
}
```

#### **Outputs**
```hcl
output "vm_public_ip" {
  description = "Public IP of the VM"
  value       = azurerm_public_ip.example.ip_address
}
```

## Cost Management

### Understanding Azure Pricing
- **Pay-As-You-Go**: Pay-per-use, no long-term commitment
- **Reserved Instances**: 1-3 year commitments for significant savings
- **Spot VMs**: Unused capacity at reduced rates
- **Free Tier**: 12 months of select free services for new accounts

### Cost Optimization Strategies
1. **Right-sizing**: Match VM size to workload
2. **Auto Scaling**: Scale resources based on demand
3. **Reserved Capacity**: For predictable workloads
4. **Monitoring**: Track usage and costs regularly
5. **Lifecycle Management**: Automated data tiering

### Lab Cost Breakdown
```
Monthly Estimated Costs:
├── VMs (2x Standard_B1s)   ~$15
├── Azure DB for MySQL      ~$15
├── Load Balancer           ~$20
├── Blob Storage            ~$5
├── Azure Monitor           ~$5
├── App Service (B1)        ~$13
├── Azure Functions         ~$1
├── Cosmos DB (Serverless)  ~$1
├── Data Transfer           ~$5
└── NAT Gateway             ~$32
Total: ~$112/month
```

## Security Best Practices

### Azure Security Fundamentals
- **Principle of Least Privilege**: Minimum required permissions via RBAC
- **Defense in Depth**: Multiple security layers
- **Encryption**: Data at rest and in transit
- **Monitoring**: Comprehensive logging and alerting

### Security Features Implemented
1. **Managed Identities**: Service-to-service authentication without secrets
2. **Network Security Groups (NSGs)**: Subnet and NIC-level firewalls
3. **Virtual Network**: Network isolation
4. **Activity Log**: Control plane logging
5. **Encryption**: Disk, database, and storage encryption
6. **Key Vault**: Centralized secrets management

## Monitoring and Observability

### Azure Monitor Components
- **Metrics**: Quantitative data about resources
- **Logs**: Application and system log data via Log Analytics
- **Alerts**: Automated responses to metric thresholds
- **Dashboards**: Visual representation of metrics
- **Application Insights**: Application performance management

### Monitoring Strategy
1. **Infrastructure Monitoring**: CPU, memory, disk, network
2. **Application Monitoring**: Response times, error rates
3. **Business Monitoring**: User activity, revenue metrics
4. **Security Monitoring**: Failed logins, unusual activity

## Learning Objectives

### By Lab Completion, You Will:
- **Understand** Azure core services and their interactions
- **Design** secure, scalable cloud architectures
- **Implement** infrastructure as code with Terraform
- **Configure** comprehensive monitoring and alerting
- **Apply** Azure Well-Architected Framework principles
- **Manage** costs and optimize resource usage
- **Troubleshoot** common infrastructure issues

### Skills Gained
- VNet design and implementation
- VM management and scaling
- Load balancer configuration
- Managed database design with Azure Database for MySQL
- Object storage with Azure Blob Storage
- RBAC and Managed Identity implementation
- Azure Monitor setup
- PaaS web app hosting with App Service
- Serverless compute with Azure Functions
- NoSQL data modeling with Cosmos DB
- Terraform infrastructure automation

## Getting Started

1. **Start with [Lab 1: VNet Networking](lab-01-vnet.md)** - Foundation networking concepts
2. **Follow the sequence** - Each lab builds on the previous
3. **Complete exercises** - Hands-on practice reinforces learning
4. **Experiment** - Modify configurations to deepen understanding

## Cleanup Instructions

**Important**: Always clean up resources to avoid unnecessary charges!

```bash
# Destroy all infrastructure
terraform destroy

# Verify removal
az resource list --resource-group azure-lab-rg --output table
```

## Troubleshooting

### Common Issues and Solutions

#### **Authentication Errors**
```
Error: building AzureRM Client: obtain subscription() from Azure CLI
```
**Solution**: Run `az login` and set the correct subscription

#### **Permission Denied**
```
Error: authorization.RoleAssignmentsClient#Create: AuthorizationFailed
```
**Solution**: Ensure your account has the required RBAC role (e.g., Contributor)

#### **Resource Conflicts**
```
Error: A resource with the ID already exists
```
**Solution**: Check resource dependencies and Terraform state

#### **Quota Exceeded**
```
Error: OperationNotAllowed: Operation could not be completed as it results in exceeding approved quota
```
**Solution**: Request a quota increase via the Azure portal or use a different region

### Getting Help
- **Azure Documentation**: [learn.microsoft.com/azure](https://learn.microsoft.com/azure/)
- **Terraform Documentation**: [terraform.io/docs](https://terraform.io/docs)
- **Azure Support**: Use Azure Support Center for technical issues
- **Community**: Stack Overflow, Reddit r/azure

## Additional Resources

### Azure Learning Resources
- [Microsoft Learn - Azure](https://learn.microsoft.com/training/azure/)
- [Azure Well-Architected Framework](https://learn.microsoft.com/azure/well-architected/)
- [Azure Samples GitHub](https://github.com/Azure-Samples)
- [Azure Architecture Center](https://learn.microsoft.com/azure/architecture/)

### Terraform Resources
- [Terraform AzureRM Provider](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs)
- [Terraform Best Practices](https://www.terraform.io/docs/cloud/guides/recommended-practices/index.html)
- [HashiCorp Learn](https://learn.hashicorp.com/terraform)

---

**Ready to start your Azure journey? Begin with [Lab 1: VNet Networking](lab-01-vnet.md)!**

**Already comfortable with VMs? Jump to [Lab 9: App Service](lab-09-app-service.md) for PaaS and Serverless!**
