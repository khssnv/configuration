resource "proxmox_virtual_environment_file" "ingress_user_data" {
  node_name    = "knas9"
  datastore_id = "local"
  content_type = "snippets"

  source_raw {
    file_name = "ingress-user-data.yaml"
    data = "#cloud-config\n${yamlencode({
      hostname     = "ingress"
      disable_root = false

      users = [
        {
          name   = "alisher"
          groups = ["wheel"]
          shell  = "/run/current-system/sw/bin/bash"
          # NixOS resets sudoers on reboot or rebuild, disabling this rule.
          # Define persistent sudo rules in Nix.
          sudo = "ALL=(ALL) NOPASSWD:ALL"

          ssh_authorized_keys = [
            trimspace(file(pathexpand("~/.ssh/id_ed25519.pub")))
          ]
        },
        {
          name = "root"
          ssh_authorized_keys = [
            trimspace(file(pathexpand("~/.ssh/id_ed25519.pub")))
          ]
        },
      ]
    })}"
  }
}

resource "proxmox_virtual_environment_vm" "ingress" {
  name       = "ingress"
  node_name  = "knas9"
  boot_order = ["virtio0"]

  tags = ["managed_terraform", "os_nixos"]

  cpu {
    cores = 4
    type  = "host"
  }

  memory {
    dedicated = 4096
  }

  disk {
    datastore_id = "local-lvm"
    import_from  = proxmox_download_file.nixos.id
    interface    = "virtio0"
    file_format  = "raw"
    size         = 8
  }

  network_device {
    bridge   = "vmbr0"
    firewall = true
  }

  initialization {
    user_data_file_id = proxmox_virtual_environment_file.ingress_user_data.id

    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }
  }

  agent {
    enabled = true

    wait_for_ip {
      ipv4 = true
    }
  }

  operating_system {
    type = "l26"
  }

  serial_device {}
}

locals {
  ingress_lan_cidr         = "192.168.10.0/24"
  ingress_dhcp_dns_address = "192.168.10.1"
}

variable "ingress_internal_ipv4_cidrs" {
  type        = list(string)
  description = "Additional internal IPv4 networks and public addresses that route or forward to internal services."
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for cidr in var.ingress_internal_ipv4_cidrs : try(cidrnetmask(cidr) != "0.0.0.0", false)])
    error_message = "Use IPv4 CIDRs other than 0.0.0.0/0. Use /32 for individual addresses."
  }
}

data "dns_a_record_set" "gateway_wireguard_endpoint" {
  # Also configured in ../nixos/hosts/ingress/wireguard.nix.
  host = "2.vpsza500.khassanov.xyz"

  lifecycle {
    postcondition {
      condition     = length(self.addrs) > 0
      error_message = "The WireGuard endpoint must resolve to at least one IPv4 address."
    }
  }
}

resource "proxmox_virtual_environment_firewall_rules" "ingress" {
  node_name = proxmox_virtual_environment_vm.ingress.node_name
  vm_id     = proxmox_virtual_environment_vm.ingress.vm_id

  rule {
    type    = "in"
    action  = "ACCEPT"
    iface   = "net0"
    source  = local.ingress_lan_cidr
    proto   = "tcp"
    dport   = "22"
    comment = "Allow SSH from LAN"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    iface   = "net0"
    source  = local.ingress_dhcp_dns_address
    proto   = "udp"
    sport   = "67"
    dport   = "68"
    comment = "Allow DHCPv4 replies from LAN server"
  }

  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = "${local.ingress_dhcp_dns_address},255.255.255.255"
    proto   = "udp"
    sport   = "68"
    dport   = "67"
    comment = "Allow DHCPv4 discovery and renewal"
  }

  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = local.ingress_dhcp_dns_address
    macro   = "DNS"
    comment = "Allow DNS to LAN resolver"
  }

  rule {
    type   = "out"
    action = "ACCEPT"
    iface  = "net0"

    # Proxmox filters outbound UDP 51820 by the IPv4 addresses from the last
    # Terraform apply. The guest resolves the hostname when it configures the
    # WireGuard peer. Keepalives use the current IP without refreshing DNS.
    # If the gateway's public IPv4 changes, the allowlist and the active
    # endpoint can each retain the old address.
    #
    # If the tunnel drops after an IP change, check that the endpoint A record
    # points to the new address. Apply a fresh Terraform plan once the runner
    # resolves the new address and the plan allows it in this rule.
    #
    # If Proxmox blocks the new address and Terraform still resolves the old
    # one, temporarily add the new address to this outbound ACCEPT rule in
    # the VM's Firewall tab in Proxmox. Once the guest resolves the new IP,
    # restart the WireGuard peer unit via LAN SSH or the VM console if the
    # active endpoint still uses the old IP.
    #
    # If a temporary UI change was needed, reconcile the rule with a fresh
    # Terraform apply once the runner resolves the new address. Recovery is
    # complete when a subsequent plan shows no firewall rule changes, the
    # DNS-derived rule alone permits the active endpoint, and both a fresh
    # handshake and external HTTPS through the gateway succeed.
    # See ../nixos/hosts/ingress/README.md#verification.
    dest    = join(",", data.dns_a_record_set.gateway_wireguard_endpoint.addrs)
    proto   = "udp"
    dport   = "51820"
    comment = "Allow WireGuard to gateway (2.vpsza500)"
  }

  rule {
    type   = "out"
    action = "DROP"
    iface  = "net0"
    dest = join(",", distinct(concat([
      local.ingress_lan_cidr,
      "0.0.0.0/8",       # This network.
      "10.0.0.0/8",      # Private networks.
      "100.64.0.0/10",   # Shared address space for carrier-grade NAT.
      "127.0.0.0/8",     # Loopback.
      "169.254.0.0/16",  # Link-local.
      "172.16.0.0/12",   # Private networks.
      "192.0.0.0/24",    # IETF protocol assignments.
      "192.0.2.0/24",    # Documentation.
      "192.168.0.0/16",  # Private networks.
      "198.18.0.0/15",   # Network equipment benchmarking.
      "198.51.100.0/24", # Documentation.
      "203.0.113.0/24",  # Documentation.
      "224.0.0.0/4",     # Multicast.
      "240.0.0.0/4",     # Reserved and limited broadcast.
    ], var.ingress_internal_ipv4_cidrs)))
    comment = "Block internal and special-use IPv4 destinations"
  }

  # TODO: Restrict HTTPS egress for ACME and system updates at the network
  # gateway once ingress has a dedicated VLAN. Public HTTPS currently permits
  # arbitrary remote destinations, including after guest compromise.
  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = "0.0.0.0/0"
    proto   = "tcp"
    dport   = "443"
    comment = "Allow public HTTPS for ACME and system updates"
  }
}

resource "proxmox_virtual_environment_firewall_options" "ingress" {
  node_name = proxmox_virtual_environment_vm.ingress.node_name
  vm_id     = proxmox_virtual_environment_vm.ingress.vm_id

  # Restrict DHCPv4 traffic with explicit firewall rules.
  dhcp          = false
  enabled       = true
  input_policy  = "DROP"
  output_policy = "DROP"
  ndp           = false
  radv          = false

  depends_on = [proxmox_virtual_environment_firewall_rules.ingress]
}
