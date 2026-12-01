# 分析记录：PCL CE v2.15.1 地区限制与单字节绕过

目标：`PCL2_CE_Release_x64.exe`
（23486024 B，SHA-256 `168BD8369D5ED4E5478942677562913330EF1D30A5193870AF910BD18198050C`）

## 1. 产物形态

官方发布是 .NET 单个文件包（single-file bundle，未压缩）：
托管程序集以原始 PE 字节内嵌在 exe 里，运行时按 bundle 表项在内存中加载。
`%TEMP%\.net\<AppName>\<hash>\` 只会解出 native 依赖（`dtls_native.dll`、`e_sqlite3.dll`），
**不会**解出 `PCL.Core.dll` / `PCL.Launcher.dll` —— 所以直接改 exe 内嵌副本即可生效。

定位内嵌程序集的办法（`tools/il_probe.ps1` 已实现）：

1. 全文扫描 `MZ` + `BSJB`（metadata root），得到每个内嵌 PE 的起始偏移；
2. 解析 PE 节表，`Offset = RVA - Section.VirtualAddress + Section.PointerToRawData + Base`；
3. 解析 ECMA-335 元数据表（Module / TypeDef / MethodDef / Field / Param），按 TypeDef 名 + MethodDef 名取 RVA。

本次用到的两个基址：

| 程序集 | Base（exe 内偏移） | 用于 |
|---|---|---|
| `PCL.Launcher.dll` | 364544 | `PCL.RestrictedFeaturePolicy` |
| `PCL.Core.dll` | 20291584 | `PCL.Core.App.Region.RegionPolicy` / `RegionAssessment` |

## 2. 判定链

来自上游 PR #3673（`PCL.Core/App/Region/RegionPolicy.cs`）：

```csharp
enum RegionClassification { Unknown, Other, Mainland }

Evaluate(RegionSignals s):
  if (s.GeoNameAvailable && IsChinaGeoName(s.GeoName))                  -> Mainland, "geo-cn"
  if (s.ChinaTimeZone && (s.HasChinaLocale || s.HasChinaPreferredLang)) -> Mainland, "china-time-zone-and-locale"
  if (s.GeoNameAvailable && IsValidCountryCode && !IsChina)             -> Other,    "geo-other"
  if (!s.GeoNameAvailable && s.TimeZoneAvailable && !ChinaTZ && ExplicitOtherLocale) -> Other
  if (全部信号不可用)                                                    -> Unknown,  "signals-unavailable"
  else                                                                  -> Unknown,  "insufficient-signals"

IsRestricted => Classification is Mainland or Unknown
```

信号来源（kernel32 P/Invoke，全为用户级）：

| 信号 | API / 来源 |
|---|---|
| GeoName | `GetUserDefaultGeoName`（回退 `GetUserGeoID(16)` + `GetGeoInfoW(4)`） |
| Locale | `GetUserDefaultLocaleName` |
| PreferredUILanguages | `GetUserPreferredUILanguages(8)` |
| 时区 | `TimeZoneInfo.Local.Id` |

`IsChinaGeoName`：等于 `CN`（忽略大小写）或 `156`；`IsChinaLocale`：等于 `zh-CN` 或以 `-CN` 结尾。

拦截点是 `RestrictedFeaturePolicy.Check(feature, showHint)` / `.ThrowIfRestricted`，
调用点覆盖 `minecraft-install`、`minecraft-client-download`、`minecraft-client-save`、
`minecraft-repair`、`minecraft-reset`、`modpack-install`、`online-modpack-install`、
`auto-modpack-install`、`minecraft-loader-install`、`minecraft-launch-missing-files`。
没有任何配置开关可以关掉它。

本机实测信号：`HKCU\Control Panel\International\Geo\Nation` = 45、
`GetUserDefaultGeoName` = `CN`、Locale = `zh-CN`、`TimeZoneInfo.Local.Id` = `China Standard Time`
→ 必然命中第一条分支，`Reason = "geo-cn"`，`Classification = Mainland`。

## 3. IL 取证

`RegionPolicy::Evaluate` 的方法头（fat）在文件偏移 20581176：

```
13 30 02 00 79 01 00 00 46 03 00 11
flags=0x3013  kind=fat  MoreSects=false  initlocals=true
maxstack=2    codeSize=0x179=377        localSigTok=0x11000346
```

方法体从 20581188 开始。`geo-cn` 分支的位置（偏移 20581214 起）：

```
... 00 06 2c 0c | 18 72 14 fb 00 70 | 73 90 16 00 06 | 2a
        brfalse.s +12  ldc.i4.2  ldstr 0x7000fb14  newobj 0x06001690  ret
```

- `0x18` = `ldc.i4.2` = `Mainland`
- `0x7000fb14` = 字符串 `geo-cn`
- `0x06001690` = `RegionAssessment::.ctor(RegionClassification, string)`（rva 0x48708，21 字节）

`PCL.Launcher` 侧三个开关方法（注意 tiny / fat 的差别，别用"头在 code-12"去套 tiny 方法）：

| 方法 | 头类型 | 头位置 | 方法体 | 大小 | 原始 IL |
|---|---|---|---|---|---|
| `RestrictedFeaturePolicy::get_IsRestricted` | tiny (`0x2e`) | 684709 | 684710 | 11 | `28 c1 08 00 06 6f 08 0b 00 0a 2a` |
| `RestrictedFeaturePolicy::Check` | fat (`0x3013`) | 684724 | 684736 | 83 | `28 c1 08 00 06 0a 06 6f 08 0b 00 0a 2d 02 17 2a ...` |
| `RestrictedFeaturePolicy::ThrowIfRestricted` | tiny (`0x42`) | 684819 | 684820 | 16 | `02 16 28 c3 08 00 06 2c 01 2a 73 88 13 00 06 7a` |

## 4. 补丁

```
文件偏移 20581220:  0x18 -> 0x17      // Mainland(2) -> Other(1)
```

只有这一个字节。结果哈希 `029A062069B19623DCE1C85ECCBE2A9F12DCD0DA570A7CFAF3C60C6661EE252E`。

为什么不去补 `Check` / `get_IsRestricted`：改 `Evaluate` 一个常量就够，
`IsRestricted` 恒 false，所有 feature 一起放行，且下游代码路径完全不变。

## 5. 踩过的坑：整段替换方法体会 `InvalidProgramException`

两次失败的尝试（记录在此避免重复）：

1. 把 `Evaluate` 整个方法体换成本分支里的那 12 字节
   `17 72 7a fb 00 70 73 90 16 00 06 2a` + `nop` 填充（`geo-other` 分支的原样拷贝）：
   `System.InvalidProgramException: Common Language Runtime detected an invalid program.`
   栈顶 `at PCL.Core.App.Region.RegionPolicy.Evaluate(RegionSignals signals)`。
2. 只改 `RestrictedFeaturePolicy::Check` 为 `17 2a`（`ldc.i4.1; ret`）+ nop 填充：
   同样 `InvalidProgramException`，栈顶变成 `at PCL.RestrictedFeaturePolicy.Check(String, Boolean)`。

已排除的干扰项：方法头无异常表（`MoreSects=false`）、`maxstack` 足够、
全文件只有一份该方法的 IL（特征字节全文唯一命中一次）、
托管程序集不从磁盘副本加载、bundle 未压缩。

结论：这份构建产物的方法体在 JIT 侧对"整段重写"敏感（与局部变量签名 / 校验信息相关），
**优先改常量、操作数、分支目标这类单点字节；不要替换整个方法体**。

## 6. 换版本后如何重新定位

新版官方包里偏移会变，按下面步骤重定位（不需要 dnSpy/ildasm）：

1. 拿官方原包，先记下大小与 SHA-256；
2. 用 `tools/il_probe.ps1` 找到 `RegionPolicy` 的 `Evaluate`：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\tools\il_probe.ps1 `
       -Path .\PCL2_CE_Release_x64.exe -Base 20291584 -TypeName RegionPolicy -MethodFilter Evaluate
   ```
   它会打印 `tok` / `rva` / `size` / 第一条 IL 的 `fileOff`；
3. 在 `fileOff` 起 `size` 字节内找 12 字节特征
   `18 72 14 FB 00 70 73 90 16 00 06 2A`（v2.15.1 中全文唯一，位于 20581220）；
   若字符串表里 `geo-cn` 的 token 或 `RegionAssessment::.ctor` 的 MethodDef 变了，特征会变，
   这时按"`ldc.i4.2` 紧跟 `ldstr <geo-cn token>`"的形态重新拼特征；
4. 把该 `0x18` 改成 `0x17`，其余一个字节都不要动；
5. 更新 `tools/patch_region.ps1` 里的 `OFFICIAL_SHA` / `OFFICIAL_SIZE` / `OFFSET` / `EXPECTED_OUT`。

判断是否成功：启动器点「开始下载」，日志不再出现
`[RegionPolicy] 已阻止功能 minecraft-install，判定原因：geo-cn`，并且直接进入安装流程。

## 7. 观测证据（同一台机器、同一路径、只差这一个字节）

| | 未补丁 | 补丁版 |
|---|---|---|
| 点「开始下载」 | `[RegionPolicy] 已阻止功能 minecraft-install，判定原因：geo-cn` + 「Minecraft 下载、补全与整合包安装功能在你所在的国家或地区不可用。」 | 提示消失，直接进入「1.20.1 安装」，从 `resources.download.minecraft.net` / `bmclapi2.bangbang93.com` 成批下载 |
| 原版 1.20.1 | 无法安装 | 安装成功 |
| Forge 47.4.29 | 无法安装 | `1.20.1-Forge_47.4.29 安装成功！` |

## 8. 附：`tools/il_probe.ps1` 参数

| 参数 | 说明 |
|---|---|
| `-Path` | 目标 exe（单文件包或普通 dll 均可） |
| `-Base` | 内嵌程序集的起始偏移（普通 dll 填 0） |
| `-TypeName` | 类型名（可带命名空间，支持后缀匹配） |
| `-MethodFilter` | 只看匹配的方法（精确名或正则） |
| `-Patch -PatchMethod -PatchIlHex` | 把某方法体替换为给定 IL 字节（**本仓库不使用**，见第 5 节） |
| `-OutFile` | 输出文件 |