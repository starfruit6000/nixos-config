{ lib, stdenvNoCC, fetchurl }:

let
  pins = builtins.fromJSON (builtins.readFile ./pins.json);
in
stdenvNoCC.mkDerivation {
  pname = "openshell";
  version = pins.version;

  src = fetchurl {
    url = pins.cli.url;
    sha256 = pins.cli.sha256;
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    bin_path="$(find . -type f -name openshell | head -n 1)"
    if [ -z "$bin_path" ]; then
      echo "error: openshell binary not found in release tarball" >&2
      exit 1
    fi
    install -Dm755 "$bin_path" "$out/bin/openshell"
    runHook postInstall
  '';

  meta = {
    description = "OpenShell CLI for managing sandboxed AI agent sessions (pinned upstream musl binary)";
    homepage = "https://github.com/ai-openshell/openshell";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "openshell";
  };
}
