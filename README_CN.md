# WorkBuddy Skin(Windows)

一个面向**腾讯 WorkBuddy 桌面端**的独立换肤项目,通过 Chromium DevTools 协议(CDP)在
**运行期**注入一套深色"Aurora"全量主题。不修改 `app.asar`、WorkBuddy 二进制、签名、
API 密钥或任何 Base URL。本项目是 `Codex-Dream-Skin` 的 WorkBuddy 对应版本,与之完全独立。

英文版见 [README.md](README.md)。

## 工作原理

1. 启动 WorkBuddy 时设置环境变量 `WORKBUDDY_REMOTE_DEBUGGING_PORT`。WorkBuddy 主进程读取
   该变量(正则 `\d+`),追加 `remote-debugging-port` 与 `remote-allow-origins:*`,开启一个
   **仅本机回环**的 CDP 端点(`127.0.0.1`)。
2. 一个轻量 Node 注入器(`scripts/injector.mjs`)连接该端点,定位 WorkBuddy 渲染页
   (探针:`file://` / `vscode-file://` + `body.agent-ui-theme` / `html.vscode-light` +
   antd / `#root`),注入:
   - `assets/skins/aurora.css` — 全量样式
   - `assets/renderer-inject.js` — 自愈型注入壳(MutationObserver)
   - `assets/themes/aurora.json` — 颜色的**唯一真相源**
3. `renderer-inject.js` 把 `theme.colors` 的每个键映射为 `--wb-*` CSS 变量,因此**主题 JSON
   而非硬编码调色板**驱动外观。改 `aurora.json` 即可换色,无需动 CSS。
4. watch 守护进程在每次页面重载 / 新窗口时重新注入;若原始浏览器身份消失(单实例锁重启),
   守护进程自动退出而非乱连。

## 安全模型

- **仅回环。** CDP 端点经 `Test-WorkBuddyPortOwner` 校验绑定在 `127.0.0.1`/`::1`;任何公网或
  `0.0.0.0` 绑定都会在注入前被拒绝。
- **端口归属。** 用 `Get-NetTCPConnection` 确认监听进程确实是 WorkBuddy——端口被别的进程占用
  会被拒绝。
- **身份钉定。** 注入器从 `/json/version` 钉定 browser id,拒绝向身份已变的页面注入。
- **操作锁。** 每用户互斥锁,防止两个 install/start/restore/verify 并发冲突。
- **配置字节级安全。** 若选择对齐基础主题,配置会字节级备份(严格 UTF-8 无 BOM;拒绝 UTF-16)、
  原子写入;并发修改会中止写入。
- **失败回滚。** 每个生命周期脚本在失败时回滚(停注入器、移除活体皮肤、重开普通 WorkBuddy)。
- **不改应用。** WorkBuddy 安装目录下任何文件都不被写入。退出 WorkBuddy 即关闭 CDP 端口,不残留。

> `remote-allow-origins:"*"` 是 WorkBuddy 自身的设置(非本项目所加)。由于端点绑定 `127.0.0.1`,
> 仅本机可达,但**请勿在共享/公共/多用户机器上长期开启**。用完执行 `restore.ps1` 或直接退出
> WorkBuddy 即可关闭端口。

## 目录结构

```
workbuddy-skin/
├─ assets/
│  ├─ renderer-inject.js      # 注入壳:主题→--wb-* 变量 + 自愈
│  ├─ skins/aurora.css        # 全量深色主题(消费 --wb-*)
│  └─ themes/
│     ├─ aurora.json          # 调色板:唯一真相源(扁平主题)
│     └─ custom/              # 图片主题(目录):theme.json + 背景图
├─ scripts/
│  ├─ common.ps1              # 锁、端口/进程/CDP 发现、state
│  ├─ config-utf8.ps1         # 安全 UTF-8 配置事务
│  ├─ injector.mjs            # CDP 注入器(watch/once/remove/verify + self-test)
│  ├─ install.ps1             # 校验环境 + 快捷方式(+可选基础主题)
│  ├─ start.ps1               # 启动+注入、state、verify
│  ├─ restore.ps1             # 移除皮肤(--remove)、关 CDP、回滚、重开
│  ├─ verify.ps1              # 校验活体皮肤 + 可选截图
│  ├─ doctor.ps1              # 运行期自检
│  ├─ customize-theme.ps1     # 选图→写主题→热更新(Windows 文件选择框)
│  └─ write-theme.mjs         # Node 助手:复制图片 + 生成 theme.json(零依赖)
├─ tests/run-tests.ps1        # config/state/CDP/生命周期/doctor 回归套件
├─ wb-skin                    # WSL 入口(bash):子命令转发 ps1,自动转路径/UTF-8
├─ docs/
│  ├─ platforms.md            # Windows 说明 + macOS 端口状态
│  └─ qa-inventory.md         # 测试/覆盖清单
├─ REVIEW.md                  # 设计审查 + 已知发现
├─ AGENTS.md                  # 贡献者仓库指南
└─ README.md / README_CN.md   # 英文版 + 本文件(中文)
```

## 快速开始(Windows)

```powershell
cd workbuddy-skin
# 1. 安装:创建桌面 + 开始菜单快捷方式(不改应用)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1

# 2. 带皮肤启动(重启已打开的 WorkBuddy 前先询问)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -PromptRestart

# 3. 校验 / 截图
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -ScreenshotPath ./skin.png

# 4. 还原(移除皮肤 + 关 CDP,再重开普通 WorkBuddy)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/restore.ps1 -PromptRestart

# 5. 运行期自检
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/doctor.ps1

# 6. 回归测试
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-tests.ps1
```

## WSL 使用

项目在 WSL 文件系统里也能直接用:根目录的 `wb-skin`(bash)经 WSL interop 调用 Windows
PowerShell 完成全部操作,自动把 WSL 路径转成 Windows 路径并修正控制台 UTF-8 编码:

```bash
cd /path/to/workbuddy-skin       # 本项目目录(如 /www/wwwroot/WorkBuddy-Skin)
./wb-skin install                # 安装(校验环境 + 创建快捷方式)
./wb-skin start -PromptRestart   # 带皮肤启动 WorkBuddy
./wb-skin shot                   # 校验 + 截图(截图写回 WSL 侧 ./skin.png)
./wb-skin restore -PromptRestart # 还原皮肤并关闭 CDP 端口
./wb-skin doctor                 # 运行期自检
./wb-skin test                   # 回归测试

# 图片主题:-Image 直接接 WSL 路径;不传 -Image 则弹出 Windows 文件选择框
./wb-skin customize -Image ~/Pictures/wp.jpg -Name "星空" -PromptRestart
```

- 前提:WSL interop 开启(默认开启,`powershell.exe` 在 PATH 中即可)。
- WorkBuddy 安装目录自动发现(含 `D:\WorkBuddy`);其余参数与 ps1 一致,直接透传。
- 状态与日志仍在 Windows 侧 `%LOCALAPPDATA%\WorkBuddySkin\`。

### 端口

默认 CDP 端口 `9341`。任意脚本可用 `-Port <n>`(1024–65535)覆盖。已保存端口会记入 state,
重跑时沿用同一端口,除非显式传 `-Port`。若默认端口被未校验的监听者占用,`start.ps1` 会自动
选取下一个空闲回环端口。

### 基础主题对齐(可选)

WorkBuddy 换肤纯靠运行期 CSS 注入,**无需改配置**。若想把**基础**外观也钉为深色,给 install 传
`-AlignBaseTheme`:仅当你的 settings 已含 `appearance.theme` 键时才写入,并先备份。还原时用
`-RestoreBaseTheme` / `-RecoverConfigBackup` 恢复。

## 图片主题

Aurora 皮肤可以像原 Codex Dream Skin 一样使用背景图。两处协同:

- `assets/renderer-inject.js` 把主题里的 `image` 字段(`file://` URL)显示为一张全屏
  `<img>`(z-index 0、`filter` 压暗)——WorkBuddy 渲染器不绘制 CSS 背景中的 file: URL,
  但能正常加载 `<img>`;图片主题下外壳容器半透明,卡片/输入框保持实色,文字始终可读。
- 带图片的主题以**目录**形式存在:`assets/themes/<名字>/` 下放 `theme.json` + 图片文件。
  纯颜色主题仍是单个 `assets/themes/<名字>.json`(扁平);注入器两种布局都能解析。

### 配置图片主题(Windows 图形选图)

```powershell
# 弹出文件选择框,写好主题后再热更新应用
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -PromptRestart
```

也可全部用参数传入(不弹框):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 `
  -Image "C:\Pictures\wallpaper.jpg" -Name "星空" -Accent "#5b8cff" -PromptRestart
```

`customize-theme.ps1` 会调用 `write-theme.mjs`(把图片复制到 Windows 本地目录
`%LOCALAPPDATA%\WorkBuddySkin\art\<主题>\`、`theme.json` 记录绝对路径——项目在 WSL/UNC 路径下
时渲染器拒绝带主机名的 file:// URL),再重跑 `start.ps1 -Theme custom`,把运行中的皮肤热切换为
新背景。传 `-NoApply` 可只生成主题不应用;传 `-Theme <名字>` 可写到一个具名主题目录而非 `custom`。

### 手动配置图片主题

1. 放一张 JPG/PNG/WebP(<= 12 MB,建议宽 >= 1600px)到 `assets/themes/custom/`。
2. 编辑 `assets/themes/custom/theme.json`,设 `"image": "<文件名>"`(可同时微调 `colors.*` 主色)。
3. 启动:`powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme custom`。

> macOS 版 Codex 用的是同一套 `image` 机制。本移植早期把图片作为 data-URL 内嵌进注入负载,
> 但 Chromium 会丢弃超过 ~2–3 MB 的内联自定义属性;后改为 `file://` URL,又因 WorkBuddy
> 渲染器不绘制 CSS 背景中的 file: URL,最终落地为全屏 `<img>`。文件大小上限仍为 12 MB。

## 换色 / 新增主题

颜色定义在 `assets/themes/aurora.json` 的 `colors` 下。每个键变成一个 `--wb-*` CSS 变量,由
`aurora.css` 消费(如 `colors.accent` → `--wb-accent`)。新增第二个**颜色**主题:放入
`assets/themes/<名字>.json` + `assets/skins/<名字>.css`,用 `-Theme <名字> -Skin <名字>` 启动。
**图片**主题则用目录形式(`assets/themes/<名字>/theme.json` + 图片),见上文。`aurora.css` 中的
回退调色板仅在主题 JSON 加载失败时生效。

## 环境要求

- Windows 10/11
- Node.js 22+(自动从 PATH 发现,否则用 `%USERPROFILE%\.workbuddy\binaries\node\versions` 下的托管运行时)
- 已安装 WorkBuddy 桌面端(自动发现;可用 `-WorkBuddyPath` 指定)

## 常见问题

- **start.ps1 提示 WorkBuddy 已开但无 CDP 端点** —— WorkBuddy 单实例锁使调试端口仅在启动时读取。
  允许重启(`-PromptRestart` 或 `-RestartExisting`),或先手动关闭 WorkBuddy。
- **doctor.ps1 全绿但皮肤没出现** —— doctor 检查的是环境,不是活体注入。先跑 `start.ps1` 实际注入,
  再 `verify.ps1`。
- **重载后皮肤消失** —— watch 守护进程应自动重注入。若没有,查看
  `%LOCALAPPDATA%\WorkBuddySkin\injector-error.log` 并用 `start.ps1` 重启。
- **还原后残留旧 state** —— `restore.ps1` 对过期 state 是归档(从不删除)到
  `%LOCALAPPDATA%\WorkBuddySkin\` 下,可手动检查或删除。

## macOS

暂未实现。见 `docs/platforms.md` 了解移植计划。资源 payload(`aurora.css`、
`renderer-inject.js`、`aurora.json`、`injector.mjs`)跨平台无关,只差一个设置相同环境变量并
运行注入器的薄启动器。

## 状态

Windows 生命周期已完成,与 Codex 参考项目对齐(部分超出):install / start / restore / verify /
doctor / tests,含端口归属校验、操作锁、state 持久化、失败回滚。设计审查见 `REVIEW.md`,覆盖矩阵
见 `docs/qa-inventory.md`。macOS 是当前主要缺口。
