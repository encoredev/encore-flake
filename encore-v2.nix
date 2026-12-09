{ stdenv
, lib
, fetchurl
, zlib
, autoPatchelfHook
, makeWrapper
, installShellFiles
, channel
, release
}:
assert builtins.elem channel [ "stable" "alpha" "beta" "nightly" ];
let
  platform = {
    "x86_64-linux" = { checksum = "linux_amd64"; target = "x86_64-unknown-linux-gnu"; };
    "x86_64-darwin" = { checksum = "darwin_amd64"; target = "x86_64-apple-darwin"; };
    "aarch64-linux" = { checksum = "linux_arm64"; target = "aarch64-unknown-linux-gnu"; };
    "aarch64-darwin" = { checksum = "darwin_arm64"; target = "aarch64-apple-darwin"; };
  }.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation rec {
  # Stable is the `encore` command itself; prereleases install beside it.
  pname = if channel == "stable" then "encore" else "encore-${channel}";
  version = release.version;

  src = fetchurl {
    url = "https://d2f391esomvqpi.cloudfront.net/v2/v${version}/encore-${platform.target}.tar.gz";
    sha256 = release.checksums.${platform.checksum};
  };

  dontBuild = true;

  nativeBuildInputs = [ makeWrapper installShellFiles ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib zlib ];

  # Go stdlib ELF test fixtures contain dependencies that are not used at runtime.
  autoPatchelfIgnoreMissingDeps = [ "libtiff.so.6" "libstdc++.so.6" ];

  unpackPhase = ''
    runHook preUnpack
    mkdir distribution
    tar -C distribution -xzf "$src"
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec" "$out/bin"
    cp -R distribution/. "$out/libexec/"
    # The CLI locates Go, CUE, and both SDK modules relative to its real binary.
    # Keep that layout private; expose only the channel command in a Nix profile.
    ln -s "$out/libexec/bin/encore" "$out/bin/${pname}"
    # Git looks up the helper for encore:// remotes by name on PATH.
    # Releases from before the helper existed, like 2.0.0-alpha.17, lack it.
    if [ -e "$out/libexec/bin/git-remote-encore" ]; then
      ln -s "$out/libexec/bin/git-remote-encore" "$out/bin/git-remote-encore"
    fi
    runHook postInstall
  '';

  postFixup = ''
    # Framework builds use cgo and therefore need a C compiler at runtime.
    wrapProgram "$out/libexec/bin/encore" \
      --prefix PATH : ${lib.makeBinPath [ stdenv.cc ]}
  '';

  # Generate from the wrapped CLI after platform fixups.
  postPhases = lib.optional (stdenv.buildPlatform.canExecute stdenv.hostPlatform) "installCompletionsPhase";
  installCompletionsPhase = ''
    encore="$out/bin/${pname}"
    for shell in bash fish zsh; do
      if "$encore" completion "$shell" --help >/dev/null 2>&1; then
        "$encore" completion "$shell" > "completion.$shell"
        test -s "completion.$shell"
        installShellCompletion --cmd "${pname}" "--$shell" "completion.$shell"
      fi
    done
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/${pname}" --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Encore v2 CLI (${channel} channel)";
    homepage = "https://encore.dev";
    license = lib.licenses.mpl20;
    mainProgram = pname;
    platforms = [ "x86_64-linux" "x86_64-darwin" "aarch64-linux" "aarch64-darwin" ];
    # Any channel's git-remote-encore works against the platform, but equal
    # priorities would make installing two channels together a collision.
    priority = {
      stable = 5;
      beta = 6;
      alpha = 7;
      nightly = 8;
    }.${channel};
  };
}
