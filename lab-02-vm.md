# Lab 2: Virtual Machines and Network Security Groups

## Understanding Azure VMs
Azure Virtual Machines provide on-demand, scalable computing resources. Network Security Groups (NSGs) act as virtual firewalls controlling inbound and outbound traffic to network interfaces and subnets.

## Learning Objectives
By the end of this lab, you will:
- Understand Azure VMs and their components
- Create and configure Network Security Groups
- Generate and use SSH key pairs
- Deploy Linux VMs with custom data scripts
- Connect to instances via SSH
- Understand basic web server setup

## Prerequisites
- Completed [Lab 1: VNet and Networking Foundation](lab-01-vnet.md)
- SSH client installed (built into Windows 10+, macOS, and Linux)

## Cost Information
**Estimated Monthly Cost: ~$17.00**
- Standard_B1s VMs: ~$8.50/month each (2 instances = ~$17.00)
- Public IP addresses: ~$3.65/month each (static)
- SSH Key Pairs: FREE
- Network Security Groups: FREE

## Architecture Overview
This lab adds compute resources to your VNet:
- 2 Linux VMs (Standard_B1s) in public subnets
- Network Security Groups for web traffic and SSH access
- Public IPs for external access
- Apache web server with simple HTML pages

```mermaid
graph TB
    Internet((Internet))

    subgraph RG["Resource Group"]
        subgraph VNet["VNet 10.0.0.0/16"]
            subgraph Public["Public Subnets"]
                VM1["VM 1\nApache"]
                VM2["VM 2\nApache"]
            end
        end
        NSG["NSG\nHTTP + SSH rules"]
    end

    Internet -->|SSH, HTTP| VM1
    Internet -->|SSH, HTTP| VM2
    NSG -.->|filters| VM1
    NSG -.->|filters| VM2

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    class VM1,VM2,NSG new
```
> **Green** = new in this lab

## Network Security Group Configuration

**Add to your existing `main.tf`:**

```hcl
# =============================================================================
# NETWORK SECURITY GROUPS
# =============================================================================

# NSG for Web Servers
# Controls inbound and outbound traffic for VM network interfaces
resource "azurerm_network_security_group" "web" {
  name                = "${var.project_name}-web-nsg"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  # Allow HTTP traffic from anywhere
  security_rule {
    name                       = "AllowHTTP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow HTTPS traffic from anywhere
  security_rule {
    name                       = "AllowHTTPS"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Allow SSH only from within the VNet (more secure)
  security_rule {
    name                       = "AllowSSHFromVNet"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "10.0.0.0/16"
    destination_address_prefix = "*"
  }

  tags = {
    Name = "${var.project_name}-web-nsg"
  }
}

# Associate NSG with Public Subnet 1
resource "azurerm_subnet_network_security_group_association" "public_1" {
  subnet_id                 = azurerm_subnet.public_1.id
  network_security_group_id = azurerm_network_security_group.web.id
}

# Associate NSG with Public Subnet 2
resource "azurerm_subnet_network_security_group_association" "public_2" {
  subnet_id                 = azurerm_subnet.public_2.id
  network_security_group_id = azurerm_network_security_group.web.id
}
```

## SSH Key Pair Setup

**Generate SSH Key (if you don't have one):**

```bash
# For Windows (PowerShell), macOS, or Linux
ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa
```

## Public IPs and Network Interfaces

**Add to `main.tf`:**

```hcl
# =============================================================================
# PUBLIC IP ADDRESSES
# =============================================================================

resource "azurerm_public_ip" "web" {
  count               = 2
  name                = "${var.project_name}-web-pip-${count.index + 1}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = {
    Name = "${var.project_name}-web-pip-${count.index + 1}"
  }
}

# =============================================================================
# NETWORK INTERFACES
# =============================================================================

resource "azurerm_network_interface" "web" {
  count               = 2
  name                = "${var.project_name}-web-nic-${count.index + 1}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = count.index == 0 ? azurerm_subnet.public_1.id : azurerm_subnet.public_2.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.web[count.index].id
  }

  tags = {
    Name = "${var.project_name}-web-nic-${count.index + 1}"
  }
}
```

## Virtual Machine Configuration

**Add to `main.tf`:**

```hcl
# =============================================================================
# VIRTUAL MACHINES
# =============================================================================

# Deploy 2 Linux VMs across different subnets
resource "azurerm_linux_virtual_machine" "web" {
  count               = 2
  name                = "${var.project_name}-web-${count.index + 1}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  size                = "Standard_B1s"       # Burstable, cost-effective
  admin_username      = "azureuser"
  zone                = tostring(count.index + 1)  # Spread across availability zones

  network_interface_ids = [azurerm_network_interface.web[count.index].id]

  admin_ssh_key {
    username   = "azureuser"
    public_key = file("~/.ssh/id_rsa.pub")  # Make sure this file exists
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  # Custom data script to install and configure Apache
  custom_data = base64encode(<<-EOF
    #!/bin/bash
    # Update the system
    apt-get update -y
    apt-get upgrade -y

    # Install Apache web server
    apt-get install -y apache2

    # Start and enable Apache
    systemctl start apache2
    systemctl enable apache2

    # Get instance metadata
    HOSTNAME=$(hostname)
    ZONE=$(curl -s -H Metadata:true "http://169.254.169.254/metadata/instance/compute/zone?api-version=2021-02-01&format=text")
    VM_SIZE=$(curl -s -H Metadata:true "http://169.254.169.254/metadata/instance/compute/vmSize?api-version=2021-02-01&format=text")
    PRIVATE_IP=$(hostname -I | awk '{print $1}')

    # Create a simple web page
    cat > /var/www/html/index.html <<HTML
    <h1>Hello from $HOSTNAME</h1>
    <p>Availability Zone: $ZONE</p>
    <p>VM Size: $VM_SIZE</p>
    <p>Private IP: $PRIVATE_IP</p>
    HTML
  EOF
  )

  tags = {
    Name        = "${var.project_name}-web-${count.index + 1}"
    Type        = "WebServer"
    Environment = "lab"
  }
}
```

## Outputs for Easy Access

**Add to `main.tf`:**

```hcl
# =============================================================================
# OUTPUTS
# =============================================================================

# Output the public IP addresses of the VMs
output "vm_public_ips" {
  description = "Public IP addresses of VMs"
  value       = azurerm_public_ip.web[*].ip_address
}

# Output the VM names
output "vm_names" {
  description = "Names of the VMs"
  value       = azurerm_linux_virtual_machine.web[*].name
}

# Output SSH connection commands
output "ssh_commands" {
  description = "SSH commands to connect to VMs"
  value = [
    for i, pip in azurerm_public_ip.web :
    "ssh -i ~/.ssh/id_rsa azureuser@${pip.ip_address}"
  ]
}
```

## Deploy the Infrastructure

```bash
terraform plan
terraform apply
```

Review the plan and type `yes` when prompted.

## Verification and Testing

### Lab Exercise 2A: Connect via SSH

1. **Get the VM public IPs:**
   ```bash
   terraform output vm_public_ips
   ```

2. **SSH into the first VM:**
   ```bash
   ssh -i ~/.ssh/id_rsa azureuser@<PUBLIC_IP>
   ```

3. **Verify the web server is running:**
   ```bash
   curl localhost
   systemctl status apache2
   ```

### Lab Exercise 2B: Test Web Access

1. **Get the public IP from Terraform output**
2. **Open in your browser:** `http://<PUBLIC_IP>`
3. **Verify you see the custom webpage with VM information**

### Lab Exercise 2C: NSG Testing

1. **Test HTTP access from browser** - Should work
2. **Test SSH from within VNet** - Should work
3. **Test SSH from internet** - Should be blocked (NSG restricts to VNet)

## Understanding the Components

### Network Security Groups
- **Stateful**: Return traffic is automatically allowed
- **Priority-based**: Lower number = higher priority
- **Can be applied to subnets or NICs**
- **Default rules**: Allow VNet traffic, deny internet inbound
- **Changes take effect within seconds**

### Azure VM Sizes
- **Standard_B1s**: Burstable performance, cost-effective
- **1 vCPU, 1 GB RAM**
- **Good for low to moderate workloads**
- **Credits accumulate during idle periods**

### Custom Data Scripts
- **Runs once** when VM is first provisioned
- **Runs as root** user
- **Used for initial configuration** (cloud-init on Linux)
- **Can install software, start services, configure applications**

## Best Practices Implemented

1. **Security**:
   - SSH access restricted to VNet CIDR
   - Principle of least privilege with NSG rules
   - Separate NSGs for different functions

2. **High Availability**:
   - VMs across multiple Availability Zones
   - Consistent configuration via custom data scripts

3. **Automation**:
   - Custom data for automated setup
   - Infrastructure as Code with Terraform

## Troubleshooting

### Common Issues

1. **Can't SSH to VM**:
   - Check NSG rules allow port 22 from your IP
   - Verify SSH key permissions: `chmod 600 ~/.ssh/id_rsa`
   - Ensure you're using the correct username (`azureuser`)

2. **Web page not loading**:
   - Check NSG allows port 80
   - Verify Apache is running: `systemctl status apache2`
   - Check VM boot diagnostics in Azure Portal

3. **Custom data script didn't run**:
   - Check `/var/log/cloud-init-output.log` on the VM
   - Verify script syntax

### Debugging Commands

```bash
# On the VM:
sudo tail -f /var/log/apache2/access.log    # Apache access logs
sudo tail -f /var/log/apache2/error.log     # Apache error logs
sudo systemctl status apache2               # Apache service status
curl -I localhost                           # Test local HTTP access
```

## Cost Optimization Tips

1. **Deallocate VMs when not in use**:
   ```bash
   az vm deallocate --resource-group azure-lab-rg --name azure-lab-web-1
   ```

2. **Use Azure Spot VMs for testing** (not covered in this lab)

3. **Monitor usage with Azure Monitor** (covered in Lab 8)

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 3: Azure Load Balancer](lab-03-lb.md)
- Learn about distributing traffic across multiple VMs
- Understand health probes and high availability patterns

## Additional Resources
- [Azure Virtual Machines Documentation](https://learn.microsoft.com/azure/virtual-machines/)
- [Network Security Groups Documentation](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview)
- [Azure VM Sizes](https://learn.microsoft.com/azure/virtual-machines/sizes/)
