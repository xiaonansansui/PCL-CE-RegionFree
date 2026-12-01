# PCL CE 地区判定分析（第三方，非官方）

> ## ⚠️ 声明
>
> **本仓库不是 PCL 官方项目，与下列任何一方均无隶属、授权、合作、代理或背书关系：**
> Plain Craft Launcher（PCL）、PCL Community Edition（PCL CE）、PCL-Community 组织、龙腾猫跃、成都瓜皮龙科技有限公司、Mojang Studios、Microsoft、网易。
>
> 本仓库所载内容**不代表上述任何一方的立场**，也不构成对其产品的推荐或替代。
> 仓库名称中的 "PCL" 仅用于指明分析对象，不表示官方来源。

本仓库是一份**技术分析文档 + 一个改字节的脚本**，用于研究 Windows 单文件 .NET 程序的元数据与 IL 布局，
并在**使用者自己合法持有**的 PCL CE v2.15.1 官方副本上，完成一次可核对、可回滚的本地实验。

**本仓库明确不包含：** PCL 的任何二进制文件、修改版可执行文件、源码片段或资源；Minecraft 游戏本体、客户端、资源、账号或任何授权凭据；任何正版验证绕过、授权破解、付费功能解锁能力。

---

## 一、用途与免责

1. **用途限定。** 仅供个人学习、软件逆向工程研究与本地技术验证。不得用于商业用途、转售、付费服务、二次分发，或任何违反所在地法律及软件使用条款的场景。
2. **不鼓励规避。** 上游新增的地区判定是项目的**自主合规选择**，其背景涉及明确的授权与代理关系。本项目不鼓励、不建议、也不协助规避任何服务条款、授权范围或地域许可。是否在本地进行该实验，由使用者自行判断，并自行承担全部后果。
3. **关于游戏本体。** Minecraft 在中国大陆的运营与授权由网易负责，境外由 Mojang / Microsoft 负责。**通过任何第三方工具获取 Minecraft 客户端是否落在你的授权范围内，请自行确认**；本仓库对此不提供意见、不建议、也不作任何保证。
4. **无担保。** 脚本与文档按「现状（AS IS）」提供，不附带任何明示或默示担保，包括但不限于适销性、特定用途适用性与不侵权担保。修改二进制可能导致程序异常、数据丢失、配置损坏、失去官方支持或更新后失效，作者不承担任何责任。
5. **时效性。** 官方发布新版本后，方法体偏移与校验值必然变化，脚本会**主动拒绝执行**。请勿绕过校验强行修改。
6. **不收费。** 本仓库及其全部内容不收取任何费用，不接受以获取本项目内容为条件的赞助、会员门槛或变相收费。
7. **权利通知与下架。** PCL / PCL CE 的著作权归其权利人所有。本仓库仅包含针对公开构建产物的独立分析结论与自写脚本。**若权利人认为本仓库任何内容不妥，请通过 Issue 联系，核实后立即删除相关内容。**

## 二、上游与署名

| 项目 | 地址 |
|---|---|
| Plain Craft Launcher（PCL），作者 龙腾猫跃 | https://github.com/Meloong-Git/PCL |
| PCL Community Edition（PCL CE），PCL-Community 维护 | https://github.com/PCL-Community/PCL-CE |
| **官方发布页（请优先从官方获取）** | https://github.com/PCL-Community/PCL-CE/releases |
| 官方赞助 / 支持作者入口 | 见上述官方仓库 README 内的赞助链接（以官方页面为准） |

PCL 及其名称、标识、代码与资源的著作权归 **成都瓜皮龙科技有限公司 / 龙腾猫跃** 所有。
PCL CE 仓库根目录采用 Apache-2.0 许可，`PCL.Launcher/` 与 `PCL.Launcher.Core/` 使用
《PCL 分发有限许可》（版权页载明权利人为成都瓜皮龙科技有限公司）。

**与上游许可证的关系：**《PCL 分发有限许可》仅授权在「持续不收费」前提下对**原样副本**（未经任何方式改变的副本）进行存储、镜像、备份、上传、下载、向公众提供、传播与再分发，**未授权分发修改后的二进制**。因此本仓库**不分发任何修改版可执行文件**，仅提供定位方法与本地打补丁脚本，改动作完全发生在使用者自己的机器上，且产物不出本机。

## 三、合规边界（自查清单）

| 检查项 | 状态 |
|---|---|
| 仓库内是否包含 PCL 二进制或其修改版 | 否，不提供 |
| 仓库内是否包含 Minecraft 本体 / 资源 | 否，不提供 |
| 是否提供账号、授权、正版验证相关能力 | 否，不涉及 |
| 是否收取费用或设置付费门槛 | 否 |
| 是否明确标注为第三方、不暗示官方来源 | 是，见顶部声明 |
| 是否保留原作者署名与官方链接 | 是，见第二节 |
| 是否以「规避服务条款」为卖点 | 否，仅作二进制结构分析示例 |

## 四、技术摘要

PCL CE 自 v2.15.1 起加入地区判定（上游 PR #3673），调用链为：

```
RegionPolicy.Evaluate(RegionSignals)            // 收集本机信号 → 输出 RegionAssessment
        └─ RegionClassification { Unknown=0, Other=1, Mainland=2 }
RegionAssessment.IsRestricted => Classification is Mainland or Unknown
RestrictedFeaturePolicy.Check(feature, showHint) / ThrowIfRestricted(...)
        └─ 命中则拦截：提示「在你所在的国家或地区不可用」并返回 false
```

受影响的 feature 标识包括 `minecraft-install`、`minecraft-client-download`、`minecraft-client-save`、
`minecraft-repair`、`minecraft-reset`、`modpack-install`、`online-modpack-install`、
`auto-modpack-install`、`minecraft-loader-install`、`minecraft-launch-missing-files`。

判定信号全部取自本机：`GetUserDefaultGeoName` / `GetUserGeoID` / `GetUserDefaultLocaleName` /
`GetUserPreferredUILanguages` / `TimeZoneInfo.Local.Id`。在 `CN` + `zh-CN` + `China Standard Time`
环境下必然命中 `geo-cn` 分支并返回 `Mainland`。

本仓库记录的是该分支在 IL 中的**常量位置**（用于理解编译产物布局）：

```
文件偏移 20581220:  0x18 (ldc.i4.2 = Mainland)  →  0x17 (ldc.i4.1 = Other)
```

目标文件（**请自行从官方获取**）：

| 项目 | 值 |
|---|---|
| 文件名 | `PCL2_CE_Release_x64.exe` |
| 大小 | 23486024 字节 |
| 官方 SHA-256 | `168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C` |
| 官方签名 | Sigstore / cosign bundle（`*.sigstore.json`），请对照官方 Release |

官方原件自带 Sigstore 证明；任何经修改的副本都与该签名不再对应，校验来源时请只对照官方原件。

## 五、使用方法

本仓库**不提供预编译的补丁版可执行文件**。若你在别处获得过类似文件，本仓库不对其内容、安全性或合法性负责。

### 三步走（推荐，给下载者）

**第 1 步：下载官方原件**（必须是自己从官方拿到的，不要用别人传的）

```
https://github.com/PCL-Community/PCL-CE/releases/tag/v2.15.1
文件名：PCL2_CE_Release_x64.exe     大小：23486024 字节
SHA-256：168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C
```

下载后先核对哈希，不一致就不要继续：

```powershell
Get-FileHash .\PCL2_CE_Release_x64.exe -Algorithm SHA256
```

**第 2 步：解压本仓库的工具包，把官方 exe 放进去**

把下载的 `PCL_CE_RegionPatch_v2.15.1_tools.zip` 解压到任意目录（例如 `Desktop\PCL_patch`），
再把上面的 `PCL2_CE_Release_x64.exe` 放进解压出来的目录根部（与 `tools` 文件夹同级）。

**第 3 步：双击 `tools\patch.cmd`**

它会自动找到官方原件、校验、打补丁，成功后打印：

```
[DONE] PCL2_CE_RegionFree.exe created next to the official file.
```

然后在官方 exe 同一个目录里，**双击 `PCL2_CE_RegionFree.exe`** 启动。官方原件不会被改动。

> 找不到了就记一句话：`patch.cmd` 找的是「跟它同目录或上一层目录」里的官方 exe，产物也生成在官方 exe 旁边。

### 场景 B：已经装了启动器，不想再找原件（自动扫描）

包内没有官方 exe 时，`patch.cmd` 不会再直接报错，而是自动扫描本机：

1. **运行中的进程**：抓到正在跑的 PCL，直接取它的路径；
2. **已知目录**：桌面、下载、文档、用户目录、所有固定磁盘（限深），外加 `Program Files`；
3. **逐个校验**：大小 `23486024` + SHA-256 是否等于官方值，只对通过的动手；
4. **复制工具**：把 `tools/`、`docs/`、`README.md`、`LICENSE` 复制到目标目录下的 `PCL_RegionPatch\`；
5. **就地打补丁**：在官方 exe 旁边生成 `PCL2_CE_RegionFree.exe`。

屏幕上是这样：

```
  [OK]   22.4 MiB  v1.0.0+1a7653...  C:\Users\you\Downloads\PCL2_CE_Release_x64.exe
  [no]   22.4 MiB  v1.0.0+1a7653...  C:\Users\you\Desktop\PCL2_CE_RegionFree.exe

  Selected: C:\Users\you\Downloads\PCL2_CE_Release_x64.exe
  Copying tools to: C:\Users\you\Downloads\PCL_RegionPatch
  ...
  Done: C:\Users\you\Downloads\PCL2_CE_RegionFree.exe
```

`[OK]` 是通过校验的官方原件，`[no]` 是别的版本或已经打过补丁的文件（不会被误改）。

即使包内已经放了官方原件，也可以用开关强制走扫描：

```
patch.cmd /scan
```

若目标位置已存在同名产物，会先重命名为 `PCL2_CE_RegionFree.exe.bak` 再写新的。

> 扫描深度默认 3 层，深度不够时可手动指定：
> `powershell -ExecutionPolicy Bypass -File .\tools\autopilot.ps1 -Depth 5`
> 也可以直接指定原件跳过扫描：`... -In D:\Games\PCL\PCL2_CE_Release_x64.exe`

### 手动执行（等价命令）

```powershell
# 在解压目录下执行，-In 指向官方原件
powershell -ExecutionPolicy Bypass -File .\tools\patch_region.ps1 -In .\PCL2_CE_Release_x64.exe
```

脚本会先校验文件大小、SHA-256、目标偏移处字节与 `geo-cn` 分支特征字节，任一不符即拒绝写入并退出；
原件不被覆盖，产物默认输出为同目录另一个文件名。若要确认改动范围：

```powershell
$o=[IO.File]::ReadAllBytes('.\PCL2_CE_Release_x64.exe')
$n=[IO.File]::ReadAllBytes('.\PCL2_CE_RegionFree.exe')
$d = 0..($o.Length-1) | Where-Object { $o[$_] -ne $n[$_] }
"差异字节数: $($d.Count)  位置: $($d -join ',')  原值: $($o[$d[0]])  新值: $($n[$d[0]])"
```

预期输出：差异字节数 1，位置 20581220，原值 24，新值 23。

## 六、验证方法

打开启动器 →「下载」→ 选择版本 → 点「开始下载」，观察日志：

- 原版行为：`[RegionPolicy] 已阻止功能 minecraft-install，判定原因：geo-cn`，并弹出地区提示。
- 修改后（仅本机实验）：上述拦截消失，直接进入下载流程。

本机实验记录（中国大陆环境、未改动任何系统区域/时区设置）：

```
[20:01:36.907] [Loader] 下载 Forge 主文件 状态改变：Loading
[20:01:36.910] [Download] 开始下载：https://bmclapi2.bangbang93.com/maven/net/minecraftforge/forge/1.20.1-47.4.29/forge-1.20.1-47.4.29-installer.jar
[20:02:25.631] [UI] 弹出提示：1.20.1-Forge_47.4.29 安装成功！
```

## 七、目录

```
tools/patch.cmd           双击即用：找官方原件（本地 → 自动扫描）→ 调用 ps1 → 打印结果
tools/autopilot.ps1       自动扫描启动器位置 → 复制工具过去 → 就地打补丁
tools/patch_region.ps1    单字节补丁脚本（带完整性校验，只写副本）
tools/il_probe.ps1        PE / ECMA-335 元数据与 IL 探针，用于定位方法体与偏移
docs/analysis.md          判定链、IL 取证、两次失败方案的成因、换版本后如何重新定位
```

## 八、已知限制

- 仅针对 PCL CE **v2.15.1 x64** 这一份构建。官方更新后偏移与哈希都会变，脚本会拒绝执行；重新定位方法见 `docs/analysis.md` 第 6 节。
- 修改后的副本不会通过官方签名校验。若触发启动器自动更新，更新回来的是官方版，判定会恢复。
- 只涉及客户端本地的一段判定逻辑，不改变网络栈、账号、皮肤、联机与验证服务器相关的任何代码。
- 作者不再随仓库分发任何二进制产物，因此也不对任何人手中已有的二进制副本负责。

## 九、回滚

删除自己生成的副本，继续使用官方原件即可；原件从未被修改。

## 十、许可

| 范围 | 许可 |
|---|---|
| `tools/` 下的自写脚本 | MIT |
| `README.md`、`docs/` 下的文字 | CC BY-SA 4.0 |

本仓库不包含上游代码，故不适用上游许可证的分发条款；对上游作品的任何使用，仍受其原许可证与使用条款约束。
本仓库内容如与上游《PCL 存储库合理使用指南》存在冲突，以上游要求为准，并请通过 Issue 告知以便修正。