{ config, ... }:

{
  # CoolerControl has no fan controls with the default kernel drivers. This
  # configuration enables CoolerControl and loads nct6687 instead of nct6683.
  #
  # ASRock Z890 Pro-A WiFi: NCT6686D, customer ID 0x163d.
  # Kernel 6.18.54 nct6683: ID unsupported; force=1 exposes read-only PWM,
  # no pwm*_enable. CoolerControl requires a driver with writable PWM.
  # nct6687: board compatibility unverified; nct6683 blacklisted to avoid conflict.
  boot.extraModulePackages = [ config.boot.kernelPackages.nct6687d ];
  boot.kernelModules = [ "nct6687" ];
  boot.blacklistedKernelModules = [ "nct6683" ];

  programs.coolercontrol.enable = true;
}
