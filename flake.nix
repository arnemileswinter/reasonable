{
  description = "An OWL 2 RL reasoner with reasonable performance";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      # Everything about the project comes from the Cargo manifests.
      workspace = (builtins.fromTOML (builtins.readFile ./Cargo.toml)).workspace.package;
      crate = dir: (builtins.fromTOML (builtins.readFile (dir + "/Cargo.toml"))).package;
      pyproject = (builtins.fromTOML (builtins.readFile ./python/pyproject.toml)).project;

      forAllSystems = f: nixpkgs.lib.genAttrs nixpkgs.lib.systems.flakeExposed
        (system: f nixpkgs.legacyPackages.${system});

      packagesFor = pkgs:
        let
          inherit (pkgs) lib;
          src = lib.cleanSource ./.;
          cargoLock.lockFile = ./Cargo.lock;
          meta = {
            inherit (workspace) description homepage;
            license = lib.getLicenseFromSpdxId workspace.license;
          };

          cli = pkgs.rustPlatform.buildRustPackage {
            pname = (crate ./cli).name;
            inherit (workspace) version;
            inherit src cargoLock;
            cargoBuildFlags = [ "--package" (crate ./cli).name ];
            cargoTestFlags = [ "--package" (crate ./cli).name "--package" (crate ./lib).name ];
            meta = meta // { mainProgram = "reasonable"; };
          };

          pythonModule = ps: ps.buildPythonPackage {
            pname = pyproject.name;
            inherit (workspace) version;
            inherit src;
            pyproject = true;
            cargoDeps = pkgs.rustPlatform.importCargoLock cargoLock;
            buildAndTestSubdir = "python";
            maturinBuildFlags = [ "--features" "abi3" ];
            nativeBuildInputs = with pkgs.rustPlatform; [ cargoSetupHook maturinBuildHook ];
            dependencies = [ ps.rdflib ];
            nativeCheckInputs = [ ps.pytestCheckHook ];
            # The tests read example_models/ relative to python/.
            preCheck = "cd python";
            pythonImportsCheck = [ "reasonable" ];
            inherit meta;
          };
        in
        {
          default = cli;
          inherit cli;
          python-module = pythonModule pkgs.python3Packages;
          python = pkgs.python3.withPackages (ps: [ (pythonModule ps) ]);
        };
    in
    {
      packages = forAllSystems packagesFor;

      overlays.default = final: prev: {
        reasonable = (packagesFor final).cli;
        pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
          (pyFinal: _: { reasonable = (packagesFor final).python-module; })
        ];
      };

      checks = forAllSystems (pkgs: { inherit (packagesFor pkgs) cli python-module; });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ (packagesFor pkgs).cli ];
          packages = with pkgs; [ cargo rustc clippy rustfmt maturin python3 ];
        };
      });
    };
}
