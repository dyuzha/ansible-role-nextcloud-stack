# Тестовая VM для Molecule-сценария proxmox роли nextcloud-stack.
# Клон cloud-init шаблона 9002 в пуле Tofu-pull; адрес получается по DHCP
# и читается через QEMU Guest Agent.

resource "proxmox_virtual_environment_vm" "nextcloud_test" {
  name        = var.vm_name
  description = var.vm_description
  vm_id       = var.vm_id
  tags        = ["molecule", "molecule-proxmox", "nextcloud"]

  node_name = var.node_name
  pool_id   = var.pool_id

  # NC-SPEC-001 §5: минимум 2 vCPU / 4 GB RAM. Шаблон 9002 даёт только
  # 2 GB / 1 core — на нём unattended-upgrade + стек уходят в OOM и SSH висит.
  cpu {
    cores = 2
  }
  memory {
    dedicated = 4096
  }

  clone {
    vm_id        = var.template_id
    datastore_id = var.datastore_id
  }

  network_device {
    bridge = var.bridge
  }

  agent {
    enabled = true
    timeout = var.agent_wait_timeout

    wait_for_ip {
      ipv4 = true
      ipv6 = false
    }
  }

  stop_on_destroy = true

  lifecycle {
    ignore_changes = [
      # Клон наследует cloud-init drive и EFI-диск шаблона; их пересоздание
      # при каждом apply не нужно.
      initialization,
      efi_disk,
    ]
  }
}
