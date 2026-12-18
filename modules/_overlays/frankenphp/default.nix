{inputs, ...}: {
  imports = [
    "${(inputs.patcher.lib.forPkgs inputs.nixpkgs.legacyPackages.x86_64-linux).file {
      file = "${inputs.nixpkgs}/nixos/modules/services/web-servers/caddy/default.nix";
      patches = [./default.patch];
    }}"
  ];
}
