{ pkgs, userName, ... }:

{
  home-manager.users.${userName} = { config, pkgsUnstable, ... }: {
    # SDK components are managed through Android Studio's SDK Manager.
    home.packages = [ pkgsUnstable.android-studio ];
    # NDK (Side by side) is installed through SDK Manager under
    # $ANDROID_HOME/ndk/<version>; projects select it with android.ndkVersion.
    home.sessionVariables.ANDROID_HOME =
      "${config.home.homeDirectory}/Workspace/Android/Sdk";
  };

  # ADB for Android device debugging; systemd grants the active local session
  # USB access through uaccess.
  environment.systemPackages = [ pkgs.android-tools ];

  # KVM access for Android Emulator.
  users.users.${userName}.extraGroups = [ "kvm" ];
}
