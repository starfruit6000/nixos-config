{ modulesPath, ... }:

{
  imports = [
    "${modulesPath}/virtualisation/qemu-vm.nix"
  ];

  networking.hostName = "nixos-vm";

  users.users.gorgonzola5000.initialPassword = "test";
  security.sudo.wheelNeedsPassword = false;

  services.openssh.enable = true;

  virtualisation = {
    memorySize = 4096;
    cores = 4;
    diskSize = 20480;
    forwardPorts = [
      {
        from = "host";
        host.port = 2222;
        guest.port = 22;
      }
    ];
  };
}
