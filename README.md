# PCL-CE-RegionFree

解除 **PCL CE（Plain Craft Launcher Community Edition）v2.15.1 x64** 在中国大陆环境下
对 Minecraft **安装 / 下载 / 补全 / 整合包安装** 的地区限制。

改动只有 **1 个字节**，方法结构、网络栈、UI、启动逻辑一律不动。

---

## 目标文件

| 项目 | 值 |
|---|---|
| 文件名 | `PCL2_CE_Release_x64.exe` |
| 大小 | 23486024 字节 |
| 官方 SHA-256 | `168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C` |
| 补丁后 SHA-256 | `029A062069B19623DCE1C85ECCBE2A9F12DCD0DA570A7CFAF3C60C6661EE252E` |

官方发布自带 cosign / Sigstore 证明（`*.sigstore.json`）。**打过补丁的副本与官方签名不再对应**，
需要校验来源时请对照官方原件与 release 页的签名包。

## 原理

PCL CE 自 v2.15.1 起加入地区判定（上游 PR #3673），链路是：

```
RegionPolicy.Evaluate(RegionSignals)            // 收集信号 → 输出 RegionAssessment
        └─ RegionClassification { Unknown=0, Other=1, Mainland=2 }
RegionAssessment.IsRestricted => Classification is Mainland or Unknown
RestrictedFeaturePolicy.Check(feature, showHint) / ThrowIfRestricted(...)
        └─ 命中就直接拦：弹「在你所在的国家或地区不可用」并返回 false
```

受影响的 feature 包括 `minecraft-install`、`minecraft-client-download`、
`minecraft-client-save`、`minecraft-repair`、`minecraft-reset`、
`modpack-install`、`online-modpack-install`、`auto-modpack-install`、
`minecraft-loader-install`、`minecraft-launch-missing-files`。

判定信号全部来自本机、且都能被读取到 `CN`（GeoID=45 / `GetUserDefaultGeoName`=`CN` /
`zh-CN` / `China Standard Time`），所以在中国大陆必然命中
`geo-cn` 分支并返回 `Mainland`。

补丁做的事：把 `Evaluate` 里 **`geo-cn` 分支**返回的常量从 `Mainland(2)` 改成 `Other(1)`。
于是分类永远落在 `Other`，`IsRestricted` 恒为 `false`，上面所有 feature 自动放行，
不需要逐个打补丁。

```
文件偏移 20581220:  0x18 (ldc.i4.2 = Mainland)  →  0x17 (ldc.i4.1 = Other)
```

## 使用方法

### 方式一：直接用现成补丁版

从本仓库的 Release 下载 `PCL2_CE_RegionFree_v2.15.1_x64.zip`，解压得到
`PCL2_CE_RegionFree.exe`，双击运行即可。

### 方式二：自己拿官方文件打补丁

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\patch_region.ps1 -In .\PCL2_CE_Release_x64.exe
```

脚本会校验大小、SHA-256、目标字节和 `geo-cn` 分支特征字节，任一不符就拒绝写入；
输出文件默认是 `PCL2_CE_RegionFree.exe`，不会覆盖原件。

## 验证是否生效

打开启动器 →「下载」→ 选择版本 → 点「开始下载」：

- **未生效**：日志出现 `[RegionPolicy] 已阻止功能 minecraft-install，判定原因：geo-cn`，
  并弹出「Minecraft 下载、补全与整合包安装功能在你所在的国家或地区不可用。」
- **已生效**：上述提示消失，直接进入「1.20.1 安装」开始下载资源文件。

实测（补丁版，本机中国大陆环境、无任何系统区域/时区改动）：

```
[20:01:36.907] [Loader] 下载 Forge 主文件 状态改变：Loading
[20:01:36.910] [Download] 开始下载：https://bmclapi2.bangbang93.com/maven/net/minecraftforge/forge/1.20.1-47.4.29/forge-1.20.1-47.4.29-installer.jar
[20:02:25.631] [UI] 弹出提示：1.20.1-Forge_47.4.29 安装成功！
```

原版 1.20.1 + Forge 47.4.29 均安装成功。

## 目录

```
tools/patch_region.ps1    单字节补丁脚本（带完整性校验）
tools/il_probe.ps1        PE / ECMA-335 元数据与 IL 探针，用于定位方法体、偏移
docs/analysis.md          判定链、IL 取证、崩溃原因、换版本后如何重新定位
```

## 已知限制

- **只针对 v2.15.1 x64 这一份文件**。官方发新版本后偏移会变，需按 `docs/analysis.md`
  重新定位；脚本会先用 SHA-256 挡住版本不匹配的文件。
- 补丁版**不会被官方签名覆盖**，可以正常运行；若在启动器内触发自动更新，更新后的文件
  是官方版，地区限制会回来，需要对新版本重新打补丁。
- 只影响客户端本地判定，不涉及账号、皮肤、联机、验证服务器等任何其他功能。

## 回滚

删掉补丁版，用官方 `PCL2_CE_Release_x64.exe` 即可，原件未被修改。

## 说明

本仓库与 PCL-Community / PCL 上游项目无关，仅为对公开构建产物的本地分析与自用补丁记录。
`tools/` 下的脚本以 MIT 授权。