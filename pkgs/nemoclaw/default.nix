{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchNpmDeps,
  npmHooks,
  nodejs,
  jq,
  runCommand,
  makeWrapper,
  bash,
  coreutils,
  gnused,
  gawk,
  gnugrep,
  findutils,
  git,
  curl,
  lsof,
  procps,
  openssh,
}:

let
  pins = builtins.fromJSON (builtins.readFile ./pins.json);

  src = fetchFromGitHub {
    owner = "NVIDIA";
    repo = "NemoClaw";
    rev = pins.rev;
    hash = pins.srcHash;
  };

  # Keep only runtime dependencies + typescript/@types/node needed by `npm run build:cli`,
  # and omit @nvidia/openshell-sdk (auth-gated on GitHub Packages; unpacked from the
  # vendored tarball under scripts/vendor/openshell-sdk/ in preBuild).
  cleanedRootLockSrc =
    runCommand "nemoclaw-cleaned-lock-${pins.version}"
      {
        nativeBuildInputs = [ jq ];
      }
      ''
        mkdir -p "$out"
        jq '.devDependencies |= with_entries(select(.key == "typescript" or .key == "@types/node")) | del(.optionalDependencies["@nvidia/openshell-sdk"])' \
          ${src}/package.json > "$out/package.json"
        jq '.packages[""].devDependencies |= with_entries(select(.key == "typescript" or .key == "@types/node")) | del(.packages[""].optionalDependencies["@nvidia/openshell-sdk"]) | .packages |= with_entries(select(.key == "" or .key == "node_modules/typescript" or .key == "node_modules/@types/node" or .key == "node_modules/undici-types" or ((.value.dev // false) == false and .key != "node_modules/@nvidia/openshell-sdk")))' \
          ${src}/package-lock.json > "$out/package-lock.json"
      '';

  cleanedPluginLockSrc =
    runCommand "nemoclaw-plugin-cleaned-lock-${pins.version}"
      {
        nativeBuildInputs = [ jq ];
      }
      ''
        mkdir -p "$out"
        jq '.devDependencies |= with_entries(select(.key == "typescript" or .key == "@types/node"))' \
          ${src}/nemoclaw/package.json > "$out/package.json"
        jq '.packages[""].devDependencies |= with_entries(select(.key == "typescript" or .key == "@types/node")) | .packages |= with_entries(select(.key == "" or .key == "node_modules/typescript" or .key == "node_modules/@types/node" or .key == "node_modules/undici-types" or ((.value.dev // false) == false)))' \
          ${src}/nemoclaw/package-lock.json > "$out/package-lock.json"
      '';

  rootNpmDeps = fetchNpmDeps {
    name = "nemoclaw-${pins.version}-npm-deps";
    src = cleanedRootLockSrc;
    hash = pins.npmDepsHash;
  };

  pluginNpmDeps = fetchNpmDeps {
    name = "nemoclaw-plugin-${pins.version}-npm-deps";
    src = cleanedPluginLockSrc;
    hash = pins.pluginNpmDepsHash;
  };

  bashBootstrapPath = lib.makeBinPath [
    bash
    coreutils
    gnused
    gawk
    gnugrep
    findutils
  ];

  runtimePath = lib.makeBinPath [
    nodejs
    bash
    coreutils
    gnused
    gawk
    gnugrep
    findutils
    git
    curl
    jq
    lsof
    procps
    openssh
  ];
in
stdenv.mkDerivation {
  pname = "nemoclaw";
  version = pins.version;

  inherit src;
  npmDeps = rootNpmDeps;
  npmFlags = [ "--ignore-scripts" ];

  nativeBuildInputs = [
    nodejs
    npmHooks.npmConfigHook
    jq
    makeWrapper
  ];

  postPatch = ''
    cp package.json package.json.orig
    cp package-lock.json package-lock.json.orig
    cp ${cleanedRootLockSrc}/package.json package.json
    cp ${cleanedRootLockSrc}/package-lock.json package-lock.json

    cp nemoclaw/package.json nemoclaw/package.json.orig
    cp nemoclaw/package-lock.json nemoclaw/package-lock.json.orig
    cp ${cleanedPluginLockSrc}/package.json nemoclaw/package.json
    cp ${cleanedPluginLockSrc}/package-lock.json nemoclaw/package-lock.json

    # NixOS does not provide /bin/bash or coreutils in /usr/bin:/bin.
    substituteInPlace bin/nemoclaw.js \
      --replace-fail 'spawnSync("/bin/bash",' 'spawnSync("${bash}/bin/bash",' \
      --replace-fail 'PATH: "/usr/bin:/bin",' 'PATH: "${bashBootstrapPath}:/usr/bin:/bin",'

    # Exclude vitest-only test helper/fixture files from production CLI compilation.
    jq '.exclude += [
      "src/**/*.test-helpers.ts",
      "src/**/*-test-helpers.ts",
      "src/**/*.test-support.ts",
      "src/**/*.test-fixtures.ts",
      "src/**/*-test-fixtures.ts",
      "src/**/*.test-fixture.ts",
      "src/**/__test-helpers__/**"
    ]' tsconfig.src.json > tsconfig.src.json.tmp
    mv tsconfig.src.json.tmp tsconfig.src.json

    printf '%s' "${pins.version}" > .version
    printf '%s' "${pins.rev}" > .source-revision
  '';

  preBuild = ''
    mv package.json.orig package.json
    mv package-lock.json.orig package-lock.json

    mkdir -p node_modules/@nvidia/openshell-sdk
    tar -xzf "scripts/vendor/openshell-sdk/nvidia-openshell-sdk-${pins.openshellSdkVersion}.tgz" \
      --strip-components=1 \
      -C node_modules/@nvidia/openshell-sdk

    node scripts/lib/openshell-sdk-install.mts check
  '';

  buildPhase = ''
    runHook preBuild

    npm run build:cli

    pushd nemoclaw >/dev/null
    npm_config_cache="${pluginNpmDeps}" \
      npm ci --offline --ignore-scripts --no-audit --no-fund
    patchShebangs node_modules
    npm run build
    mv package.json.orig package.json
    mv package-lock.json.orig package-lock.json
    popd >/dev/null

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    pkg_dir="$out/lib/nemoclaw"
    mkdir -p "$pkg_dir" "$out/bin"

    cp -a \
      package.json \
      .version \
      .source-revision \
      agents \
      bin \
      ci \
      dist \
      managed-inference \
      nemoclaw-blueprint \
      node_modules \
      schemas \
      scripts \
      Dockerfile \
      .dockerignore \
      "$pkg_dir/"

    mkdir -p "$pkg_dir/docs/resources"
    cp -a docs/resources/local-credential-form.html "$pkg_dir/docs/resources/"

    mkdir -p "$pkg_dir/nemoclaw"
    cp -a \
      nemoclaw/dist \
      nemoclaw/node_modules \
      nemoclaw/openclaw.plugin.json \
      nemoclaw/package.json \
      "$pkg_dir/nemoclaw/"

    if [ -d src/lib/messaging ]; then
      mkdir -p "$pkg_dir/src/lib"
      cp -a src/lib/messaging "$pkg_dir/src/lib/"
    fi

    # Suffix PATH so system podman and /run/wrappers/bin (newuidmap/newgidmap) are never shadowed.
    makeWrapper "${nodejs}/bin/node" "$out/bin/nemoclaw" \
      --add-flags "$pkg_dir/bin/nemoclaw.js" \
      --suffix PATH : "${runtimePath}"

    makeWrapper "${nodejs}/bin/node" "$out/bin/nemohermes" \
      --add-flags "$pkg_dir/bin/nemohermes.js" \
      --suffix PATH : "${runtimePath}"

    makeWrapper "${nodejs}/bin/node" "$out/bin/nemo-deepagents" \
      --set NEMOCLAW_AGENT "langchain-deepagents-code" \
      --set NEMOCLAW_INVOKED_AS "nemo-deepagents" \
      --add-flags "$pkg_dir/bin/nemoclaw.js" \
      --suffix PATH : "${runtimePath}"

    makeWrapper "${nodejs}/bin/node" "$out/bin/nemoclaw-acp" \
      --add-flags "$pkg_dir/dist/lib/acp/main.js" \
      --suffix PATH : "${runtimePath}"

    makeWrapper "${nodejs}/bin/node" "$out/bin/nemoclaw-blueprint-runner" \
      --add-flags "$pkg_dir/dist/lib/blueprint-runner.js" \
      --suffix PATH : "${runtimePath}"

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME="$TMPDIR" "$out/bin/nemoclaw" --version | grep -F "nemoclaw v${pins.version}"
    HOME="$TMPDIR" "$out/bin/nemohermes" --version | grep -F "nemohermes v${pins.version}"
    HOME="$TMPDIR" "$out/bin/nemo-deepagents" --version | grep -F "nemo-deepagents v${pins.version}"
    runHook postInstallCheck
  '';

  meta = {
    description = "NVIDIA NemoClaw CLI (OpenClaw, Hermes, and Deep Agents inside OpenShell)";
    homepage = "https://github.com/NVIDIA/NemoClaw";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "nemoclaw";
  };
}
