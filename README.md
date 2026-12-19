# xmake-rules

LeviRuntime 的独立 Xmake 打包和接口导出规则。

正式项目通过 Xmake 包依赖加载规则，无需手动克隆本仓库或依赖相邻目录布局：

```lua
add_repositories("lr-repo https://github.com/LeviRuntime/xmake-repo.git")
add_requires("lr-repo@xmake-rules 0.1.0", {alias = "xmake-rules"})

target("MyMod")
    add_packages("xmake-rules")
    add_rules("@xmake-rules/modpacker")
    add_rules("@xmake-rules/sdkpacker", {patterns = {"**.public.h"}})
```

显式指定 `lr-repo@` 时，使用 `alias = "xmake-rules"`，使 `add_packages` 和 `@xmake-rules/...` 能通过同一个名称找到规则包。

- `sdkpacker`：通过 `xmake package` 打包所选公开头和库，支持文件筛选、头文件后缀转换及 include 修复。`match = "regex"` 使用随仓库分发的纯 Lua 实现，无需 Python。
- `modpacker`：共享库构建后暂存 DLL、符号、资源和 `manifest.json`；默认清单仅含 `entry`、`name`、`type`，仓库信息与 Git 版本按需启用。
- `metadata`：按目标的实际 C++ 编译配置导出自己的接口，可额外导出选中的依赖；基础设施可显式生成完整分包。

`repository_info = true` 在 GitHub Actions 中优先读取 `GITHUB_EVENT_PATH` 的仓库快照，无需联网或认证。仅当本地只有 `origin`，它与事件仓库属于同一主机、同一仓库，且没有 `GH_REPO` / `GH_HOST` 覆盖时使用；支持 HTTPS、SSH 和 SCP 格式的远端地址。多远端仍交给 gh 选择默认仓库。作者保持仓库所有者语义，描述取事件中的仓库描述。其他环境或事件不可用时仍通过 `gh api` 查询，`-v` 显示查询耗时和失败详情。同一次 Xmake 调用中，各目标复用查询结果，包括失败结果，避免重复等待。

仓库信息及 Git 查询单次超时为 5 秒。Windows 下通过独立协程使用原生阻塞等待，避免 Xmake 协程调度器的超时进程重复注册问题；不修改 Xmake 安装或全局接口。查询期间暂停其他 Xmake 协程，超时和不可用的可选元数据仍保持未设置。构建必需的作者或版权信息仍应显式配置，避免依赖可选查询。

SDK 配置由 `modules/sdk_schema.lua` 校验，头文件选择和 include 修复位于 `modules/sdk_headers.lua`；与模组 schema 共用 `modules/schema.lua` 的 tableshape 基础类型。

只发布服务头文件时，把 `binary` 设为 `false`。这会跳过目标的静态库或导入库，输出目录中已有的 `.lib` 会保留。

```lua
add_rules("@xmake-rules/sdkpacker", {
    patterns = {"**.public.h"},
    binary = false
})
```

`sdkpacker` 默认打包公开头与 `.lib`（`binary = true`），默认不带 DLL/PDB（`artifacts = false`）。开启 `artifacts` 后，共享目标的 DLL 和可用 PDB 复制到 `bin_output`，默认 `@(output)/bin`；`.lib` 仍使用 `lib_output`。两项开关独立，`binary = false, artifacts = true` 可只带头文件和运行产物。

```lua
add_rules("@xmake-rules/sdkpacker", {
    root = "src", output = "build/sdk",
    match = "regex", patterns = {[[\.(public|p)\.h$]]},
    artifacts = true,
    bin_output = "@(output)/bin"
})
```

`modpacker` 新增 `write_manifest`，默认 `true`。关闭后跳过清单生成和仓库元数据查询，并允许打包可执行目标，仍复制产物、可用 PDB 和资源：

```lua
target("LeviNativeGenerate")
    set_kind("binary")
    add_packages("xmake-rules")
    add_rules("@xmake-rules/modpacker", {write_manifest = false})
```

开关不清理已有输出；关闭后不会删除以前生成的清单、DLL 或 PDB。两条规则均支持前述变量与字段引用，布尔选项也接受 `"true"` / `"false"`。

`modpacker` 设置 `rc = true` 后，在 Windows / MinGW 下自动生成并编译版本资源，链接到 DLL 或 EXE，无需维护 `.rc` 文件。默认关闭，其他平台忽略此项。EXE 同时设置 `write_manifest = false`。

`write_manifest` 只控制是否输出 `manifest.json`，不会关闭 RC 的元数据补全。`repository_info`、`git_version`、`git_version_hash` 仍需独立开启；`rc = true` 不会默认启用仓库查询。例如 EXE 自动使用仓库作者、描述和 Git 版本：

```lua
add_rules("@xmake-rules/modpacker", {
    write_manifest = false,
    rc = true,
    repository_info = true,
    git_version = true,
    git_version_hash = true
})
```

```lua
target("MyMod")
    set_kind("shared")
    set_version("1.2.3")
    set_license("MIT")
    add_files("src/*.cpp")
    add_packages("xmake-rules")
    add_rules("@xmake-rules/modpacker", {
        rc = true,
        manifest = {author = "Example", description = "My native mod"}
    })
```

资源复用补全后的 manifest 名称、作者、描述和版本，支持 `repository_info`、`git_version`、`git_version_hash`。版本资源和清单使用同一次元数据查询结果。未提供 manifest 版本时，资源依次回退到目标版本和 `0.0.0`。

许可证依次取 `rc.license`、`set_license()` 和项目根目录的许可证文件，写入 `Comments`，不嵌入协议全文。自动查找 `LICENSE`、`LICENCE`、`COPYING`、`NOTICE` 及其 `.txt` / `.md` / `.rst` 版本，名称忽略大小写；优先读取 `SPDX-License-Identifier`（保留复合表达式），否则匹配本地许可证目录。覆盖 GitHub 默认列表全部 13 种许可证，并支持 [GitHub choosealicense.com 官方模板库](https://github.com/github/choosealicense.com/tree/123b52f40b410e9b0f9b15763373ef263a9c7284/_licenses) 的全部 47 种模板，包括 BSD 各变体、Boost、Eclipse、Unlicense、Creative Commons、CERN、木兰等；结果使用模板元数据中的 SPDX 标识。识别规则位于 `modules/license_catalog.lua`，构建时无需联网或 Python。未知文本不猜测协议名称。版权从这些文件的年份版权行或 `SPDX-FileCopyrightText` 提取，不从作者名拼接；协议模板中的示例声明和 GNU 协议文档自身的版权不作为项目版权。

需要覆盖时，把 `rc` 设为对象；所有字段可选，支持前述 `@(变量)`。字符串字段设置 `false` 会完全省略对应的资源项，设置 `""` 则写入空字符串：

```lua
add_rules("@xmake-rules/modpacker", {
    rc = {
        company_name = "Example",
        file_description = "My native mod",
        copyright = "Copyright (C) 2026 Example",
        comments = "MIT License",
        trademarks = false,
        internal_name = false
    }
})
```

| RC 字段 | 默认值 |
| --- | --- |
| `file_version` | 补全后的 `manifest.version`、`target:version()`、`0.0.0` |
| `product_version` | 同 `file_version` |
| `company_name` | `manifest.author`，否则空字符串 |
| `file_description` | `manifest.description`，否则 manifest 名称 |
| `product_name` | manifest 名称，默认目标名 |
| `internal_name` | 目标产物基础名 |
| `original_filename` | 目标的实际文件名 |
| `copyright` | 默认读取许可证文件的版权声明；`true` 在文件缺失声明时生成 Git 年份范围和作者；字符串覆盖；`false` 省略 |
| `trademarks` | 空字符串 |
| `comments` | 按下述优先级取得的许可证名称，否则空字符串 |
| `license` | `target:license()`，否则从许可证文件识别；`false` 关闭默认的许可证 Comments，显式 `comments` 仍优先 |
| `license_file` | 自动查找许可证文件；可指定相对项目根目录的文件路径，`false` 关闭文件回退 |

`comments = false` 省略 Comments，`copyright = false` 省略版权；二者独立。`license_file = false` 仍保留显式 `license`、`set_license()` 和显式版权。`file_version = false` / `product_version = false` 同时省略对应的字符串和数字版本声明，Windows 的固定版本值为零；产品版本仍可独立设置。

`copyright = true` 优先使用协议文件中的版权声明，没有声明时生成 `Copyright (C) 2020-2026 LeviRuntime`。作者取 `manifest.author`（可通过 `repository_info = true` 补全），年份取当前 HEAD 可达的完整 Git 历史中提交者日期的最小、最大年份，同年只显示一个年份。按日期极值计算，不依赖 Git 日志顺序、当前时间或本机 Git 用户名；同一构建中相同 HEAD 的年份结果复用。缺少作者、无提交或历史为浅克隆时明确报错，可补全 Git 历史或直接配置版权字符串。已有协议版权、显式字符串和 `false` 均不需要查询 Git 年份。

```lua
add_rules("@xmake-rules/modpacker", {
    manifest = { author = "LeviRuntime" },
    rc = { copyright = true },
})
```

资源类型按 DLL / EXE 设置。版本接受语义版本（如 `1.2.3-beta+abc123`）或四段数字版本（如 `1.2.3.4`）；语义版本的数字部分写入 `1,2,3,0`，完整字符串保留，预发布版本标记为 prerelease。每段数字必须在 `0..65535`，Debug 模式设置 debug 标记。已有自定义 `VERSIONINFO` 的目标应保留默认关闭，避免重复资源。

生成文件位于目标的 `autogendir()/rules/modpacker/version.rc`，内容未变时保留时间戳。Git 提交、标签或许可证文件变化会在下一次 Xmake 构建时重新解析并更新；生成的独立 IDE/Ninja 工程需要重新运行 Xmake 以更新这些元数据。

Lua 使用 `.stylua.toml` 中的四空格、120 列及函数/表格间距约定。运行 `python scripts/format_lua.py` 格式化当前新增、修改的 Lua，`python scripts/format_lua.py --check` 检查格式；也可传入文件列表。脚本调用 StyLua，并保留 Xmake 的 `rule` / `target` / `option` / `package` 分组缩进，避免直接格式化 DSL 时丢失层级。优先使用 `--stylua` 指定的程序，其次查找 PATH；都没有时自动从官方 GitHub Release 下载固定的 StyLua v2.7.0，按官方 SHA-256 校验后安装到项目的 `.tools/stylua/<版本>/<平台>/`，后续直接复用。支持 Windows、macOS、Linux 的 x86_64 / ARM64。

`.tools/` 已加入 `.gitignore`，各版本和平台独立存放。下载 ZIP 使用其中的临时目录，安装结束后删除，不占用 `build` 或用户目录。没有待格式化文件时不下载。格式化入口不处理 vendor，也不把 StyLua 作为构建依赖。

`git_version = true` 从最近的版本标签生成版本，如 `v1.2.3` → `1.2.3`，默认不带哈希。额外设置 `git_version_hash = true` 时生成 `1.2.3+短提交哈希`；预发布后缀保留，哈希查询失败时保留标签版本。未找到有效标签时按 `version_fallback`、目标版本、`0.0.0` 回退；启用 `git_version_hash` 时回退版本也追加哈希，已有构建元数据时用 `.` 连接。该开关需配合 `git_version = true`，显式 `manifest.version` 保持原值。

```lua
target("MyMod")
    set_kind("shared")
    add_packages("xmake-rules")
    add_files("src/*.cpp")
    add_headerfiles("include/(**.public.h)")
    add_rules("@xmake-rules/sdkpacker", {
        root = "include", output = "build/sdk",
        mode = "whitelist", match = "glob", patterns = {"**.public.h"}
    })
    add_rules("@xmake-rules/modpacker", {output = "bin/MyMod"})
```

两条规则可单独加载。正则按字节匹配路径，支持 `()`、`(?:...)`、`|`、`[]`、`.`、`^`、`$`、`*`、`+`、`?`、`{n,m}`、`\d`、`\w`、`\s`、十六进制转义及正负前瞻；仅筛选匹配结果，不返回捕获组。反向引用、后顾、内联 flags 等不支持的语法会报错。路径以 `/` 分隔。

规则不需要 Python；启用仓库信息或 Git 版本时沿用 `gh` / Git 元数据查询。

`modpacker` 支持通过 `manifest_order` 指定各层对象的字段顺序。`""` 表示根对象，`.` 表示子对象，`[]` 表示数组元素；未列出的字段按名称排序，数组元素的排列保持不变。默认根对象按清单字段顺序输出，依赖对象优先输出 `name`、`version`。

```lua
add_rules("@xmake-rules/modpacker", {
    manifest = {
        extraInfo = {gitHub = "https://github.com/example/mod", note = "example"},
        dependencies = {{name = "LeviNative", version = ">=1.0.0"}},
        settings = {nested = {enabled = true, label = "example"}}
    },
    manifest_order = {
        [""] = {"entry", "name", "type", "extraInfo", "dependencies"},
        ["extraInfo"] = {"gitHub", "note"},
        ["dependencies[]"] = {"name", "version"},
        ["settings.nested"] = {"label", "enabled"}
    }
})
```

空 table 输出 `{}`；清单中空的依赖列表输出 `[]`。如需为自定义字段显式指定空数组，可使用 Xmake 的 `json.mark_as_array({})`。

规则的配置字符串均支持 `@(变量)`，包括深层 manifest、资源路径及 SDK 筛选配置。该语法由规则解析，Xmake 不会提前展开；打包时只展开字符串值，不修改原配置或对象键。

```lua
add_rules("@xmake-rules/modpacker", {
    output = "bin/@(target:name)/@(target:arch)",
    symbol_output = "@(output)/symbols",
    manifest = {
        name = "@(target:name)",
        version = "@(target:version)",
        description = "@(target:plat)/@(target:arch) @(mode)",
        extraInfo = {build = "@(config:target_type)"}
    },
    assets = {{source = "@(projectdir)/lang", destination = "@(output)/lang"}}
})
```

| 变量 | 值 |
| --- | --- |
| `target:name`、`target:fullname`、`target:basename` | 目标名、含命名空间的目标名、产物基础名 |
| `target:kind`、`target:version`、`target:plat`、`target:arch` | 目标类型、版本、平台、架构 |
| `target:targetfile`、`target:targetdir`、`target:symbolfile`、`target:scriptdir` | 对应目标 API 返回的路径 |
| `target:filename` | 目标产物文件名（如 `MyMod.dll`） |
| `mode`、`target:mode`、`plat`、`arch` | 当前构建配置 |
| `projectdir`、`builddir` | 项目根目录、构建目录 |
| `options:字段路径` | 引用任意配置字段，例如 `options:manifest.name`；数字路径可引用数组元素，例如 `options:assets.1.source` |
| `字段路径` | 配置字段引用的简写，例如 `output`、`include_output`；内置变量名称优先 |
| `package:别名:installdir`、`package:别名:version` | 目标依赖包的安装目录和版本 |
| `package:别名:version.major`、`.minor`、`.patch` | 依赖包版本的主、次、修订号 |
| `dependency:目标名:targetfile` 等 | 继承目标依赖的属性，支持与 `target:` 相同的目标属性 |
| `config:名称` | Xmake 配置项，例如 `config:target_type` |
| `env:名称` | 环境变量，例如 `env:USERNAME` |

未定义、不可用、非标量或循环引用的变量会报错（例如未设置版本时使用 `target:version`）；数值和布尔配置项转换为字符串。所有配置字段按需解析引用，支持多层引用，与字段书写顺序无关；`output` 使用相同机制。路径字段按规则的路径基准转换为绝对路径后可供其他字段引用。SDK 依赖的变量使用依赖目标自己的上下文。字符串是模板，不执行 Lua 表达式。

例如 `prefix = "@(projectdir)/bin"`、`output = "@(prefix)/@(target:name)"`、`symbol_output = "@(output)/symbols"` 可以串联配置；manifest 也可以通过 `@(options:manifest.name)` 引用同层或深层字段。

发布标签必须带 `v` 前缀，例如 `v0.1.0`。Xmake 依赖使用不带前缀的版本号，例如 `0.1.0`。

推送新标签时，`.github/workflows/update-package.yml` 下载该标签的源码包，核对归档中的提交 ID 与当前检出的提交是否一致，再将包模板及源码包的 SHA-256 校验值写入 `LeviRuntime/xmake-repo` 的 `packages/x/xmake-rules/` 并推送。旧版本记录保留，同一版本的校验值不得变更。重复执行无差异时不提交。

仓库需要能访问组织或仓库级 Actions 密钥 `XMAKE_REPO_TOKEN`，并且该令牌需有 `LeviRuntime/xmake-repo` 的 Contents 读写权限。`actions/checkout` 为目标仓库配置 Git 凭据，Python 脚本在该目录执行 `git push`。首次发布时会自动创建包目录。

如需补发已有标签，可在本仓库执行 `gh workflow run update-package.yml --ref v0.1.0`，将版本号替换为目标标签。

模块通过 Xmake `import` 导入后直接使用模块名；名称冲突时用 `alias`。自定义模块使用 `modules.*` 路径，模块自身的内置依赖在模块顶层导入。

`modules/repository.lua` 集中封装仓库查询：`info(projectdir)` 通过 `gh api` 返回所有者 `author` 和 `description`，`version(projectdir, withHash, fallback)` 通过 Git 返回标签版本或回退版本及可选短哈希。查询失败返回 `nil`，规则负责显式字段优先和版本回退；命令超时为 5 秒，GitHub 查询缓存一小时。

`rules/modpacker.lua` 的 `modpacker` 规则使用 `modules/mod_schema.lua` 集中定义打包选项和元数据 schema。校验基于随仓库分发的 [tableshape 2.8.0](https://github.com/leafo/tableshape/tree/v2.8.0)，原版源码和 MIT 许可位于 `modules/vendor/tableshape/`。不需要 LuaRocks、MoonScript 或其他运行环境；Xmake 模块适配层负责加载原版 Lua 库。

```lua
add_rules("@xmake-rules/modpacker", {
    manifest = {
        platform = " SERVER ",      -- 转为 "server"
        passive = "false",          -- 转为 false
        dependencies = {"LeviLamina"} -- 转为 {{name = "LeviLamina"}}
    }
})
```

schema 在变量展开后校验打包选项，并在仓库信息与版本补全后校验最终清单。它会补充缺省 `type = "native"`，为缺省的资源和排序配置提供空表，将空依赖列表标记为 JSON 数组。布尔字符串仅接受忽略大小写及首尾空白的 `true` / `false`；平台名忽略大小写及首尾空白。已有布尔值、合法空字符串和未知扩展字段保留，不修改输入表，不猜测字段拼写，也不将任意数字转换为字符串。

必填字符串、枚举、嵌套依赖、字符串字典及连续数组均由 schema 校验，错误包含字段和数组元素位置。无效配置在复制打包文件前被拒绝。文件存在性、目录链接和资源目标范围等运行时约束仍由规则检查。该 schema 用 Lua 定义，不是 JSON Schema 标准实现。

资源列表可直接引用目标依赖包，并通过 `asset_outputs` 同步到其他资源根目录，无需 `after_load` / `after_build` 回调。例如：

```lua
target("LeviNativeGenerate")
    add_packages("xmake-rules", "llvm-prebuilt")
    add_rules("@xmake-rules/modpacker", {
        write_manifest = false,
        asset_outputs = {"@(target:targetdir)"},
        assets = {
            {source = "@(package:llvm-prebuilt:installdir)/bin/clang++.exe", destination = "clang++.exe"},
            {
                source = "@(package:llvm-prebuilt:installdir)/lib/clang/@(package:llvm-prebuilt:version.major)/include",
                destination = "lib/clang/@(package:llvm-prebuilt:version.major)/include"
            }
        }
    })
```

`asset_outputs` 默认空列表；它只同步 `assets`，不重复复制目标自身的 EXE/DLL/PDB 或清单。各目录保持相对于主 `output` 的相同资源布局。`package:` 中使用目标的包别名，包未接入或属性不可用时会报错。

`metadata` 使用独立的 `levinativegen` 主机工具包。与 prelink 相同，工具包将 `bin` 加入目标包环境的 PATH；规则从该环境查找生成器，无需克隆 LeviNative 或依赖它的构建目标。包内包含匹配的 Clang 和资源头，不需要安装 LLVM SDK。以下版本均须替换为实际发布版本：

```lua
add_repositories("lr-repo https://github.com/LeviRuntime/xmake-repo.git")
add_requires("lr-repo@xmake-rules 0.1.0", {alias = "xmake-rules"})
add_requires("lr-repo@levinativegen 1.0.0", {alias = "levinativegen", system = false})

target("MyPlugin")
    set_kind("shared")
    add_files("src/*.cpp")
    add_headerfiles("include/(**.public.h)")
    add_includedirs("include")
    add_packages("xmake-rules", "levinativegen")
    add_rules("@xmake-rules/sdkpacker", {root = "include", patterns = {"**.public.h"}})
    add_rules("@xmake-rules/metadata")
```

默认 `full = false`，导出 `sdkpacker` 选中的全部自有公开接口，仅生成目标自己的一个 `.bin`。如需复用 LL、MC 或其他基础 SDK，通过 `dependencies` 引用已生成且匹配的归档；不会在插件目录重新生成或复制基础 bin。归档中保留依赖身份，运行时仍需由基础设施提供这些依赖。

未通过基础包提供的、本次用到的系统声明保存在当前目标 bin 内；这不会全量扫描系统 SDK。

`exports` 可以选择同时全量导出的依赖接口，支持 `package:<包别名>` 和 `target:<依赖目标名>`。包扫描安装目录的 include，目标使用自身 sdkpacker 选中的公开头；各自保留独立的 bin 和链接信息，未被插件引用的公开接口也会导出。基础归档仍通过 `dependencies` 引用。

```lua
add_packages("pcre2")
add_rules("@xmake-rules/metadata", {
    exports = {"package:pcre2"}
})
-- 输出 MyPlugin.bin 和 pcre2.bin。
```

基础设施目标显式设置 `full = true`，自动按所有已识别的依赖分包并生成完整闭包；`scans` 和 `owners` 只在此模式可用。LeviNative 采用该模式，扫描 Data、LL API 和 MC；目录只决定声明分包，`libraries` 可列出多个实际提供方，例如 MC 类中的 LL 扩展函数仍位于 Minecraft 包，由 LeviLamina.dll 提供实现。

设置 `separate_dependencies = true` 后，独立依赖 `scans`（包括 `exports` 选中的包/目标头目录）先生成 `<name>.Dependencies` SDK 上下文，目标自己的归档再通过 `--dependency` 复用它。目录按照最具体的 `roots` / `owners` 判断归属，因此依赖目录也可位于项目根目录内。两个上下文共享目标的实际编译参数，分别保存缓存、PCH 和成功记录。修改自有导出头只重新生成本项目，不重新解析、索引或压缩未变化的依赖；本项目失败后，已经成功生成的依赖上下文仍可复用。依赖头、编译配置或生成器二进制变化会使依赖上下文重新生成。同一上下文内相互引用的依赖包仍作为一个整体校验，不能混用不同轮次的语法图。

生成器在依赖准备目录的 `cache/<依赖闭包身份>/` 中复用已恢复的源文件和编译产物，避免每次重新解包。闭包身份变化时使用新的目录；文件缺失、大小或时间戳变化时从归档恢复。不改变 `export` 输出目录的布局。

该选项默认 `false`，保持在一个翻译单元中导出所有接口的语义。启用时，依赖的条件编译配置应放在目标编译宏/参数中，使独立依赖上下文和项目编译保持一致；不依赖自有头在包含第三方头之前临时改变其配置。没有独立依赖扫描目录时，沿用单次生成。依赖上下文归档与其分包会随目标一起发布，部署时保留完整闭包。LeviNative 已显式开启此选项。

```lua
add_rules("@xmake-rules/metadata", {
    dependencies = {"@(projectdir)/sdk/metadata/LeviNative.bin"}
})
```

规则先暂存 SDK，再直接将 bin 写入 `output`。设置其他 `destination` 时，普通模式发布自己及 exports 新生成的包，全量模式发布闭包；不收集无关旧包，也不展开运行时头文件树。缺少基础依赖会明确报错，不会自动切换为全量模式。已由基础归档提供的同名依赖不能重复导出。

| 配置 | 默认值 / 用途 |
| --- | --- |
| `generator` | `LeviNativeGenerate`；也可显式指定路径，例如 `@(dependency:LeviNativeGenerate:targetfile)` |
| `name` | 目标名，归档为 `<name>.bin` |
| `full` | `false`；基础设施显式开启，普通插件只生成自己的 bin |
| `separate_dependencies` | `false`；为独立扫描的依赖建立单独上下文和缓存，修改本项目头不重做依赖 |
| `exports` | 额外导出的依赖接口，例如 `{"package:pcre2", "target:MyLibrary"}`；目标需配置 sdkpacker |
| `output` | `@(projectdir)/bin/@(target:name)/metadata`，最终归档 |
| `workdir` | `@(builddir)/metadata/@(target:name)`，编译数据库、AST、缓存和日志 |
| `destination` | `@(output)`；显式设置其他目录时复制依赖闭包 |
| `source` | 自动选择 C++ 源文件；目标内编译配置不一致时须显式选择 |
| `roots`、`headers` | 默认 SDK 头根目录及全部选中头；没有 sdkpacker 时须显式提供两项 |
| `scans` | 全量模式额外扫描目录，默认空 |
| `owners` | 全量模式的 `{name, root, links, libraries, linkfiles}` 声明归属，默认空 |
| `dependencies` | 已生成的依赖 `.bin` 文件，默认空；复用 PCH 时编译配置须匹配 |
| `flags` | 附加编译参数数组，默认空 |
| `incremental` | `true`，校验输入内容和配置后命中生成缓存 |
| `reproducible` | `true`，未指定 `SOURCE_DATE_EPOCH` 时使用 `0` |

规则的编排在 `rules/metadata.lua`；`compile_context` 负责编译数据库和 include 路径，`metadata_archives` 负责验证并发布闭包。配置使用同一变量展开和 tableshape 校验机制，导出过程不使用 Python。`levinativegen` 不作为打包规则的强制依赖，只需在使用 metadata 的目标上添加。

行首百分比沿用 Xmake 的整体构建进度。`metadata(目标名)` 后的百分比表示当前目标的导出进度，按处理阶段和写入的包数计算。独立依赖阶段显示 `metadata(<name>.Dependencies)`，完成后显示其 `Generated` / `Cache hit`，再执行本项目阶段。窄终端省略进度条，仍逐项显示阶段和包名。归档发布成功后显示目标的 100% 和归档数量，输出与诊断路径相对于项目根目录。生成器完整输出保存在 `workdir/generate.log`，Clang 警告及附注保存在 `workdir/diagnostics.log`；独立依赖阶段的日志与缓存放在 `workdir/dependencies/`。成功时只提示诊断日志位置，失败时显示诊断并终止构建。

Windows 生成器按规范化输出路径使用命名互斥量串行化写入，进程退出后由系统释放，不在输出目录留下锁文件。

### 静态库

`metadata` 会把静态目标、选中包及其链接依赖的静态归档复制到 `destination` 的同级 `lib/<包名>/`。例如导出 PCRE2 后，`metadata/pcre2.bin` 中的 `mStaticLibraries` 记录 `pcre2-8.lib`，对应文件位于 `lib/pcre2/pcre2-8.lib`。生成器按归档成员区分 COFF 导入库。`owners[].linkfiles` 接受实际归档路径，`links` 仍只记录名称，`libraries` 表示运行时 DLL。

命中生成缓存时仍会发布库文件。普通模式不会复制 `dependencies` 指定的基础包及其库。全量模式从这些包实际所在位置复制其静态库。部署时保持 `metadata/` 和 `lib/` 同级，CppJit 和 LeviNode 会通过快照使用它们。
