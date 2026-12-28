{
  lib,
  buildNpmPackage,
  nodejs,
  makeWrapper,
  git,
  xdg-utils,
  managedConfig ? null,
}:

buildNpmPackage {
  pname = "pair-review";
  version = (lib.importJSON ./package.json).version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./package.json
      ./package-lock.json
    ];
  };

  npmDepsHash = "sha256-Q9RMLVX/cTZRu1URjR9o/QA9ywlMkztvegM7ueVUfNo=";
  dontNpmBuild = true;
  nativeBuildInputs = [ makeWrapper ];
  env.npm_config_build_from_source = "true";

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/pair-review" "$out/bin"
    cp -r node_modules "$out/lib/pair-review/"
    appDir="$out/lib/pair-review/node_modules/@in-the-loop-labs/pair-review"
    ${lib.optionalString (managedConfig != null) ''
      install -m644 ${managedConfig} "$appDir/config.managed.json"
    ''}
    makeWrapper ${lib.getExe nodejs} "$out/bin/pair-review" \
      --add-flags "$appDir/bin/pair-review.js" \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          xdg-utils
        ]
      }
    ln -s "$appDir/bin/git-diff-lines" "$out/bin/git-diff-lines"

    runHook postInstall
  '';

  meta = {
    description = "AI-assisted code review";
    homepage = "https://github.com/in-the-loop-labs/pair-review";
    license = lib.licenses.asl20;
    mainProgram = "pair-review";
    platforms = lib.platforms.linux;
  };
}
