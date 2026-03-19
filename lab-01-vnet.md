# Lab 1: VNet and Networking Foundation

## Understanding VNet
A Virtual Network (VNet) is your private network in Azure. Think of it as your own data center in the cloud where you control IP ranges, subnets, and routing.

## Learning Objectives
By the end of this lab, you will:
- Understand the fundamentals of Azure Virtual Networks
- Create a VNet with public and private subnets
- Understand address spaces and CIDR blocks
- Know the role of Resource Groups in Azure
- Know which resources are free vs. paid

## Architecture Overview
This lab creates a foundational VNet infrastructure with:
- 1 Resource Group
- 1 VNet with DNS support enabled
- 2 Public subnets across different purposes
- 2 Private subnets for backend services
- Foundation for future Network Security Groups

```mermaid
graph TB
    subgraph RG["Resource Group: azure-lab-rg"]
        subgraph VNet["VNet: 10.0.0.0/16"]
            subgraph Public["Public Subnets"]
                PS1["public-1\n10.0.1.0/24"]
                PS2["public-2\n10.0.2.0/24"]
            end
            subgraph Private["Private Subnets"]
                PR1["private-1\n10.0.10.0/24"]
                PR2["private-2\n10.0.11.0/24"]
            end
        end
    end
```

## Prerequisites
- Completed Azure CLI and Terraform setup from main README
- Basic understanding of networking concepts

## Cost Information
**Lab 1 Total Cost: $0.00 (All resources are FREE!)**

**FREE Resources:**
- Resource Group
- Virtual Network (VNet)
- Subnets
- Route Tables
- Network Security Groups (added in later labs)

## Create the Terraform Configuration

Create a new directory for your lab:
```bash
mkdir azure-terraform-lab
cd azure-terraform-lab
```

**File: `main.tf`**
```hcl
# =============================================================================
# TERRAFORM CONFIGURATION
# =============================================================================
# This file creates a basic Azure VNet infrastructure with subnets
# suitable for hosting web applications with proper network isolation.

terraform {
  # Require Terraform version 1.0 or higher for stability and feature support
  required_version = ">= 1.0"

  # Specify required providers and their versions
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"  # Use AzureRM provider version 4.x (latest stable)
    }
  }
}

# Configure the Azure Provider
provider "azurerm" {
  features {}
}

# =============================================================================
# VARIABLES
# =============================================================================
# Variables allow customization of the infrastructure without modifying the code

# Azure region where all resources will be created
variable "location" {
  description = "Azure region"
  type        = string
  default     = "East US"  # Popular choice for its extensive service availability
}

# Project name used for consistent resource naming and tagging
variable "project_name" {
  description = "Project name for tagging"
  type        = string
  default     = "azure-lab"  # Will be prefixed to all resource names
}

# =============================================================================
# RESOURCE GROUP
# =============================================================================
# All Azure resources must belong to a Resource Group.
# A Resource Group is a logical container for managing and organizing resources.
# COST: FREE - Resource Groups do not incur charges

resource "azurerm_resource_group" "main" {
  name     = "${var.project_name}-rg"
  location = var.location

  tags = {
    Environment = "lab"
    Project     = var.project_name
  }
}

# =============================================================================
# NETWORKING INFRASTRUCTURE
# =============================================================================
#
# COST SUMMARY FOR LAB 1 (VNet Infrastructure):
# FREE RESOURCES:
#    - Resource Group
#    - Virtual Network (VNet)
#    - Subnets
#    - Route Tables and Route Table Associations
#    - Network Security Groups (when added in later labs)
#
# POTENTIAL COSTS IN FUTURE LABS:
#    - Virtual Machines (~$8.50/month for Standard_B1s)
#    - NAT Gateways (~$32/month + data processing charges)
#    - Load Balancers (~$20/month + data processing)
#    - Azure Database for MySQL (~$15/month)
#    - Data Transfer (charges for data leaving Azure)
#
# LAB 1 TOTAL COST: $0.00 (All resources are FREE!)
# =============================================================================

# Virtual Network (VNet)
# This creates an isolated network environment in Azure
# COST: FREE - VNets themselves do not incur charges
resource "azurerm_virtual_network" "main" {
  name                = "${var.project_name}-vnet"
  address_space       = ["10.0.0.0/16"]        # Private IP range (65,536 IP addresses)
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  tags = {
    Name        = "${var.project_name}-vnet"
    Environment = "lab"
  }
}

# =============================================================================
# SUBNETS
# =============================================================================

# Public Subnet 1
# This subnet is for resources that need internet access (e.g., load balancers, VMs)
# COST: FREE - Subnets do not incur charges
resource "azurerm_subnet" "public_1" {
  name                 = "${var.project_name}-public-1"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.1.0/24"]    # 256 IP addresses
}

# Public Subnet 2 (for high availability across zones)
# COST: FREE
resource "azurerm_subnet" "public_2" {
  name                 = "${var.project_name}-public-2"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.2.0/24"]    # 256 IP addresses
}

# Private Subnet 1
# This subnet is for backend resources (databases, internal services)
# No direct internet access - more secure
# COST: FREE
resource "azurerm_subnet" "private_1" {
  name                 = "${var.project_name}-private-1"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.10.0/24"]   # 256 IP addresses
}

# Private Subnet 2 (for high availability)
# COST: FREE
resource "azurerm_subnet" "private_2" {
  name                 = "${var.project_name}-private-2"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.11.0/24"]   # 256 IP addresses
}
```

## Deploy the VNet

```bash
# Log in to Azure
az login

# Set subscription (if you have multiple)
az account set --subscription "Your-Subscription-Name"

# Then run Terraform commands:
terraform init
terraform plan
terraform apply
```

## Verification Steps

### Lab Exercise 1
1. **Azure Portal Verification:**
   - Log into the [Azure Portal](https://portal.azure.com)
   - Navigate to Resource Groups and find your resource group
   - Click into the VNet and review subnets, address space
   - Note the address prefixes for each subnet

2. **Terraform Output Verification:**
   ```bash
   terraform show
   terraform state list
   ```

3. **Azure CLI Verification:**
   ```bash
   az network vnet show --resource-group azure-lab-rg --name azure-lab-vnet --output table
   az network vnet subnet list --resource-group azure-lab-rg --vnet-name azure-lab-vnet --output table
   ```

4. **Understanding the Architecture:**
   - Identify which subnets are public vs private by naming convention
   - Understand how NSGs (added later) will enforce traffic rules
   - Note the address space planning for future growth

## Key Concepts Learned

### Azure Networking Components
- **Resource Group**: Logical container for all Azure resources
- **VNet**: Isolated network environment (equivalent to AWS VPC)
- **Subnets**: Segments within your VNet
- **Address Space**: IP address ranges using CIDR notation
- **NSGs**: Network Security Groups (added in Lab 2) - act as firewalls

### Azure vs AWS Networking Comparison
| Concept | AWS | Azure |
|---------|-----|-------|
| Virtual Network | VPC | VNet |
| Firewall Rules | Security Groups | Network Security Groups (NSGs) |
| Internet Access | Internet Gateway | Built-in (public IPs) |
| Private DNS | Route 53 Private Zones | Azure Private DNS Zones |
| Resource Container | N/A (per-region) | Resource Group |

### Best Practices Implemented
- **Resource Grouping**: All related resources in a single Resource Group
- **Security**: Separation of public and private subnets
- **Scalability**: Room for IP address growth
- **Tagging**: Consistent resource naming and identification

## Troubleshooting

### Common Issues
1. **Terraform fails to authenticate**
   - Solution: Run `az login` and ensure your subscription is set

2. **Permission denied errors**
   - Solution: Verify your account has Contributor or Owner role on the subscription

3. **Resource name already exists**
   - Solution: Azure resource names must be unique within scope; change `project_name` variable

## Clean Up
```bash
terraform destroy
```
Type `yes` when prompted.

## Next Steps
- Proceed to [Lab 2: Virtual Machines and NSGs](lab-02-vm.md)
- Learn about adding compute resources to your VNet
- Understand Network Security Groups and their role in network security

## Additional Resources
- [Azure Virtual Network Documentation](https://learn.microsoft.com/azure/virtual-network/virtual-networks-overview)
- [Terraform AzureRM Provider Documentation](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs)
- [VNet Best Practices](https://learn.microsoft.com/azure/virtual-network/concepts-and-best-practices)
