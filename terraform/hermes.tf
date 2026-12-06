locals {
  hermes_lan = "192.168.10.0/24"
}

resource "proxmox_virtual_environment_file" "hermes_user_data" {
  node_name    = "knas9"
  datastore_id = "local"
  content_type = "snippets"

  source_raw {
    file_name = "hermes-user-data.yaml"
    data = "#cloud-config\n${yamlencode({
      hostname     = "hermes"
      disable_root = false

      packages = ["qemu-guest-agent"]
      runcmd   = [["systemctl", "start", "qemu-guest-agent.service"]]

      users = [
        {
          name   = "alisher"
          groups = ["sudo"]
          shell  = "/bin/bash"
          sudo   = "ALL=(ALL) NOPASSWD:ALL"

          ssh_authorized_keys = [
            trimspace(file(pathexpand("~/.ssh/id_ed25519.pub")))
          ]
        },
        {
          name   = "hermes"
          groups = ["sudo"]
          shell  = "/bin/bash"
          sudo   = "ALL=(ALL) NOPASSWD:ALL"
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

resource "proxmox_virtual_environment_file" "hermes_network_data" {
  node_name    = "knas9"
  datastore_id = "local"
  content_type = "snippets"

  source_raw {
    file_name = "hermes-network-data.yaml"
    data = yamlencode({
      version  = 2
      renderer = "networkd"
      ethernets = {
        lan = {
          match     = { driver = "virtio_net" }
          dhcp4     = true
          accept-ra = false
        }
      }
    })
  }
}

resource "proxmox_virtual_environment_vm" "hermes" {
  name       = "hermes"
  node_name  = "knas9"
  boot_order = ["virtio0"]

  tags = ["managed_terraform", "os_ubuntu"]

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 4096
  }

  disk {
    datastore_id = "local-lvm"
    import_from  = proxmox_download_file.ubuntu_noble.id
    interface    = "virtio0"
    file_format  = "raw"
    size         = 24
  }

  network_device {
    bridge   = "vmbr0"
    firewall = true
  }

  initialization {
    user_data_file_id    = proxmox_virtual_environment_file.hermes_user_data.id
    network_data_file_id = proxmox_virtual_environment_file.hermes_network_data.id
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

resource "proxmox_virtual_environment_firewall_rules" "hermes" {
  node_name = proxmox_virtual_environment_vm.hermes.node_name
  vm_id     = proxmox_virtual_environment_vm.hermes.vm_id

  rule {
    type    = "in"
    action  = "ACCEPT"
    iface   = "net0"
    source  = local.hermes_lan
    proto   = "tcp"
    dport   = "22,9120"
    comment = "Allow SSH and Hermes Webapp from LAN"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    iface   = "net0"
    source  = local.hermes_lan
    proto   = "udp"
    sport   = "67"
    dport   = "68"
    comment = "Allow DHCPv4 replies from LAN"
  }

  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = "${local.hermes_lan},255.255.255.255"
    proto   = "udp"
    sport   = "68"
    dport   = "67"
    comment = "Allow DHCPv4 discovery and renewal"
  }

  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = local.hermes_lan
    macro   = "DNS"
    comment = "Allow DNS to LAN resolvers"
  }

  rule {
    type   = "out"
    action = "DROP"
    iface  = "net0"
    dest = join(",", [
      "0.0.0.0/8",       # "This network" (RFC 791).
      "10.0.0.0/8",      # Private networks (RFC 1918).
      "100.64.0.0/10",   # Shared address space for carrier-grade NAT (RFC 6598).
      "127.0.0.0/8",     # Loopback (RFC 1122).
      "169.254.0.0/16",  # Link-local addresses (RFC 3927).
      "172.16.0.0/12",   # Private networks (RFC 1918).
      "192.0.0.0/24",    # IETF protocol assignments (RFC 6890).
      "192.0.2.0/24",    # Documentation (TEST-NET-1, RFC 5737).
      "192.168.0.0/16",  # Private networks (RFC 1918).
      "198.18.0.0/15",   # Network equipment benchmarking (RFC 2544).
      "198.51.100.0/24", # Documentation (TEST-NET-2, RFC 5737).
      "203.0.113.0/24",  # Documentation (TEST-NET-3, RFC 5737).
      "224.0.0.0/4",     # IPv4 multicast (RFC 1112).
      "240.0.0.0/4",     # Reserved address space, including limited broadcast.
    ])
    comment = "Block private and special-use IPv4 destinations"
  }

  rule {
    type    = "out"
    action  = "ACCEPT"
    iface   = "net0"
    dest    = "0.0.0.0/0"
    comment = "Allow internet over IPv4"
  }
}

resource "proxmox_virtual_environment_firewall_options" "hermes" {
  node_name = proxmox_virtual_environment_vm.hermes.node_name
  vm_id     = proxmox_virtual_environment_vm.hermes.vm_id

  enabled       = true
  output_policy = "DROP"
  ndp           = false
  radv          = false

  depends_on = [proxmox_virtual_environment_firewall_rules.hermes]
}
