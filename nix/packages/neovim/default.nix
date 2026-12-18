{ pkgs
, lib
, self
, vimUtils
, withLspSupport ? true
, nodeJsPkg ? pkgs.nodejs
, goPkg ? pkgs.go
, delvePkg ? pkgs.delve
, golangciLintPkg ? pkgs.golangci-lint
, golangciLintLangServerPkg ? pkgs.golangci-lint-langserver
, goplsPkg ? pkgs.gopls
, extraPackages ? [ ]
, goBuildTags ? ""
, dapConfigurations ? { }
, ...
}:
let

  basePackages = with pkgs; [
    nodeJsPkg
    goPkg
    delvePkg

    gcc
    gnumake
    gnutar

    imagemagick
    markdownlint-cli
    nil
    nixpkgs-fmt
    statix
    tanka
    ueberzugpp

    claude-code
    (pkgs.callPackage ../change-background {
      inherit pkgs;
    })
  ];

  lspPackages =
    with pkgs;
    if withLspSupport then
      (lib.optionals stdenv.isDarwin [
        pngpaste
      ])
      ++ [
        golangciLintPkg
        golangciLintLangServerPkg
        goplsPkg

        stylua
        jdtls
        bash-language-server
        ccls # c++ language server
        codespell
        copilot-language-server
        dockerfile-language-server
        eslint
        eslint_d
        fixjson
        gofumpt
        golines
        gotools
        go-jsonnet
        grafana-alloy
        helm-ls
        mercurial
        jsonnet-language-server
        lua-language-server
        marksman
        pprof
        prettier
        prettierd
        pyright
        shellcheck
        shfmt
        terraform
        terraform-ls
        typescript
        typescript-language-server
        vale
        vim-language-server
        vim-vint
        vscode-langservers-extracted
        write-good
        yaml-language-server
        yamllint

        lua53Packages.luacheck
        lua53Packages.jsregexp
        lua53Packages.tiktoken_core
      ]
    else
      [ ];

  cc =
    if pkgs.stdenv.isDarwin then
      pkgs.stdenv.cc.overrideAttrs
        (old: {
          # The Nix Darwin SDK ships libresolv separately. Outside a dev shell,
          # the SDK setup hooks do not add its headers and library for cgo.
          postFixup = old.postFixup + ''
            echo "-isystem ${lib.getDev pkgs.darwin.libresolv}/include" >> "$out/nix-support/cc-cflags"
            echo "-L${lib.getLib pkgs.darwin.libresolv}/lib" >> "$out/nix-support/cc-ldflags"
          '';
        })
    else
      pkgs.stdenv.cc;

  treesitterPackages = with pkgs; [
    # TODO: not entirely sure which of these fixed it
    # but we did move to clang++, so maybe of the last 2?
    # TODO: libgcc was removed, replace with gcc.cc.libgcc if actually needed
    # libgcc
    libclang
    clangStdenv

    cc
    tree-sitter
  ];

  packages = basePackages ++ treesitterPackages ++ lspPackages ++ extraPackages;

  extraMakeWrapperArgs = lib.optionalString
    (
      packages != [ ]
    ) ''--prefix PATH : "${lib.makeBinPath packages}"'';

  neovim = pkgs.neovim-unwrapped;

  extraLuaPackages = ps: [ ps.magick ];
  luaEnv = neovim.lua.withPackages extraLuaPackages;
  luaWrapperArgs = lib.optionals (luaEnv != null) [
    "--prefix"
    "LUA_PATH"
    ";"
    (neovim.lua.pkgs.luaLib.genLuaPathAbsStr luaEnv)
    "--prefix"
    "LUA_CPATH"
    ";"
    (neovim.lua.pkgs.luaLib.genLuaCPathAbsStr luaEnv)
  ];

  neovimConfig = {
    vimAlias = true;
    withRuby = true;
    withPython3 = true;

    # manually overridden in package
    withNodeJs = false;

    extraPython3Packages =
      ps: with ps; [
        pynvim
        tiktoken
      ];
    inherit extraLuaPackages;
    plugins = with pkgs.vimPlugins; [
      lazy-nvim
      (vimUtils.buildVimPlugin rec {
        pname = "tw-vim-lib";
        version = if (self ? rev) then self.rev else "dirty";
        src = self;
        meta.homepage = "https://github.com/trevorwhitney/tw-vim-lib";
        doCheck = false;
        dontPatchShebangs = true;
        postInstall = ''
          # Remove broken symlinks. Avoid `-xtype l`, which stats the target and
          # aborts with "Permission denied" on absolute symlinks whose target is
          # unreachable inside the Nix sandbox (e.g. Obsidian/Google Drive docs).
          find $out -type l ! -exec test -e {} \; -print -delete
        '';
      })
    ];

    neovimRcContent = builtins.concatStringsSep "\n" (
      with pkgs;
      [
        "lua <<EOF"
        "require('tw').setup({"
      ]
      ++ (
        if withLspSupport then
          [
            "lsp_support = true,"
            "lua_ls_root = '${lua-language-server}',"
            "rocks_tree_root = '${lua53Packages.luarocks}',"
            "jdtls_home = '${jdtls}',"
            "go_build_tags = '${goBuildTags}',"
            "dap_configs = ${lib.generators.toLua { } dapConfigurations},"
          ]
        else
          [
            "lsp_support = false,"
          ]
      )
      ++ [
        "extra_path = {'${cc}/bin', '${tree-sitter}/bin'},"
        "})"
        "EOF"
      ]
    );
  };
in
with pkgs;
(wrapNeovimUnstable neovim (
  neovimConfig
    // {
    wrapperArgs = (lib.escapeShellArgs luaWrapperArgs) + " " + extraMakeWrapperArgs;
  }
))
