{ lib, stdenv, fetchurl, autoPatchelfHook, makeWrapper, ripgrep, wayland }:
let
  release = lib.importJSON ./release.json;
  asset = release.assets.${stdenv.hostPlatform.system}
    or (throw "OpenCode upstream binary unavailable for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "opencode";
  inherit (release) version;

  src = fetchurl {
    url = "https://opencode.ai/files/bin/${release.version}/${asset.name}";
    inherit (asset) hash;
  };

  sourceRoot = ".";
  strictDeps = true;
  nativeBuildInputs = [ autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib wayland ];
  runtimeDependencies = [ wayland ];
  dontBuild = true;
  # Stripping removes the embedded JavaScript from the standalone Bun executable.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 opencode "$out/bin/opencode"
    wrapProgram "$out/bin/opencode" \
      --set OPENCODE_DISABLE_AUTOUPDATE true \
      --suffix PATH : ${lib.makeBinPath [ ripgrep ]}
    runHook postInstall
  '';

  meta = {
    description = "OpenCode coding agent from the official upstream release";
    homepage = "https://opencode.ai";
    license = lib.licenses.mit;
    mainProgram = "opencode";
    platforms = builtins.attrNames release.assets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
