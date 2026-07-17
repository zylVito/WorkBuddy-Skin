# workbuddy-skin 审查报告

> 审查对象:`workbuddy-skin/`(面向 WorkBuddy 桌面端的独立换肤项目)
> 参照基线:本项目 `windows/`(Codex-Dream-Skin)+ `poc-workbuddy-skin/`(POC)
> 审查日期:2026-07-16
> 方法:逐文件通读 + 与参考实现交叉比对 + PowerShell/Node 实测验证

## 0. 一句话结论

`workbuddy-skin/` 在架构与安全模型上**已基本对齐参考项目**,甚至超出参考
(新增 `doctor.ps1`、多主题骨架、`qa-inventory.md`),POC 阶段 REVIEW.md 指出的
6 个问题中 5 个已真正解决。但存在 **2 个已实测确认的高严重度 bug**(doctor 假性通过、
restore 的 `--remove` 静默失效),以及若干代码质量与生产化打磨点。修掉这两个 bug 后,
即可作为可用版本。

---

## 1. 已确认的 Bug(实测验证,必须修)

### BUG-1 [HIGH] doctor.ps1 作用域陷阱:`Add-Check` 永远不累加

- **位置**:`scripts/doctor.ps1` 第 10–15 行(函数)、第 95–100 行(消费)
- **现象**:doctor 运行后输出**没有任何 `[PASS]/[FAIL]` 检查行**,直接打印
  "Doctor found no problems." 并 `exit 0`,即使 Node/WorkBuddy 缺失也是如此。
- **根因**:PowerShell 中 `$checks += X`(等价 `$checks = $checks + X`)在函数内会
  写入**函数局部作用域**,脚本作用域的 `$checks` 不变。`Add-Check` 没有 `$script:` 前缀。
- **实测证据**:
  ```
  无 $script: 前缀 → $checks.Count = 0   (检查全部丢失)
  有 $script: 前缀 → $checks.Count = 2   (正常累加)
  doctor 实跑输出:仅 "Doctor found no problems." + exit 0,检查行全空
  ```
- **影响**:doctor 是唯一的运行期自检工具,假性"全绿"会误导用户认为环境健康。
- **修复**:函数内及消费处统一用 `$script:checks`:
  ```powershell
  function Add-Check {
    param([string]$Name,[bool]$Ok,[string]$Detail)
    $script:checks += [pscustomobject]@{ Name=$Name; Ok=$Ok; Detail=$Detail }
  }
  # 消费处:foreach ($c in $script:checks) ...
  ```

### BUG-2 [HIGH] restore.ps1 `-ArgumentList` 误用:`--remove` 静默失效

- **位置**:`scripts/restore.ps1` 第 83 行
- **现象**:`& $node.Path $InjectorRef -ArgumentList @('--remove', ...)` 把 `-ArgumentList`
  当作**字面字符串**传给了 node.exe,injector.mjs 的 `parseArgs` 命中未知参数抛错退出。
  `*> $null` 吞掉错误,`$LASTEXITCODE -ne 0` 仅打印一条 warning,随后 `Stop-WorkBuddy`
  强杀进程——皮肤靠"进程死亡"清除,而非优雅 `--remove`。
- **根因**:`-ArgumentList` 是 `Start-Process` 的参数,不是 `&` 调用运算符的参数。
  `&` 会把 `-ArgumentList` 作为普通 argv 传给原生命令。
- **实测证据**(mock node 脚本打印 argv):
  ```
  restore 风格 argv: ["...injector.mjs","-ArgumentList","--remove","--port","9341",...]
  正确风格 argv:     ["...injector.mjs","--remove","--port","9341",...]
  ```
  即 injector 收到的第一个参数是 `-ArgumentList` → `Unknown argument: -ArgumentList`。
- **影响**:优雅移除皮肤(关闭 CDP 前先 `--remove` 清理 DOM)形同虚设;与同项目
  `start.ps1`(直接传参)/`verify.ps1`(splatting)写法不一致。最终结果因进程被杀而"看起来正常",
  但这是**静默降级**,非预期路径。参考项目 `restore-dream-skin.ps1` 根本不调 `--remove`
  (直接杀进程),此处是 workbuddy-skin 新增的增强,但语法写错。
- **修复**(任选其一):
  ```powershell
  # 方式 A:splatting(与 verify.ps1 一致)
  $rmArgs = @($InjectorRef,'--remove','--port',"$Port",'--browser-id',$cdpIdentity.BrowserId,'--timeout-ms','5000')
  & $node.Path @rmArgs *> $null
  # 方式 B:直接传参(与 start.ps1 一致)
  & $node.Path $InjectorRef --remove --port $Port --browser-id $cdpIdentity.BrowserId --timeout-ms 5000 *> $null
  ```

---

## 2. 代码质量 / 正确性问题(低严重度,建议修)

### 3 [LOW] renderer-inject.js 死参数 `version`
- **位置**:`assets/renderer-inject.js` 第 12、18 行
- IIFE 签名是 `(cssText, themeConfig, version) =>`,但第 18 行 `const VERSION = __WB_SKIN_VERSION_JSON__;`
  **忽略** `version` 形参,再次引用占位符。两者替换后值相同,功能无碍,但 `version` 形参是死代码,
  且与"接收参数"的意图自相矛盾。参考实现用的是 2 参数版,此为适配时引入。
- **修复**:`const VERSION = version;`

### 4 [LOW] injector.mjs `connectWbTargets` 隐式全局耦合
- **位置**:`scripts/injector.mjs` 第 274–279 行
- `connectWbTargets(port, timeoutMs)` 函数体内引用了模块级全局 `options.browserId`,
  而非通过形参传入。当前能工作(`options` 在模块加载时已解析),但签名与实现不符,脆弱。
  沿袭自 POC。
- **修复**:增加 `browserId` 形参,或显式传 `options`。

---

## 3. 与 Codex 参考项目的功能对等性

| 能力 | 参考 `windows/` | `workbuddy-skin/` | 状态 |
|---|---|---|---|
| CDP 注入(watch/once/verify/remove + 自愈) | ✓ | ✓ | 对齐 |
| loopback 校验 + browser-id 钉定 | ✓ | ✓ | 对齐 |
| 端口归属校验(监听进程==目标 exe) | ✓ | ✓ `Test-WorkBuddyPortOwner` | 对齐(解决 POC §2.2) |
| 互斥操作锁 + state.json + 旧 injector 回收 | ✓ | ✓ | 对齐(解决 POC §2.3) |
| 安装发现 / node 发现(无硬编码路径) | ✓ | ✓ | 对齐(解决 POC §2.5) |
| install(校验+快捷方式+可选 base theme) | ✓ | ✓ | 对齐 |
| restore(移除+关 CDP+回滚+重开) | ✓ | ✓(但 `--remove` 有 BUG-2) | 需修 |
| verify(+截图) | ✓ | ✓ | 对齐 |
| doctor 运行期自检 | (仅 macOS 侧有) | ✓(但有 BUG-1) | 需修 |
| config-utf8 严格 UTF-8/原子/备份 | ✓ | ✓ | 对齐 |
| 回归测试套件 | ✓ | ✓(且更全) | 对齐(解决 POC §2.6) |
| 多主题骨架(skins/+themes/) | 单主题 | ✓ | **超出参考** |
| docs(platforms/qa-inventory) | 部分 | ✓ | **超出参考** |
| 主题 JSON 真正驱动 CSS 变量 | N/A | ✓ | **解决 POC §2.1** |
| macOS 实现 | ✓(`macos/` 46 文件) | ✗(已文档化为 planned) | **缺口** |
| CHANGELOG / VERSION 发版管理 | ✓ | ✗ | 小缺口 |
| SKILL.md | ✓ | ✗ | 小缺口 |

**结论**:Windows 端功能已**对齐甚至超出**参考;macOS 端是明确的文档化缺口(POC REVIEW §3 已提)。

---

## 4. POC REVIEW.md 各问题的闭环情况

| POC REVIEW 条目 | workbuddy-skin 处置 |
|---|---|
| §2.1 主题 JSON 双调色板矛盾 | ✅ 已解决:aurora.json 的 key(bg/surface/accent...)与 CSS `--wb-*` 变量名 1:1 对齐,`applyTheme` 注入为内联变量(优先级高于 CSS 回退块),CSS 仅 `var(--wb-*)` 消费 |
| §2.2 端口归属校验 | ✅ 已解决:`Test-WorkBuddyPortOwner` 用 `Get-NetTCPConnection`+进程路径比对,拒绝 0.0.0.0/:: |
| §2.3 多 watch 守护进程 | ✅ 已解决:互斥锁 + `state.json` + `Stop-WorkBuddyRecordedInjector` |
| §2.4 watch 对 browser-id 强比对 | ⚠️ 沿用:`runWatch` 仍每轮 `listAppTargets(options.port, options.browserId)`,身份变化抛 `CdpIdentityMismatchError` 后退出而非重新锚定。对调试可接受,常驻守护在 WorkBuddy 自动重启后需手动重跑 start |
| §2.5 硬编码路径 | ✅ 已解决:`Get-WorkBuddyInstall`/`Get-WorkBuddyNodeRuntime` 自动发现 |
| §2.6 自测覆盖薄 | ✅ 已解决:self-test 增补 `bad%20id`/query 用例,check-payload 验证占位符 |

---

## 5. 优化建议(生产化打磨)

1. **CSS 子串选择器收敛**(继承自 POC,REVIEW §4 已提):`[class*="card"]`/`[class*="tag"]`/
   `[class*="message"]`/`[class*="row"]`/`[class*="sidebar"]`/`[class*="header"]` 等高频子串 +
   `!important` 可能误伤 toast/表格行/第三方卡片。生产化前需真实界面"浅色元素=0"复扫 + 必要时加负向排除。
2. **CSS 回退调色板与 theme.json 同步**:aurora.css 第 18–34 行硬编码了与 aurora.json 相同的值,
   改 JSON 后回退块会过时。加交叉引用注释,或构建时从 JSON 生成回退块。
3. **`detectShellMode()` + `data-wb-shell` 当前为死逻辑**:单深色皮肤不分叉,保留以备将来浅/深双主题即可。
4. **`appearance.theme` key 是猜测**:`install.ps1` 写 `appearance.theme`,测试用 `desktop.appearanceTheme`,
   两者不一致且很可能都不存在于 WorkBuddy 真实 settings.json。`-AlignBaseTheme` 实际是安全跳过的空操作——
   文档已较诚实,但测试未覆盖真实 installer key 路径。
5. **start.ps1 的 verify 调用未带 `--theme/--skin`**:verify 只校验结构存在(installed/version/
   stylePresent/chromePresent),不校验主题是否正确应用。作为结构门可接受。
6. **测试缺生命周期脚本静态检查**:run-tests.ps1 覆盖 config/state/CDP/injector,但不解析检查
   doctor/restore/start,所以 BUG-1/BUG-2 漏网。建议加 `[scriptblock]::Create((Get-Content -Raw $ps1))`
   对每个 .ps1 做语法解析,并对 doctor 做一次"至少输出 N 条检查"的断言。
7. **补 CHANGELOG/VERSION**:参考项目用 `VERSION`+`CHANGELOG.md` 管理发版;workbuddy-skin 的
   `SKIN_VERSION="1.0.0"` 只在 injector.mjs 里,建议外置 VERSION 文件 + CHANGELOG。
8. **macOS 端**:payload(aurora.css/renderer-inject.js/aurora.json/injector.mjs)跨平台无关,只差
   `macos/*.sh` 启动器 + `common.sh`(lsof 端口归属 + launchctl 锁 + state)。已文档化,可后续补齐。

---

## 6. 已做对的部分(值得肯定)

- **主题系统真正落地**:JSON 是单一真相源,`applyTheme` 把 `colors[key]`→`--wb-{key}` 内联注入,
  覆盖 CSS 回退块;`cleanup` 同步移除。POC §2.1 的"双调色板打架"彻底解决。
- **安全模型完整**:loopback-only + 身份钉定 + 端口归属 + 互斥锁 + 失败回滚,与参考逐项对齐。
- **可移植**:无硬编码用户/安装路径,managed node 回退逻辑正确。
- **测试套件扎实**:config 事务/编码硬化/并发修改/CDP 校验/参数引用/state 安全/注入器自测,且
  self-test 覆盖比参考更全(`bad%20id`/query 用例)。
- **文档诚实**:platforms.md/qa-inventory.md 明确标注 macOS 缺口与已知限制。
- **多主题骨架**:skins/+themes/ 分离,为后续扩展留好结构。

---

## 7. 建议下一步

1. **立即修 BUG-1、BUG-2**(doctor 作用域 + restore `-ArgumentList`)——均为单行级修复,修完即重跑测试。
2. **给 tests 增加生命周期脚本静态解析 + doctor 输出行数断言**,防止同类回归。
3. (可选)修低严重度的 #3、#4。
4. (后续)macOS 端落地 + CHANGELOG/VERSION,达到与参考项目完全对等。

---

## 8. 首次实跑发现的 bug(2026-07-16,已全部修复)

BUG-1/BUG-2 及 #3/#4 修复后,用户首次实跑 `install.ps1` + `start.ps1` 又暴露 3 个此前静态审查未发现的 bug:

### BUG-3 [HIGH] payload SyntaxError → 皮肤从未注入
- **位置**:`assets/renderer-inject.js` 头部注释(第 7–10 行)
- **现象**:`start.ps1` 的 verify 返回 `installed:false / stylePresent:false`;injector-error.log 报
  `Renderer evaluation failed: SyntaxError: Invalid or unexpected token`。
- **根因**:注释里写出了占位符**字面量** `__WB_SKIN_CSS_JSON__` / `__WB_SKIN_THEME_JSON__` /
  `__WB_SKIN_VERSION_JSON__`。`injector.mjs` 的 `replaceAll` 把 CSS 注入了注释,而 CSS 含大量 `*/`,
  提前闭合了 renderer-inject.js 的头部注释,后续 CSS 变成裸代码 → SyntaxError。POC 版注释特意只写
  "Three placeholders (CSS/THEME/VERSION)"没写字面量,workbuddy-skin 版"好心"写出字面量反而踩中。
  payload 体积异常(29979 → 修复后 19152,差值正是被重复注入注释的 CSS)。
- **修复**:注释改用描述性文字,不写出任何占位符字面量(只保留文件末尾 IIFE 调用处的真占位符)。
- **加固**:`--check-payload` 现在用 `new Function(payload)` **编译**组装后的 payload,此类"模板坏掉"
  会在 check-payload / doctor / 测试阶段立即失败,不再等到运行期。

### BUG-4 [MED] install.ps1 Desktop 路径解析到不可写位置
- **位置**:`scripts/install.ps1`(原用 `[Environment]::GetFolderPath('Desktop')`)
- **现象**:`无法保存快捷方式"C:\Users\Desktop\WorkBuddy Skin.lnk" UnauthorizedAccessException`。
- **根因**:本机 `GetFolderPath('Desktop')` 返回 `C:\Users\Desktop`(用户名缺失,特殊文件夹被重定向到
  用户配置目录之外,写入需管理员),而 `USERPROFILE=C:\Users\zyl` 正常。
- **修复**:新增 `Get-WorkBuddyShortcutDesktop`,优先用 `GetFolderPath('Desktop')`,但若不在 USERPROFILE 下
  则回退 `Join-Path $env:USERPROFILE 'Desktop'`;快捷方式保存改为逐个 try/catch 容错(单个失败只 warning,
  不中断 install)。实跑确认 3 个快捷方式均创建成功。

### BUG-5 [MED] start/restore 回滚重开 WorkBuddy 泄漏 CDP 环境变量
- **位置**:`scripts/start.ps1`(3 处回滚)、`scripts/restore.ps1`(2 处重开)
- **现象**:start.ps1 verify 失败回滚重开 WorkBuddy 时,新实例报
  `bind() returned an error ... Cannot start http server for devtools`——因为回滚用的是
  `Start-Process -FilePath $workbuddy.Executable`,继承了 `start.ps1` 第 63 行设置的
  `$env:WORKBUDDY_REMOTE_DEBUGGING_PORT`,导致"普通"重开仍抢绑 9341,而旧实例可能还没释放端口。
- **修复**:新增 `Start-WorkBuddyWithoutCdp` helper(先 `Remove-Item Env:WORKBUDDY_REMOTE_DEBUGGING_PORT`
  再 `Start-Process`),所有回滚/重开站点改用此 helper。

> 修复后 `run-tests.ps1`(含新增的 check-payload 编译 + 生命周期解析 + doctor 累加)全 PASS;
> `install.ps1` 实跑创建快捷方式成功;payload `node --check` 通过。用户需关闭当前 WorkBuddy 后重跑
> `start.ps1 -PromptRestart` 完成活体验证(state.json 已清理)。

