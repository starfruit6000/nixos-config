{ pkgs, inputs, ... }:

let
  agentVmCli = import ../pkgs/agent-vm {
    inherit pkgs;
    vmPackage = inputs.self.nixosConfigurations.agent-vm.config.system.build.vm;
    fencedVmPackage = inputs.self.nixosConfigurations.agent-vm-fenced.config.system.build.vm;
    defaultPolicyPath = "/etc/agent-vm/policy.yaml";
  };
in
{
  boot.kernelModules = [ "kvm-intel" ];

  users.users.gorgonzola5000.extraGroups = [ "kvm" ];

  environment.systemPackages = [
    agentVmCli
  ];

  environment.etc."agent-vm/policy.yaml".source = ../pkgs/agent-vm/policy.yaml;
}
