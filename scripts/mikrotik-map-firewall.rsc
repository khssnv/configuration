# MikroTik mAP RBmAP2nD firewall configuration.
#
# Requires RouterOS 7.21 or later (for SSH password-authentication=no).
#
# Configuration summary:
#
# - ether1: internet uplink.
# - ether2: untrusted client with DHCP and DNS.
# - Allow unrestricted outbound internet access for the client.
# - Deny all other client traffic except DHCP and DNS.
# - Allow management only from a trusted admin host via ether1.
# - Wireless package is not installed, IPv6 disabled.
#
# Installation:
#
# Skip the SSH key import and verification if the key is already registered.
#
# ```console
# scp ~/.ssh/id_ed25519.pub mikrotik-map-firewall.rsc admin@192.168.88.1:flash/
# ssh admin@192.168.88.1 '/user ssh-keys import user=admin public-key-file=flash/id_ed25519.pub'
# ssh -o BatchMode=yes -o PreferredAuthentications=publickey -o ControlPath=none admin@192.168.88.1 ':put "OK"'
# ssh admin@192.168.88.1 '/import flash/mikrotik-map-firewall.rsc verbose=yes dry-run'
# ```
#
# Reset only if the dry run reports no syntax errors.
#
# ```console
# ssh admin@192.168.88.1 /system reset-configuration no-defaults=yes keep-users=yes run-after-reset=flash/mikrotik-map-firewall.rsc
# ```
{

# Parameters.
# ---

/ip firewall address-list
add list=management address=192.168.0.12

:local clientSubnet "192.168.89"
:local clientNetwork ($clientSubnet . ".0/24")
:local clientGateway ($clientSubnet . ".1")
:local clientPool ($clientSubnet . ".2-" . $clientSubnet . ".254")

:local clientDnsServers "1.1.1.1,8.8.8.8,9.9.9.9"

# Wait for Ethernet interfaces to appear during startup.
# ---
#
# https://manual.mikrotik.com/docs/getting-started/configuration-management/#startup-delay

:local remaining 30

:while ([/interface ethernet print count-only where name="ether1" or name="ether2"] < 2) do={
    :if ($remaining = 0) do={
        :error "Timeout waiting for ether1 and ether2"
    }
    :delay 1s
    :set remaining ($remaining - 1)
}

# Define non-public IPv4 destinations.
# ---
#
# https://www.iana.org/assignments/iana-ipv4-special-registry/

/ip firewall address-list
add list=non-public address=0.0.0.0/8 comment="This network"
add list=non-public address=10.0.0.0/8 comment="Private"
add list=non-public address=100.64.0.0/10 comment="Shared address space (CGNAT)"
add list=non-public address=127.0.0.0/8 comment="Loopback"
add list=non-public address=169.254.0.0/16 comment="Link-local"
add list=non-public address=172.16.0.0/12 comment="Private"
add list=non-public address=192.0.0.0-192.0.0.8 comment="IETF protocol assignments"
add list=non-public address=192.0.0.11-192.0.0.255 comment="IETF protocol assignments"
add list=non-public address=192.0.2.0/24 comment="Documentation"
add list=non-public address=192.88.99.2 comment="6a44 relay anycast"
add list=non-public address=192.168.0.0/16 comment="Private"
add list=non-public address=198.18.0.0/15 comment="Benchmarking"
add list=non-public address=198.51.100.0/24 comment="Documentation"
add list=non-public address=203.0.113.0/24 comment="Documentation"
add list=non-public address=224.0.0.0/4 comment="Multicast"
add list=non-public address=240.0.0.0/4 comment="Reserved and limited broadcast"

# Disable IPv6.
# ---

/ipv6 settings
set disable-ipv6=yes

# Disable MAC-based management and diagnostics.
# ---
#
# MAC Telnet, MAC WinBox and MAC Ping bypass the IP firewall.

/tool mac-server
set allowed-interface-list=none

/tool mac-server mac-winbox
set allowed-interface-list=none

/tool mac-server ping
set enabled=no

# Disable neighbor discovery (MNDP, CDP, LLDP).
# ---
#
# Prevent advertising device information on connected networks.

/ip neighbor discovery-settings
set discover-interface-list=none

# Restrict management to SSH with public key authentication.
# ---
#
# SSH also provides encrypted file transfers via SFTP.

/ip service
disable telnet,ftp,www,www-ssl,api,api-ssl,winbox

/ip ssh set strong-crypto=yes password-authentication=no

# Protect the router itself (input chain).
# ---

/ip firewall filter
add chain=input action=accept connection-state=established,related \
    comment="Allow established and related connections"
add chain=input action=drop connection-state=invalid \
    comment="Drop invalid packets"
add chain=input action=accept in-interface=ether1 \
    src-address-list=management protocol=tcp dst-port=22 \
    comment="Allow SSH from the management address"
add chain=input action=accept in-interface=ether2 \
    protocol=udp src-port=68 dst-port=67 \
    comment="Allow DHCP requests from the untrusted client"
add chain=input action=accept in-interface=ether1 \
    protocol=udp src-port=67 dst-port=68 \
    comment="Allow DHCP replies from the uplink"
add chain=input action=drop \
    comment="Drop all other traffic to the router"

# Restrict traffic passing through the router (forward chain).
# ---

/ip firewall filter
add chain=forward action=drop in-interface=ether2 \
    src-address=("!" . $clientNetwork) \
    comment="Drop packets with spoofed source addresses"
add chain=forward action=drop in-interface=ether2 \
    dst-address-list=non-public \
    comment="Block access to non-public networks"
add chain=forward action=accept connection-state=established,related \
    comment="Allow established and related connection"
add chain=forward action=drop connection-state=invalid \
    comment="Drop invalid packets"
add chain=forward action=accept in-interface=ether2 \
    out-interface=ether1 connection-state=new \
    comment="Allow outbound internet connection"
add chain=forward action=drop \
    comment="Drop all other forwarded traffic"

# Translate outbound client addresses (Source NAT).
# ---
#
# Masquerade automatically uses the current IPv4 address
# assigned to ether1 by DHCP.

/ip firewall nat
add chain=srcnat action=masquerade src-address=$clientNetwork \
    out-interface=ether1

# Obtain the uplink address and default route via DHCP.
# ---

/ip dhcp-client
add interface=ether1 disabled=no

# Configure the untrusted network on ether2.
# ---
#
# The DHCP server assigns IPv4 addresses and advertises the
# gateway and public DNS servers to connected clients.

/ip address add address=($clientGateway . "/24") interface=ether2

/ip pool add name=untrusted ranges=$clientPool

/ip dhcp-server network add address=$clientNetwork \
    gateway=$clientGateway dns-server=$clientDnsServers

/ip dhcp-server add name=untrusted interface=ether2 \
    address-pool=untrusted disabled=no

}
