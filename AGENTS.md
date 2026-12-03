# RTM-Lua の構築とテスト

## 共通

- コマンドは、特に指定がなければリポジトリのルートで実行する。
- 対応する Lua の範囲は rockspec 上では 5.1〜5.4。LuaJIT では Lua 5.1 系のモジュールとテスト入口を使う。LuaSocket などのネイティブモジュールは、実行する Lua の ABI と CPU アーキテクチャに合わせる。
- 実行時に OiL、LuaIDL、LOOP、LuaSocket、LuaLogging、uuid が必要。全テストには LuaUnit と CORBA ネームサービス、カバレッジ計測には LuaCov も用意する。
- チェックアウトを直接テストする場合、`lua/?.lua` と `test/?.lua` を検索パスの先頭に置く。Manager は `lua/idl/` から IDL を読むため、ルートの `idl/` の内容をそこに配置する。インストール済みの RTM-Lua をテストしてしまわないよう、`require("openrtm.Manager")` が現在のチェックアウトを参照する設定で実行する。

## Ubuntu・Debian 系

Lua 本体と開発用ヘッダー、LuaRocks、C/C++ コンパイラ、make、CMake を用意する。LuaRocks は対象の Lua バージョンを明示して実行する。以下は Lua 5.3 の例。

```sh
luarocks --lua-version=5.3 make spec/openrtm-0.5-3.rockspec
luarocks --lua-version=5.3 install luaunit
luarocks --lua-version=5.3 install luacov
eval "$(luarocks --lua-version=5.3 path)"
mkdir -p lua/idl
cp idl/*.idl lua/idl/
export LUA_PATH="lua/?.lua;test/?.lua;${LUA_PATH:-;}"
```

CI と同じ OiL を使う場合は、対象バージョンの Dockerfile にある取得・構築手順に従う。Lua 5.3 の Dockerfile は OiL 0.7 のソースにリポジトリの `thirdparty/oil/corba/giop/Codec.lua` を適用している。

## Ubuntu 20.04 の Docker CI

Lua 5.1、5.2、5.3 用の Dockerfile が `scripts/ubuntu_2004_lua51/`、`scripts/ubuntu_2004_lua52/`、`scripts/ubuntu_2004_lua53/` にある。Dockerfile の `COPY RTM-Lua` に合わせて、ビルドコンテキスト直下に `RTM-Lua` という名前でチェックアウトを置く。手元のディレクトリ名が異なる場合は、一時ディレクトリに作業中のソースをその名前でコピーする。

```sh
# ディレクトリ名が RTM-Lua のチェックアウト直下で実行
docker build -f scripts/ubuntu_2004_lua53/Dockerfile -t rtm-lua:lua53 ..
docker run --rm rtm-lua:lua53

mkdir -p coverage-docker
docker build -f scripts/ubuntu_2004_lua53_cov/Dockerfile -t rtm-lua:lua53-cov ..
docker run --rm --mount "type=bind,source=$PWD/coverage-docker,target=/root/share" rtm-lua:lua53-cov
cat coverage-docker/luacov.report.out
```

テスト用イメージはコンテナ内でネームサービスを起動する。

## Windows（PowerShell）

### 配布ランタイムでチェックアウトを実行

[RTM-Lua のリリース](https://github.com/Nobu19800/RTM-Lua/releases)から対象のランタイムを展開する。Python 版・C++ 版との `corba_cdr` 接続には `cc` 付きの配布物を使う。Lua 5.4 と LuaJIT では、展開先と実行ファイルをそれぞれ切り替える。

```powershell
$runtime = 'C:\rtm\openrtm-lua-0.5.0-cc-x64-lua5.4'
$luaExe = Join-Path $runtime 'bin\lua.exe' # LuaJIT の場合は bin\luajit.exe
$rockVersion = '5.4' # LuaJIT の場合は 5.1
$env:Path = "$runtime\bin;$env:Path"
luarocks --lua-version=$rockVersion install luaunit
luarocks --lua-version=$rockVersion install luacov
$rockPath = luarocks --lua-version=$rockVersion path --lr-path
$rockCPath = luarocks --lua-version=$rockVersion path --lr-cpath
$env:LUA_PATH = "lua/?.lua;test/?.lua;$runtime/lua/?.lua;$runtime/lua/?/init.lua;$rockPath;;"
$env:LUA_CPATH = "$runtime/clibs/?.dll;$rockCPath;;"
New-Item -ItemType Directory -Force lua/idl | Out-Null
Copy-Item idl/*.idl lua/idl/
& $luaExe -v
```

### LuaRocks でインストール・配布物を構築

- インストールには `luarocks --lua-version=5.4 make spec_win/openrtm-0.5-3.rockspec` を使う。Windows 用 rockspec が自動導入しない OiL、LuaIDL、LuaLogging は事前に用意する。
- 配布物をソースから作る場合、Visual Studio の C++ ツールチェーン、CMake、`tar`、対象アーキテクチャの OpenSSL を用意する。リポジトリ外の専用ビルドディレクトリを作業場所にして、チェックアウトの `scripts/install_lua54_x64.ps1` など、対象に対応するスクリプトを絶対パスで実行する。LuaSec 用の OpenSSL は `$env:OPENSSL_ROOT_DIR` に指定する。LuaJIT 用の `scripts/install_luajit_x64.ps1` は Visual Studio 2019 Community の `vcvarsall.bat` を前提とするため、スクリプト内のパスをローカル環境に合わせる。これらは作業ディレクトリ配下に依存をダウンロードし、ビルド・インストール先を作り直す。
- 配布用スクリプトは GitHub 上のブランチから RTM-Lua のソースを取得する。ローカル変更を検証するときは、配布物のランタイムを用意したうえで前節の方法でチェックアウトを読み込む。

## その他の環境

- **macOS・FreeBSD・Haiku** では、対象 OS の方法で Lua、LuaRocks、ネイティブモジュールの構築環境を用意する。その後は Ubuntu・Debian 系と同じ rockspec とテスト入口を使う。OiL の構築方法やライブラリ探索パスは OS ごとの手順を参照する。
- **Raspbian・ev3dev** では、ターゲットの CPU アーキテクチャ向けに依存モジュールを用意し、対象機上でテストする。
- **Windows 10 IoT** では対象機のアーキテクチャに合わせて Windows 用配布物を構築し、対象機に展開する。対応する PowerShell スクリプトは `scripts/` にある。

OS 固有の導入や配置は [RTM-Lua マニュアルのインストール手順](https://nobu19800.github.io/RTM-Lua/docs/)を参照する。

## 全テストの実行

全テストを開始する前に、既存のネームサービスを確認する。ローカルにテスト用のサービスを立てる場合は、omniORB の `omniNames` を別ターミナルで起動する。ログを分けるため、`<names-dir>` は作成済みのテスト専用ディレクトリに置き換える。テスト後は起動したプロセスを終了する。

```text
omniNames -start 2809 -always -datadir "<names-dir>" -ORBendPoint giop:tcp:127.0.0.1:2809
```

| 処理系 | リポジトリルートでの実行例 |
| --- | --- |
| Lua 5.2〜5.4 | `lua test/all_test.lua -v` |
| Lua 5.1 | `lua5.1 test/all_test51.lua -v` |
| LuaJIT | `luajit test/all_test51.lua -v` |

Windows で配布ランタイムを使う場合は、実行ファイル名を `& $luaExe` に置き換える。Windows の共有メモリ転送を検証するときは LuaJIT を使う。

## カバレッジ

同じテストコマンドに `-lluacov` をスクリプト名の前に加える。例は `lua5.4 -lluacov test/all_test.lua -v` と `luajit -lluacov test/all_test51.lua -v`。ルートの `.luacov` に従い `luacov.stats.out` と `luacov.report.out` が生成される。レポートは PowerShell なら `Get-Content luacov.report.out`、POSIX シェルなら `cat luacov.report.out` で表示する。

処理系ごとに比較する場合は、各実行の成果物を別の場所に保存し、既存の `luacov.stats.out` がない状態で次の計測を始める。Windows でレポート生成時にパスの文字コードエラーが出る場合は、ASCII 文字だけのパスに配置した同じ作業ツリーで実行する。
