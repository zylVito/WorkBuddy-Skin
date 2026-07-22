# WorkBuddy Skin(Windows)

一个面向**腾讯 WorkBuddy 桌面端**的独立换肤项目,通过 Chromium DevTools 协议(CDP)在
**运行期**注入**预设皮肤**(浅色磨砂 milky / 深色质感 noir / 粉彩 muse,及深色备用 aurora)。
不修改 `app.asar`、WorkBuddy 二进制、签名、API 密钥或任何 Base URL。本项目是
`Codex-Dream-Skin` 的 WorkBuddy 对应版本,与之完全独立。

产品是**预设**:每个预设把配色、玻璃壳、背景图滤镜、贴纸装饰整体设计好,用户只选预设、
换图片——纯换色没有意义,WorkBuddy 自带的深/浅色模式已经做得很好了。

英文版见 [README.md](README.md)。

## 工作原理

1. 启动 WorkBuddy 时设置环境变量 `WORKBUDDY_REMOTE_DEBUGGING_PORT`。WorkBuddy 主进程读取
   该变量(正则 `\d+`),追加 `remote-debugging-port` 与 `remote-allow-origins:*`,开启一个
   **仅本机回环**的 CDP 端点(`127.0.0.1`)。
2. 一个轻量 Node 注入器(`scripts/injector.mjs`)连接该端点,定位 WorkBuddy 渲染页
   (探针:`file://` / `vscode-file://` + `body.agent-ui-theme` / `html.vscode-light` +
   antd / `#root`),注入:
   - `assets/skins/aurora.css` — 模式无关的主题引擎(深色/浅色/玻璃同一套规则)
   - `assets/renderer-inject.js` — 自愈型注入壳(MutationObserver)
   - `assets/themes/<预设>/` — 配色与 art 处理的**唯一真相源**
3. `renderer-inject.js` 把 `theme.colors` 的每个键映射为 `--wb-*` CSS 变量,`art` 对象
   (filter/position/glassBlur)映射为背景图滤镜/构图与玻璃壳模糊,因此**主题 JSON 而非
   硬编码调色板**驱动外观。换肤 = 选预设,无需动 CSS。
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
│  ├─ skins/aurora.css        # 模式无关主题引擎(消费 --wb-*)
│  └─ themes/
│     ├─ aurora.json          # 深色备用主题(扁平)
│     ├─ milky/               # 预设:浅色磨砂(适合明亮图片)
│     ├─ noir/                # 预设:深色质感(适合暗色图片)
│     ├─ muse/                # 预设:粉彩 + 贴纸装饰
│     └─ custom/              # customize 生成的用户主题(目录)
├─ scripts/
│  ├─ common.ps1              # 锁、端口/进程/CDP 发现、state
│  ├─ config-utf8.ps1         # 安全 UTF-8 配置事务
│  ├─ injector.mjs            # CDP 注入器(watch/once/remove/verify + self-test)
│  ├─ install.ps1             # 校验环境 + 快捷方式(+可选基础主题)
│  ├─ start.ps1               # 启动+注入、state、verify
│  ├─ restore.ps1             # 移除皮肤(--remove)、关 CDP、回滚、重开
│  ├─ verify.ps1              # 校验活体皮肤 + 可选截图
│  ├─ doctor.ps1              # 运行期自检
│  ├─ customize-theme.ps1     # 选预设+选图→克隆换图→热更新(Windows 文件选择框)
│  └─ write-theme.mjs         # Node 助手:复制图片 + 克隆预设生成 theme.json(零依赖)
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

# 2. 带皮肤启动(默认 aurora;可用 -Theme milky/noir/muse 选预设;重启已打开的 WorkBuddy 前先询问)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme milky -PromptRestart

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
./wb-skin start -Theme milky -PromptRestart   # 带预设皮肤启动 WorkBuddy
./wb-skin shot                   # 校验 + 截图(截图写回 WSL 侧 ./skin.png)
./wb-skin restore -PromptRestart # 还原皮肤并关闭 CDP 端口
./wb-skin doctor                 # 运行期自检
./wb-skin test                   # 回归测试

# 图片主题:基于预设克隆换图;-Image 直接接 WSL 路径;不传 -Image 则弹出 Windows 文件选择框
./wb-skin customize -Preset milky -Image ~/Pictures/wp.jpg -PromptRestart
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

## 预设皮肤

每个预设把配色、玻璃壳透明度、背景图滤镜、贴纸装饰**整体设计好**,开箱即用(各预设自带
抽象 SVG 默认背景图):

- `milky` **浅色磨砂**:半透明白玻璃壳 + 磨砂模糊,适合明亮照片/浅色插画。
- `noir` **深色质感**:深色玻璃壳 + 金色点缀,适合暗色照片。
- `muse` **粉彩律动**:粉彩配色 + 星星/爱心贴纸(装饰层演示)。
- `aurora` **深色纯色**:无图备用主题(默认)。

```powershell
# 用某个预设启动
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme milky -PromptRestart
```

图片主题的机制:`assets/renderer-inject.js` 把主题里的 `image` 字段(`file://` URL)显示为
一张全屏 `<img>`(z-index 0、滤镜由主题 `art.filter` 决定)——WorkBuddy 渲染器不绘制 CSS
背景中的 file: URL,但能正常加载 `<img>`;图片主题下外壳容器变为半透明玻璃(透明度/模糊
由主题决定),卡片/输入框保持实色,文字始终可读。

### 换图(customize)

```powershell
# 弹出文件选择框,基于 milky 克隆换图后热更新
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -Preset milky -PromptRestart
```

也可全部用参数传入(不弹框):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 `
  -Preset noir -Image "C:\Pictures\wallpaper.jpg" -PromptRestart
```

`customize-theme.ps1` 会调用 `write-theme.mjs --preset`:**克隆**预设的 `theme.json`(配色与
art 处理整体继承),只替换图片;`-Accent*` 为可选的主色覆盖,`-Name`/`-Tagline`/`-Quote` 可改
主题文案。图片复制到 Windows 本地目录 `%LOCALAPPDATA%\WorkBuddySkin\art\<主题>\`、`theme.json`
记录绝对路径——项目在 WSL/UNC 路径下时渲染器拒绝带主机名的 file:// URL。随后重跑
`start.ps1 -Theme custom` 热切换。传 `-NoApply` 可只生成主题不应用;传 `-Theme <名字>` 可写到
一个具名主题目录而非 `custom`。

### 手动配置图片主题

1. 复制一个预设目录(如 `assets/themes/milky/`)为 `assets/themes/<名字>/`。
2. 放一张 JPG/PNG/WebP(<= 12 MB,建议宽 >= 1600px)进去,编辑 `theme.json` 的 `"image"`
   指向它(可微调 `art.filter`/`art.position`/`art.glassBlur`)。
3. 启动:`powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme <名字>`。

> macOS 版 Codex 用的是同一套 `image` 机制。本移植早期把图片作为 data-URL 内嵌进注入负载,
> 但 Chromium 会丢弃超过 ~2–3 MB 的内联自定义属性;后改为 `file://` URL,又因 WorkBuddy
> 渲染器不绘制 CSS 背景中的 file: URL,最终落地为全屏 `<img>`。文件大小上限仍为 12 MB。

## 换色 / 新增主题

颜色定义在主题 JSON 的 `colors` 下,每个键变成一个 `--wb-*` CSS 变量,由模式无关的引擎
`skins/aurora.css` 消费(如 `colors.accent` → `--wb-accent`)。`art` 对象控制背景图滤镜
(`filter`)、构图位置(`position`)与玻璃壳模糊(`glassBlur`);`decorations` 数组声明贴纸
(`{image, position, offset, width, opacity, rotate}`,position 为四角,offset 为距角 [x, y]
像素)。新增主题 = 新增 `assets/themes/<名字>/` 目录与 `theme.json`,无需动 CSS;`aurora.css`
中的回退调色板仅在主题 JSON 加载失败时生效。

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
`renderer-inject.js`、主题 JSON、`injector.mjs`)跨平台无关,只差一个设置相同环境变量并
运行注入器的薄启动器。

## 状态

Windows 生命周期已完成,与 Codex 参考项目对齐(部分超出):install / start / restore / verify /
doctor / tests,含端口归属校验、操作锁、state 持久化、失败回滚;预设皮肤体系(milky/noir/muse
+ 克隆式换图 + 装饰层)已落地。设计审查见 `REVIEW.md`,覆盖矩阵见 `docs/qa-inventory.md`。
macOS 是当前主要缺口。
