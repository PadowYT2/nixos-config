{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_24,
  xray,
  s6,
  makeWrapper,
  libnftnl,
  libmnl,
}:
buildNpmPackage (finalAttrs: {
  pname = "remnawave-node";
  version = "3.4.6";

  src = fetchFromGitHub {
    owner = "remnawave";
    repo = "node";
    tag = finalAttrs.version;
    hash = "sha256-ywtkfaxFEZC6pFnhn8T7HxOWJSRG4PcSJusN5DwA/l8=";
  };

  nodejs = nodejs_24;

  npmDepsHash = "sha256-Y1bbJlaaUJcg6QwPTZMBC6PqN9lGFb5pv894YoQbn+0=";

  nativeBuildInputs = [makeWrapper];

  postPatch = ''
    substituteInPlace src/modules/xray-core/xray.service.ts \
      --replace-fail "this.xrayPath = '/usr/local/bin/rw-core';" "this.xrayPath = '${lib.getExe xray}';"

    substituteInPlace src/modules/xray-core/xray-process.service.ts \
      --replace-fail "S6_SVC = '/command/s6-svc';" "S6_SVC = '${lib.getExe' s6 "s6-svc"}';" \
      --replace-fail "S6_SVSTAT = '/command/s6-svstat';" "S6_SVSTAT = '${lib.getExe' s6 "s6-svstat"}';" \
      --replace-fail "CORE_LINK = '/usr/local/bin/rw-core';" "CORE_LINK = '${lib.getExe xray}';"
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/{share/remnawave-node,bin}
    cp -r dist libs node_modules package.json $out/share/remnawave-node/

    makeWrapper ${lib.getExe nodejs_24} $out/bin/remnawave-node \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [libnftnl libmnl]}" \
      --add-flags "--max-http-header-size=65536" \
      --add-flags "$out/share/remnawave-node/dist/main.js"

    runHook postInstall
  '';

  meta = {
    description = "Node component for Remnawave";
    homepage = "https://docs.rw";
    changelog = "https://github.com/remnawave/node/releases/tag/${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    mainProgram = "remnawave-node";
    platforms = lib.platforms.linux;
  };
})
