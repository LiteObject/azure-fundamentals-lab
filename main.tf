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
      version = "~> 4.0" # Use AzureRM provider version 4.x (latest stable)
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
  default     = "East US" # Popular choice for its extensive service availability
}

# Project name used for consistent resource naming and tagging
variable "project_name" {
  description = "Project name for tagging"
  type        = string
  default     = "azure-lab" # Will be prefixed to all resource names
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
  address_space       = ["10.0.0.0/16"] # Private IP range (65,536 IP addresses)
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
  address_prefixes     = ["10.0.1.0/24"] # 256 IP addresses
}

# Public Subnet 2 (for high availability across zones)
# COST: FREE
resource "azurerm_subnet" "public_2" {
  name                 = "${var.project_name}-public-2"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.2.0/24"] # 256 IP addresses
}

# Private Subnet 1
# This subnet is for backend resources (databases, internal services)
# No direct internet access - more secure
# COST: FREE
resource "azurerm_subnet" "private_1" {
  name                 = "${var.project_name}-private-1"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.10.0/24"] # 256 IP addresses
}

# Private Subnet 2 (for high availability)
# COST: FREE
resource "azurerm_subnet" "private_2" {
  name                 = "${var.project_name}-private-2"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.11.0/24"] # 256 IP addresses
}
