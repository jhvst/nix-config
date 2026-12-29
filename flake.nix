# https://xyno.space/post/nix-darwin-introduction
# https://github.com/Misterio77/nix-starter-configs/tree/main/standard
# https://sourcegraph.com/github.com/shaunsingh/nix-darwin-dotfiles@8ce14d457f912f59645e167707c4d950ae1c3a6e/-/blob/flake.nix
{
  inputs = {
    agenix-rekey.inputs.nixpkgs.follows = "nixpkgs";
    agenix-rekey.url = "github:oddlama/agenix-rekey";
    agenix.inputs.nixpkgs.follows = "nixpkgs";
    agenix.url = "github:ryantm/agenix";
    aria2_exporter.inputs.nixpkgs.follows = "nixpkgs";
    aria2_exporter.url = "github:timhae/aria2_exporter?ref=pull/137/head";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    flake-parts.url = "github:hercules-ci/flake-parts";
    gadget.url = "path:./flakeModules/gadget";
    git-hooks-nix.url = "github:cachix/git-hooks.nix";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    homestakeros-base.inputs.nixpkgs.follows = "nixpkgs";
    homestakeros-base.url = "github:ponkila/homestakeros?dir=nixosModules/base";
    homestaking-infra.inputs.nixpkgs.follows = "nixpkgs";
    homestaking-infra.url = "github:ponkila/homestaking-infra";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixvim.url = "github:nix-community/nixvim";
    runtime-modules.inputs.nixpkgs.follows = "nixpkgs";
    runtime-modules.url = "github:tupakkatapa/nixos-runtime-modules";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    sops-nix.url = "github:Mic92/sops-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    treefmt-nix.url = "github:numtide/treefmt-nix";
  };

  outputs = { self, ... }@inputs:

    inputs.flake-parts.lib.mkFlake { inherit inputs; } rec {

      systems = [ "x86_64-linux" ];
      imports = [
        inputs.gadget.flakeModules.gadget
        inputs.agenix-rekey.flakeModule
        inputs.flake-parts.flakeModules.easyOverlay
        inputs.git-hooks-nix.flakeModule
        inputs.treefmt-nix.flakeModule
      ];

      perSystem = { pkgs, config, system, inputs', ... }:
        let
          trezorPythonOverrides = _: super: {
            construct-classes = super.construct-classes.overridePythonAttrs (old: {
              patches = (old.patches or [ ]) ++ [
                ./patches/construct-classes-flit-core.patch
              ];
            });
            eth-keyfile = super.eth-keyfile.overridePythonAttrs (old: {
              patches = (old.patches or [ ]) ++ [
                ./patches/eth-keyfile-pycryptodome.patch
              ];
            });
          };

          nixpkgs-patched = import
            ((import inputs.nixpkgs { inherit system; }).applyPatches {
              name = "nixpkgs-pr-patches";
              src = inputs.nixpkgs;
              patches = [
                ./patches/499028.patch
              ];
            })
            {
              inherit system;
              config.permittedInsecurePackages = [
                "python3.14-ecdsa-0.19.2"
              ];
            };
        in

        {

          gadget.project = "nix-config";
          gadget.agents = [
            { program = pkgs.pi-coding-agent; }
          ];

          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = [
              self.overlays.default
            ];
            config = {
              allowUnfree = true;
              permittedInsecurePackages = [
                "python3.13-ecdsa-0.19.2"
              ];
            };
          };

          overlayAttrs = {
            inherit (config.packages)
              ndi
              passage
              python313
              samba
              trezor-agent
              trezorctl
              uefi-firmware-parser
              ;
          };

          treefmt.config = {
            projectRootFile = "flake.nix";
            flakeFormatter = true;
            flakeCheck = true;
            programs = {
              nixpkgs-fmt.enable = true;
              deadnix.enable = true;
              statix.enable = true;
            };
            settings.global.excludes = [ "*/flake.nix" ];
          };

          pre-commit = {
            check.enable = true;
            settings.hooks = {
              flake-checker.enable = true;
              treefmt = {
                enable = true;
                package = config.treefmt.build.wrapper;
              };
              update-nixpkgs = {
                enable = true;
                name = "update-nixpkgs";
                entry = toString (pkgs.writeShellScript "update-nixpkgs" ''
                  set -euo pipefail

                  before=$(${pkgs.coreutils}/bin/sha256sum flake.lock)
                  ${pkgs.nix}/bin/nix flake update nixpkgs
                  after=$(${pkgs.coreutils}/bin/sha256sum flake.lock)

                  if [ "$before" != "$after" ]; then
                    echo "nixpkgs has been updated upstream" >&2
                    exit 1
                  fi
                '');
                language = "system";
                pass_filenames = false;
                always_run = true;
                stages = [ "pre-push" ];
              };
              flake-check = {
                enable = true;
                name = "nix flake check";
                entry = toString (pkgs.writeShellScript "flake-check" ''
                  set -euo pipefail

                  root=$(${pkgs.git}/bin/git rev-parse --show-toplevel)
                  rev=$(${pkgs.git}/bin/git rev-parse "''${PRE_COMMIT_TO_REF:-HEAD}")

                  ${pkgs.nix}/bin/nix flake check "git+file://$root?rev=$rev"
                '');
                language = "system";
                pass_filenames = false;
                always_run = true;
                stages = [ "pre-push" ];
                after = [ "update-nixpkgs" ];
              };
            };
          };

          devShells = {
            default = pkgs.mkShell {
              nativeBuildInputs = with pkgs; [
                cobang
                config.agenix-rekey.package
                nix-tree
                ripgrep
                sops
                ssh-to-age
                systemdUkify
                tomb
                xkcdpass
                yubioath-flutter
                config.packages.gadget
                config.packages.gadget-bootstrap
              ];
              shellHook = ''
                ${config.pre-commit.installationScript}
                ${config.packages.gadget-bootstrap.shellHook}
              '';
            };
          };

          packages = {
            "savilerow" = pkgs.callPackage ./packages/savilerow { };
            "neovim" = inputs'.nixvim.legacyPackages.makeNixvimWithModule {
              inherit pkgs;
              module = {
                imports = [ self.nixosModules.neovim ];
              };
            };
            "passage" = pkgs.passage.overrideAttrs (_oldAttrs: {
              src = pkgs.fetchFromGitHub {
                owner = "remko";
                repo = "passage";
                rev = "fba940f9e9ffbad7b746f26b8d6323ef6f746187";
                hash = "sha256-1jQCEMeovDjjKukVHaK4xZiBPgZpNQwjvVbrbdeAXrE=";
              };
            });
            "ndi" = pkgs.ndi.overrideAttrs (oldAttrs: {
              src = oldAttrs.src.overrideAttrs (_: {
                outputHash = "sha256-GwZsygdtPotJpfHcf793BllnJWgH48teo4fFdBdurOY=";
              });
            });
            "trezor-agent" =
              let
                python = nixpkgs-patched.python3.override {
                  packageOverrides = trezorPythonOverrides;
                };
              in
              python.pkgs.toPythonApplication python.pkgs.trezor-agent;
            "trezorctl" =
              let
                python = pkgs.python3.override {
                  packageOverrides = trezorPythonOverrides;
                };
              in
              python.pkgs.toPythonApplication (
                python.pkgs.trezor.overridePythonAttrs (prev: {
                  dependencies = prev.dependencies
                    ++ prev.optional-dependencies.ble
                    ++ prev.optional-dependencies.extra
                    ++ prev.optional-dependencies.ethereum;
                })
              );
            "python313" = pkgs.python313.override {
              packageOverrides = _: _: {
                trezor-agent =
                  (nixpkgs-patched.python313.override {
                    packageOverrides = trezorPythonOverrides;
                  }).pkgs.trezor-agent;
              };
            };
            "samba" = (pkgs.samba.override {
              enableMDNS = true;
            }).overrideAttrs (prev: {
              buildInputs = prev.buildInputs ++ [ pkgs.libevent ];
              wafConfigureFlags = prev.wafConfigureFlags ++ [ "--with-prometheus-exporter" ];
            });
            "uefi-firmware-parser" = pkgs.python3Packages.uefi-firmware;

            "muro" = flake.nixosConfigurations.muro.config.system.build.kexecTree;
            "starlabs" = flake.nixosConfigurations.starlabs.config.system.build.kexecTree;
          };

          apps.diff = {
            type = "app";
            program = toString (pkgs.writeShellScript "diff-nixos" ''
              host="''${1:-$(${pkgs.hostname}/bin/hostname)}"
              ${pkgs.nix}/bin/nix build "${self}#nixosConfigurations.$host.config.system.build.toplevel" --no-link --print-out-paths \
                | ${pkgs.coreutils}/bin/tail -n1 \
                | xargs ${pkgs.nvd}/bin/nvd diff /run/current-system
            '');
            meta.description = "compares git version with the current system";
          };
        };

      flake =
        let
          inherit (self) outputs;

          muro = {
            system = "x86_64-linux";
            specialArgs = { inherit inputs outputs; };
            modules = [
              ./nix-settings.nix
              ./nixosConfigurations/muro
              inputs.agenix-rekey.nixosModules.default
              inputs.agenix.nixosModules.default
              inputs.aria2_exporter.nixosModules.aria2_exporter
              inputs.gadget.nixosModules.gadget
              inputs.home-manager.nixosModules.home-manager
              inputs.homestakeros-base.nixosModules.kexecTree
              inputs.homestaking-infra.nixosModules.monitoring
              inputs.runtime-modules.nixosModules.runtimeModules
              inputs.sops-nix.nixosModules.sops
              self.homeModules.default
              self.nixosModules.default
              self.nixosModules.uxplay
              {
                age.rekey = {
                  localStorageDir = ./nixosConfigurations/muro/secrets/agenix-rekey;
                  masterIdentities = [
                    {
                      identity = ./nixosModules/agenix-rekey/masterIdentities/juuso.hmac;
                      pubkey = "age12lz3jyd2weej5c4mgmwlwsl0zmk2tdgvtflctgryx6gjcaf3yfsqgt7rnz";
                    }
                    {
                      identity = ./nixosModules/agenix-rekey/masterIdentities/juuso-yubikey-beta.hmac;
                      pubkey = "age1des79v6xqh3ylway0lwlggf0ldckcej0w3a4njytvq6us2yp3erszz39uk";
                    }
                  ];
                  storageMode = "local";
                };
                services.runtimeModules = {
                  enable = true;
                  flakeUrl = "path:${self.outPath}";
                  modules = [
                    {
                      name = "gaming";
                      imports = [ ./runtimeModules/gaming.nix ];
                      skipValidation = true;
                    }
                    {
                      name = "teleconference";
                      imports = [ ./runtimeModules/telco.nix ];
                    }
                    {
                      name = "research";
                      imports = [ ./runtimeModules/research.nix ];
                      skipValidation = true;
                    }
                    {
                      name = "photoprism-sean";
                      imports = [ ./nixosContainers/photoprism.nix ];
                    }
                  ];
                };
              }
            ];
          };

          starlabs = {
            system = "x86_64-linux";
            specialArgs = { inherit inputs outputs; };
            modules = [
              ./nix-settings.nix
              ./nixosConfigurations/starlabs
              inputs.agenix-rekey.nixosModules.default
              inputs.agenix.nixosModules.default
              inputs.home-manager.nixosModules.home-manager
              inputs.homestakeros-base.nixosModules.kexecTree
              inputs.homestaking-infra.nixosModules.monitoring
              inputs.runtime-modules.nixosModules.runtimeModules
              inputs.sops-nix.nixosModules.sops
              self.homeModules.default
              self.nixosModules.default
              self.nixosModules.uxplay
              inputs.gadget.nixosModules.gadget
              {
                age.rekey = {
                  localStorageDir = ./nixosConfigurations/starlabs/secrets/agenix-rekey;
                  masterIdentities = [{
                    identity = ./nixosModules/agenix-rekey/masterIdentities/juuso.hmac;
                    pubkey = "age12lz3jyd2weej5c4mgmwlwsl0zmk2tdgvtflctgryx6gjcaf3yfsqgt7rnz";
                  }];
                  storageMode = "local";
                };
                services.runtimeModules = {
                  enable = true;
                  flakeUrl = "path:${self.outPath}";
                  modules = [
                    {
                      name = "gaming";
                      imports = [ ./runtimeModules/gaming.nix ];
                      skipValidation = true;
                    }
                    {
                      name = "research";
                      imports = [ ./runtimeModules/research.nix ];
                      skipValidation = true;
                    }
                  ];
                };
              }
            ];
          };

          photoprism-sean = {
            system = "x86_64-linux";
            specialArgs = { inherit inputs outputs; };
            modules = [
              ./nix-settings.nix
              ./nixosConfigurations/photoprism
              ./nixosModules/multi-service
              {
                boot.isContainer = true;
                multi-service = {
                  user = "sean";
                  port = 2342;
                };
              }
            ];
          };

        in
        {

          nixosConfigurations = {
            "muro" = inputs.nixpkgs.lib.nixosSystem muro;
            "starlabs" = inputs.nixpkgs.lib.nixosSystem starlabs;
            "photoprism-sean" = inputs.nixpkgs.lib.nixosSystem photoprism-sean;
          };

          nixosModules = {
            default = { imports = [ ./nixosModules ]; };
            neovim = { imports = [ ./nixosModules/neovim ]; };
            uxplay = { imports = [ ./nixosModules/uxplay ]; };
          };

          homeModules = {
            default = { imports = [ ./homeModules ]; };
          };

          templates."musl" = {
            path = ./templates/musl;
            description = "Flake template showing musl cross compilation";
          };
        };
    };
}
