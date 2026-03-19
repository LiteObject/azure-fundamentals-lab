# Lab 3: Azure Load Balancer

## Understanding Azure Load Balancer
Azure Load Balancer distributes incoming network traffic across multiple virtual machines to improve availability and fault tolerance. Azure offers both Standard Load Balancer (Layer 4) and Application Gateway (Layer 7). In this lab, we use the Standard Load Balancer.

## Learning Objectives
By the end of this lab, you will:
- Understand load balancing concepts and benefits
- Create an Azure Standard Load Balancer
- Configure backend pools and health probes
- Set up load balancing rules
- Test traffic distribution across multiple VMs

## Prerequisites
- Completed [Lab 2: Virtual Machines and NSGs](lab-02-vm.md)
- 2 running VMs from previous lab

## Cost Information
**Estimated Additional Monthly Cost: ~$20.00**
- Standard Load Balancer: ~$18/month + data processing charges
- Public IP for Load Balancer: ~$3.65/month
- Health Probes: FREE
- Backend Pools: FREE

## Architecture Overview
This lab adds load balancing to your infrastructure:
- 1 Standard Load Balancer with a public IP
- 1 Backend Pool containing the web VMs
- Health probes for automatic health detection
- Load balancing rules for HTTP traffic

```mermaid
graph TB
    Internet((Internet))

    subgraph RG["Resource Group"]
        LB["Load Balancer\n+ Public IP"]
        HP["Health Probe\nHTTP :80"]
        subgraph VNet["VNet"]
            subgraph Public["Public Subnets"]
                VM1["VM 1"]
                VM2["VM 2"]
            end
        end
    end

    Internet -->|HTTP| LB
    LB --> VM1
    LB --> VM2
    HP -.->|checks| VM1
    HP -.->|checks| VM2

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class LB,HP new
    class VM1,VM2 existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## Load Balancer Public IP

**Add to your existing `main.tf`:**

```hcl
# =============================================================================
# LOAD BALANCER PUBLIC IP
# =============================================================================

resource "azurerm_public_ip" "lb" {
  name                = "${var.project_name}-lb-pip"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = {
    Name = "${var.project_name}-lb-pip"
  }
}
```

## Load Balancer Configuration

**Add to your `main.tf`:**

```hcl
# =============================================================================
# AZURE LOAD BALANCER
# =============================================================================

# Standard Load Balancer
resource "azurerm_lb" "main" {
  name                = "${var.project_name}-lb"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "PublicIPAddress"
    public_ip_address_id = azurerm_public_ip.lb.id
  }

  tags = {
    Name        = "${var.project_name}-lb"
    Environment = "lab"
  }
}

# Backend Address Pool
# Defines the group of VMs that will receive traffic
resource "azurerm_lb_backend_address_pool" "web" {
  name            = "${var.project_name}-backend-pool"
  loadbalancer_id = azurerm_lb.main.id
}

# Associate VM NICs with Backend Pool
resource "azurerm_network_interface_backend_address_pool_association" "web" {
  count                   = 2
  network_interface_id    = azurerm_network_interface.web[count.index].id
  ip_configuration_name   = "internal"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id
}

# Health Probe
# Checks if backend VMs are healthy and can receive traffic
resource "azurerm_lb_probe" "http" {
  name                = "${var.project_name}-http-probe"
  loadbalancer_id     = azurerm_lb.main.id
  protocol            = "Http"
  port                = 80
  request_path        = "/"
  interval_in_seconds = 15
  number_of_probes    = 2
}

# Load Balancing Rule
# Defines how incoming traffic is distributed to backend VMs
resource "azurerm_lb_rule" "http" {
  name                           = "${var.project_name}-http-rule"
  loadbalancer_id                = azurerm_lb.main.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "PublicIPAddress"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.web.id]
  probe_id                       = azurerm_lb_probe.http.id
  disable_outbound_snat          = true

  depends_on = [azurerm_lb_probe.http]
}

# Outbound Rule (for backend VMs to reach the internet)
resource "azurerm_lb_outbound_rule" "web" {
  name                    = "${var.project_name}-outbound-rule"
  loadbalancer_id         = azurerm_lb.main.id
  protocol                = "All"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id

  frontend_ip_configuration {
    name = "PublicIPAddress"
  }
}
```

## Update Outputs

**Add to the outputs section in `main.tf`:**

```hcl
# Load Balancer public IP
output "load_balancer_ip" {
  description = "Public IP of the Load Balancer"
  value       = azurerm_public_ip.lb.ip_address
}

# Load Balancer URL
output "load_balancer_url" {
  description = "URL of the Load Balancer"
  value       = "http://${azurerm_public_ip.lb.ip_address}"
}
```

## Deploy the Load Balancer

```bash
terraform plan
terraform apply
```

**Note**: It may take 1-2 minutes for the load balancer to become fully operational and health probes to pass.

## Verification and Testing

### Lab Exercise 3A: Basic Load Balancer Testing

1. **Get the load balancer URL:**
   ```bash
   terraform output load_balancer_url
   ```

2. **Test the load balancer in your browser:**
   - Open the URL in your browser
   - Refresh multiple times
   - Notice different hostnames appearing (load balancing in action)

3. **Test via command line:**
   ```bash
   # Replace with your LB public IP
   LB_IP=$(terraform output -raw load_balancer_ip)

   # Make multiple requests to see load balancing
   for i in $(seq 1 10); do
     curl -s http://$LB_IP | grep -o "Hello from.*"
     sleep 1
   done
   ```

### Lab Exercise 3B: Health Probe Testing

1. **Check backend health in Azure Portal:**
   - Go to Load Balancers → your LB
   - Click "Backend pools"
   - Check "Health probes" to verify all VMs are healthy

2. **Test health probe failure:**
   ```bash
   # SSH to one VM
   ssh -i ~/.ssh/id_rsa azureuser@<VM_PUBLIC_IP>

   # Stop Apache to simulate failure
   sudo systemctl stop apache2
   ```

3. **Observe behavior:**
   - Wait 30-60 seconds for health probes to detect the failure
   - Test load balancer URL - traffic should only go to the healthy VM
   - Restart Apache: `sudo systemctl start apache2`

### Lab Exercise 3C: High Availability Testing

1. **Deallocate one VM:**
   ```bash
   az vm deallocate --resource-group azure-lab-rg --name azure-lab-web-1
   ```

2. **Verify continued service:**
   - Load balancer URL should still work
   - All traffic goes to remaining healthy VM
   - Start the VM again: `az vm start --resource-group azure-lab-rg --name azure-lab-web-1`

## Understanding Load Balancer Components

### Backend Pools
- **Health Probes**: Automatically detect unhealthy VMs
- **Session Persistence**: Can be configured for sticky sessions
- **Multiple Protocols**: TCP and UDP support

### Health Probes
- **HTTP Probe**: Checks a specific URL path for a 200 response
- **TCP Probe**: Checks if a port is open
- **Interval**: How often to check (default 15 seconds)
- **Unhealthy Threshold**: Number of failures before marking unhealthy

### Load Balancing Rules
- **Frontend Port**: Port the LB listens on
- **Backend Port**: Port traffic is forwarded to
- **Protocol**: TCP or UDP
- **Session Persistence**: None, Client IP, or Client IP + Protocol

### Azure Load Balancer vs AWS ALB
| Feature | Azure Load Balancer | AWS ALB |
|---------|-------------------|---------|
| Layer | Layer 4 (TCP/UDP) | Layer 7 (HTTP/HTTPS) |
| URL Routing | No (use App Gateway) | Yes |
| SSL Termination | No (use App Gateway) | Yes |
| Zone Redundancy | Built-in with Standard SKU | Multi-AZ |

## Monitoring and Troubleshooting

### Azure Monitor Metrics (Automatic)
- **Data Path Availability**: Backend health status
- **Health Probe Status**: Per-backend health
- **Byte Count**: Traffic volume
- **Packet Count**: Number of packets processed

### Common Issues

1. **Load balancer returns connection refused**:
   - Check health probe status
   - Verify NSG rules allow traffic on port 80
   - Check if VMs are running

2. **Health probes failing**:
   - Verify web server is running on backend VMs
   - Check health probe path and port are correct
   - Review NSG rules

3. **Uneven traffic distribution**:
   - Normal for small numbers of requests
   - LB uses hash-based distribution
   - Session persistence might be enabled

### Debugging Commands

```bash
# Check backend health via Azure CLI
az network lb show --resource-group azure-lab-rg --name azure-lab-lb --output table

# Check health probe status
az network lb probe show --resource-group azure-lab-rg --lb-name azure-lab-lb --name azure-lab-http-probe

# Test direct VM access
curl -I http://<VM_PUBLIC_IP>

# Test load balancer access
curl -I http://<LB_PUBLIC_IP>
```

## Best Practices Implemented

1. **Security**:
   - Standard SKU LB (secure by default - no inbound until rules are added)
   - NSG rules control per-subnet access
   - Principle of least privilege

2. **High Availability**:
   - Load balancer is zone-redundant (Standard SKU)
   - Health probes ensure traffic only goes to healthy VMs
   - Backend VMs across multiple zones

3. **Scalability**:
   - Easy to add/remove backend VMs
   - Automatic distribution of load

## Cost Optimization

1. **Right-sizing**: Choose appropriate SKU (Basic vs Standard)
2. **Consolidation**: Minimize number of load balancers
3. **Monitoring**: Track actual usage vs. capacity

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 4: VM Scale Sets](lab-04-vmss.md)
- Learn about automatic scaling based on demand
- Integrate VM Scale Sets with your load balancer

## Additional Resources
- [Azure Load Balancer Documentation](https://learn.microsoft.com/azure/load-balancer/load-balancer-overview)
- [Health Probes Documentation](https://learn.microsoft.com/azure/load-balancer/load-balancer-custom-probe-overview)
- [Load Balancer SKU Comparison](https://learn.microsoft.com/azure/load-balancer/skus)
