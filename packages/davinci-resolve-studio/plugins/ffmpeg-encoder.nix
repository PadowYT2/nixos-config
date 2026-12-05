{
  stdenv,
  fetchFromGitHub,
  cmake,
  ffmpeg,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "ffmpeg-encoder-plugin";
  version = "1.5.1";

  src = fetchFromGitHub {
    owner = "EdvinNilsson";
    repo = "ffmpeg_encoder_plugin";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ydIDdXargch69rUL6gLLxwPOysAtW7bsyCFyvL8Qvak=";
  };

  nativeBuildInputs = [cmake ffmpeg];
  buildInputs = [ffmpeg];
  runtimeDependencies = [ffmpeg];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/IOPlugins/ffmpeg_encoder_plugin.dvcp.bundle/Contents/Linux-x86-64/
    cp ffmpeg_encoder_plugin.dvcp $out/IOPlugins/ffmpeg_encoder_plugin.dvcp.bundle/Contents/Linux-x86-64/
    runHook postInstall
  '';
})
