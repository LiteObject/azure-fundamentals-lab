# Lab 4: VM Scale Sets (VMSS)

## Understanding VM Scale Sets
Azure VM Scale Sets let you create and manage a group of identical, load-balanced VMs. The number of VM instances can automatically increase or decrease in response to demand or a defined schedule, similar to AWS Auto Scaling Groups.

## Learning Objectives
By the end of this lab, you will:
- Understand VM Scale Sets concepts and benefits
- Create a VMSS with autoscale rules
- Configure scaling policies based on CPU utilization
- Integrate VMSS with Azure Load Balancer
- Test automatic scaling behavior

## Prerequisites
- Completed [Lab 3: Azure Load Balancer](lab-03-lb.md)
- Understanding of VMs and load balancers

## Cost Information
**Estimated Cost Impact: Variable**
- VM Scale Set: FREE (you pay only for the VM instances)
- Standard_B1s instances: ~$8.50/month per instance
- Autoscale rules: FREE
- **Total**: Depends on scaling activity (minimum ~$17/month for 2 instances)

## Architecture Overview
This lab replaces standalone VMs with a VM Scale Set:
- VMSS managing 2-6 instances
- Autoscale rules triggered by CPU utilization
- Integration with existing Load Balancer
- Automatic instance replacement if unhealthy

```mermaid
graph TB
    Internet((Internet))

    subgraph RG["Resource Group"]
        LB["Load Balancer"]
        subgraph VNet["VNet"]
            subgraph Public["Public Subnets"]
                VMSS["VM Scale Set\n2 — 6 instances"]
            end
        end
        AS["Autoscale Rules\nCPU > 70% scale out\nCPU < 30% scale in"]
    end

    Internet -->|HTTP| LB
    LB --> VMSS
    AS -.->|scales| VMSS

    classDef new fill:#4CAF50,stroke:#2E7D32,color:#fff
    classDef existing fill:#e0e0e0,stroke:#999,color:#333
    class VMSS,AS new
    class LB existing
```
> **Green** = new in this lab | **Grey** = from previous labs

## VM Scale Set Configuration

**First, comment out or remove the standalone VMs in `main.tf`:**

```hcl
# =============================================================================
# COMMENT OUT STANDALONE VMs
# =============================================================================
# The VM Scale Set will manage instances now

# Comment out or remove these blocks:
# resource "azurerm_public_ip" "web" { ... }
# resource "azurerm_network_interface" "web" { ... }
# resource "azurerm_linux_virtual_machine" "web" { ... }
# resource "azurerm_network_interface_backend_address_pool_association" "web" { ... }
```

**Add the VM Scale Set configuration to `main.tf`:**

```hcl
# =============================================================================
# VM SCALE SET
# =============================================================================

resource "azurerm_linux_virtual_machine_scale_set" "web" {
  name                = "${var.project_name}-vmss"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Standard_B1s"
  instances           = 2          # Initial desired number of instances
  admin_username      = "azureuser"
  upgrade_mode        = "Rolling"

  # Zone distribution for high availability
  zones = ["1", "2"]
  zone_balance = true

  admin_ssh_key {
    username   = "azureuser"
    public_key = file("~/.ssh/id_rsa.pub")
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  network_interface {
    name    = "${var.project_name}-vmss-nic"
    primary = true

    ip_configuration {
      name                                   = "internal"
      primary                                = true
      subnet_id                              = azurerm_subnet.public_1.id
      load_balancer_backend_address_pool_ids = [azurerm_lb_backend_address_pool.web.id]
    }
  }

  # Rolling upgrade policy
  rolling_upgrade_policy {
    max_batch_instance_percent              = 50
    max_unhealthy_instance_percent          = 50
    max_unhealthy_upgraded_instance_percent = 50
    pause_time_between_batches              = "PT5M"
  }

  # Health probe for automatic instance repair
  health_probe_id = azurerm_lb_probe.http.id

  # Automatic instance repair
  automatic_instance_repair {
    enabled      = true
    grace_period = "PT10M"  # Wait 10 minutes before repairing
  }

  # Custom data script to install and configure Apache
  custom_data = base64encode(<<-EOF
    #!/bin/bash
    # Update the system
    apt-get update -y
    apt-get upgrade -y

    # Install required packages
    apt-get install -y apache2 stress-ng htop

    # Start and enable Apache
    systemctl start apache2
    systemctl enable apache2

    # Get instance metadata
    HOSTNAME=$(hostname)
    ZONE=$(curl -s -H Metadata:true "http://169.254.169.254/metadata/instance/compute/zone?api-version=2021-02-01&format=text")
    VM_SIZE=$(curl -s -H Metadata:true "http://169.254.169.254/metadata/instance/compute/vmSize?api-version=2021-02-01&format=text")
    PRIVATE_IP=$(hostname -I | awk '{print $1}')

    # Create enhanced web page
    cat > /var/www/html/index.html <<HTML
    <!DOCTYPE html>
    <html>
    <head>
        <title>VMSS Web Server</title>
        <style>
            body { font-family: Arial, sans-serif; margin: 40px; background-color: #f0f0f0; }
            .container { background-color: white; padding: 20px; border-radius: 10px; box-shadow: 0 0 10px rgba(0,0,0,0.1); }
            .info { background-color: #e7f3ff; padding: 10px; margin: 10px 0; border-radius: 5px; }
            .highlight { color: #0066cc; font-weight: bold; }
        </style>
        <script>
            function refreshPage() { location.reload(); }
            setInterval(refreshPage, 30000);
        </script>
    </head>
    <body>
        <div class="container">
            <h1>Azure VM Scale Set Web Server</h1>
            <div class="info">
                <p><span class="highlight">Hostname:</span> $HOSTNAME</p>
                <p><span class="highlight">Availability Zone:</span> $ZONE</p>
                <p><span class="highlight">VM Size:</span> $VM_SIZE</p>
                <p><span class="highlight">Private IP:</span> $PRIVATE_IP</p>
                <p><span class="highlight">Launch Time:</span> $(date)</p>
            </div>
            <p><em>This page auto-refreshes every 30 seconds</em></p>
            <p><strong>Managed by VM Scale Set</strong></p>
        </div>
    </body>
    </html>
    HTML

    # Create a CPU stress test script
    cat > /home/azureuser/cpu-stress.sh <<'SCRIPT'
    #!/bin/bash
    echo "Starting CPU stress test for 5 minutes..."
    echo "This will trigger autoscale if thresholds are configured correctly"
    stress-ng --cpu $(nproc) --timeout 300s --metrics-brief
    echo "CPU stress test completed"
    SCRIPT

    chmod +x /home/azureuser/cpu-stress.sh
    chown azureuser:azureuser /home/azureuser/cpu-stress.sh
  EOF
  )

  tags = {
    Name        = "${var.project_name}-vmss"
    Environment = "lab"
    ManagedBy   = "VMSS"
  }
}
```

## Autoscale Configuration

**Add autoscale rules to `main.tf`:**

```hcl
# =============================================================================
# AUTOSCALE SETTINGS
# =============================================================================

resource "azurerm_monitor_autoscale_setting" "web" {
  name                = "${var.project_name}-autoscale"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  target_resource_id  = azurerm_linux_virtual_machine_scale_set.web.id

  profile {
    name = "defaultProfile"

    capacity {
      default = 2
      minimum = 2
      maximum = 6
    }

    # Scale Up Rule - Add 2 instances when CPU > 70%
    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = azurerm_linux_virtual_machine_scale_set.web.id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = "PT5M"
        time_aggregation   = "Average"
        operator           = "GreaterThan"
        threshold          = 70
      }

      scale_action {
        direction = "Increase"
        type      = "ChangeCount"
        value     = "2"
        cooldown  = "PT5M"  # Wait 5 minutes between scale actions
      }
    }

    # Scale Down Rule - Remove 1 instance when CPU < 30%
    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = azurerm_linux_virtual_machine_scale_set.web.id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = "PT5M"
        time_aggregation   = "Average"
        operator           = "LessThan"
        threshold          = 30
      }

      scale_action {
        direction = "Decrease"
        type      = "ChangeCount"
        value     = "1"
        cooldown  = "PT5M"
      }
    }
  }

  notification {
    email {
      send_to_subscription_administrator    = true
      send_to_subscription_co_administrator = false
    }
  }

  tags = {
    Name        = "${var.project_name}-autoscale"
    Environment = "lab"
  }
}
```

## Update Outputs

**Update your outputs section:**

```hcl
# VM Scale Set outputs
output "vmss_name" {
  description = "Name of the VM Scale Set"
  value       = azurerm_linux_virtual_machine_scale_set.web.name
}

output "vmss_id" {
  description = "ID of the VM Scale Set"
  value       = azurerm_linux_virtual_machine_scale_set.web.id
}

# Keep existing load balancer outputs
output "load_balancer_ip" {
  description = "Public IP of the Load Balancer"
  value       = azurerm_public_ip.lb.ip_address
}

output "load_balancer_url" {
  description = "URL of the Load Balancer"
  value       = "http://${azurerm_public_ip.lb.ip_address}"
}
```

## Deploy the VM Scale Set

```bash
terraform plan
terraform apply
```

**Note**: The deployment will:
1. Remove existing standalone VMs
2. Create the VM Scale Set
3. Launch new instances managed by VMSS
4. Register instances with the load balancer

## Verification and Testing

### Lab Exercise 4A: Basic VMSS Verification

1. **Check VMSS in Azure Portal:**
   - Go to Virtual Machine Scale Sets
   - Verify your VMSS is running with 2 instances
   - Check the "Instances" tab for individual VM details

2. **Verify load balancer integration:**
   ```bash
   terraform output load_balancer_url
   curl -s $(terraform output -raw load_balancer_url)
   ```

3. **Check autoscale configuration:**
   - Go to the VMSS in the portal
   - Click "Scaling" to view autoscale settings
   - Verify both scale-up and scale-down rules exist

### Lab Exercise 4B: Manual Scaling Test

1. **Manually adjust instance count:**
   ```bash
   # Scale up to 4 instances
   az vmss scale --resource-group azure-lab-rg \
     --name azure-lab-vmss --new-capacity 4
   ```

2. **Watch scaling activity:**
   - Monitor Azure Portal for new instance launches
   - Check load balancer backend pool for new healthy targets
   - Test load balancer to see traffic distributed across 4 instances

3. **Scale back down:**
   ```bash
   # Scale back to 2 instances
   az vmss scale --resource-group azure-lab-rg \
     --name azure-lab-vmss --new-capacity 2
   ```

### Lab Exercise 4C: Automatic Scaling Test

1. **Generate CPU load to trigger scale-up:**
   ```bash
   # List VMSS instance IDs
   az vmss list-instances --resource-group azure-lab-rg \
     --name azure-lab-vmss --output table

   # Run command on a VMSS instance to stress CPU
   az vmss run-command invoke --resource-group azure-lab-rg \
     --name azure-lab-vmss --instance-id 0 \
     --command-id RunShellScript \
     --scripts "stress-ng --cpu $(nproc) --timeout 300s"
   ```

2. **Monitor scaling activity:**
   - Watch autoscale events in the portal (VMSS → Scaling → Run history)
   - Verify new instances are launched and registered with the LB
   - After stress ends, watch scale-down occur

### Lab Exercise 4D: Instance Replacement Test

1. **Delete a VMSS instance manually:**
   ```bash
   # Get instance IDs
   az vmss list-instances --resource-group azure-lab-rg \
     --name azure-lab-vmss --query "[].instanceId" --output tsv

   # Delete one instance
   az vmss delete-instances --resource-group azure-lab-rg \
     --name azure-lab-vmss --instance-ids <INSTANCE_ID>
   ```

2. **Verify automatic replacement:**
   - VMSS should launch a replacement instance
   - Load balancer should continue serving traffic
   - New instance should become healthy

## Understanding VMSS Components

### VM Scale Set Benefits
- **High Availability**: Automatically replaces failed instances
- **Cost Optimization**: Scales capacity based on demand
- **Zone Distribution**: Spread across Availability Zones
- **Health Monitoring**: Automatic instance repair

### Autoscale Concepts
- **Metric-based**: Scale on CPU, memory, network, or custom metrics
- **Schedule-based**: Scale on a time schedule
- **Cooldown Period**: Prevents rapid scaling oscillation
- **Profile**: Defines capacity limits and scale rules

### Azure VMSS vs AWS Auto Scaling Group
| Feature | Azure VMSS | AWS ASG |
|---------|-----------|---------|
| Scaling | Autoscale Settings | CloudWatch Alarms + Policies |
| Upgrade Mode | Rolling / Manual / Automatic | Instance Refresh |
| Health Source | Load Balancer Probe | ELB Health Check |
| Zone Balance | Built-in `zone_balance` | AZ Rebalancing |

## Best Practices Implemented

1. **Multi-Zone Deployment**: Instances across multiple Availability Zones
2. **Health Monitoring**: LB health probes for accurate detection
3. **Gradual Scaling**: Conservative cooldown periods to avoid flapping
4. **Rolling Upgrades**: Minimizes downtime during updates
5. **Automatic Repair**: Unhealthy instances are automatically replaced

## Troubleshooting

### Common Issues

1. **Instances failing health probes:**
   - Check NSG rules
   - Verify custom data script runs correctly
   - Review instance boot diagnostics

2. **Autoscale not triggered:**
   - Verify autoscale settings target the correct resource
   - Check metric configuration and thresholds
   - Review activity log for scaling events

3. **Instances not joining backend pool:**
   - Verify NIC configuration includes LB backend pool
   - Check NSG allows LB health probe traffic

### Debugging Commands

```bash
# Check VMSS instance status
az vmss list-instances --resource-group azure-lab-rg \
  --name azure-lab-vmss --output table

# Check autoscale activity
az monitor autoscale show --resource-group azure-lab-rg \
  --name azure-lab-autoscale

# View scaling events in activity log
az monitor activity-log list --resource-group azure-lab-rg \
  --caller "autoscale" --output table
```

## Clean Up

```bash
terraform destroy
```

## Next Steps
- Proceed to [Lab 5: Azure Database for MySQL](lab-05-azure-db.md)
- Learn about managed database services
- Connect your web tier to a managed database

## Additional Resources
- [VM Scale Sets Documentation](https://learn.microsoft.com/azure/virtual-machine-scale-sets/overview)
- [Autoscale Documentation](https://learn.microsoft.com/azure/azure-monitor/autoscale/autoscale-overview)
- [VMSS Best Practices](https://learn.microsoft.com/azure/virtual-machine-scale-sets/virtual-machine-scale-sets-design-overview)
