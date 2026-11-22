# Robonomics Polkadot parachain collator container.

resource "proxmox_oci_image" "polkadot_omni_node" {
  node_name    = "knas9"
  datastore_id = "local"
  reference    = "docker.io/parity/polkadot-omni-node:stable2609-2"
}

resource "proxmox_virtual_environment_container" "robonomics_polkadot_collator" {
  provider      = proxmox.root
  node_name     = "knas9"
  unprivileged  = true
  started       = false
  start_on_boot = false

  tags = ["managed_terraform"]

  cpu {
    cores = 8
  }

  memory {
    dedicated = 32768
  }

  disk {
    datastore_id = "local-lvm"
    size         = 8
  }

  network_interface {
    name         = "eth0"
    host_managed = true
  }

  # Mounts an existing device filesystem; does not allocate or format storage.
  # Device data is excluded from vzdump backups and retained on CT destruction.
  mount_point {
    volume = "/dev/disk/by-id/wwn-0x50026b728328e00f-part1" # Kingston A400 960G. Label: "2".
    path   = "/data"
  }

  operating_system {
    template_file_id = proxmox_oci_image.polkadot_omni_node.id
  }

  initialization {
    hostname   = "robonomics-polkadot-collator"
    entrypoint = "/app/entrypoint.sh --help"

    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }
  }

  # Preserves the OCI image environment; omitted values are removed on apply.
  environment_variables = {
    BINARY         = "polkadot-omni-node"
    PATH           = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    RUST_BACKTRACE = "1"
    TMSP           = "/var/lastupdate"
  }
}
