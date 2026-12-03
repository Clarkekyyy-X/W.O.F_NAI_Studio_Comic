<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <strong>简体中文</strong> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.en-US.md">English</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<h3 align="center">把 NovelAI 生图变成一套可以积累、可以复用的创作工作台</h3>

<p align="center">
  <a href="https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic/releases/latest"><img src="https://img.shields.io/github/v/release/Clarkekyyy-X/W.O.F_NAI_Studio_Comic?label=%E4%B8%8B%E8%BD%BD&color=2f80ed" alt="下载"></a>
  <img src="https://img.shields.io/badge/%E5%90%8C%E6%AD%A5%E4%B8%8A%E6%B8%B8-v2.7.0-6e56cf" alt="同步上游 v2.7.0">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/%E7%95%8C%E9%9D%A2-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="五种界面语言">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

> ### W.O.F NAI Studio · 漫画工作台附属版 (Comic Edition)
>
> 本仓库是 [z15087716457-stack/W.O.F_NAI_Launcher](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher) 的社区衍生附属版（Fork），当前已完整同步上游 **`v2.7.0`** 全部功能与修复，并在其基础上独立新增了原生一体化的 **「漫画工作台 (Comic Studio)」**。
>
> - 本附属版与上游原作者无隶属关系；使用中遇到任何问题或功能建议，请优先提交至本 Fork 仓库的 [Issues](https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic/issues)，避免打扰上游作者。
> - 兼容原版 `user-data/` 与 `agent-data/` 目录布局，支持原版用户无损覆盖升级与独立便携运行。

<p align="center">
  <img src="docs/images/readme/zh/hero.webp" alt="W.O.F NAI Studio 生图页" width="100%">
</p>

W.O.F NAI Studio 是一个 Windows 桌面上的 NovelAI 第三方客户端。它不只是把官网搬到桌面：常用的提示词可以存成**积木**反复使用，画师组合可以交给**画风遗传**一代代筛选，看不懂的标签有**翻译、标签百科和本地语义检索**帮忙，生成、整理、修图的杂活还可以交给内置的 **NAI Agent**；本附属版进一步在「创作」分组中新增 **漫画工作台**，把多页分镜、逐格生图、贴纸网点与日漫排字直接融进同一套桌面工作流。

> 这是非官方项目，与 NovelAI 无关。请使用你自己的 NovelAI 账号，并遵守 NovelAI 的服务条款。

## 下载

到本附属版 [Releases](https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic/releases/latest) 下载 Windows 发行包（均附 `SHA256SUMS.txt` 校验值）：

| 文件 | 适合谁 |
| --- | --- |
| `WOF_NAI_Studio_Comic_Windows_2.7.0_Portable.zip` | **新用户或想独立尝鲜推荐。** 完整开箱即用便携版（含完整程序、运行时、168 套分镜模板、157 枚内置贴纸与 16 族开源漫画字库），解压后直接运行 `nai_launcher.exe`，所有数据留在同级 `user-data/` 与 `agent-data/`。 |
| `WOF_NAI_Studio_Comic_Windows_2.7.0_Patch.zip` | **已有原版 W.O.F NAI Studio `2.6.7 / 2.7.0` 的老用户。** 轻量无损覆盖升级包：完全退出原版程序后解压覆盖至原程序目录即可，完整保留既有 `user-data/`（账号、图库、积木、Vibe）与 `agent-data/`。 |

> 如需官方原版安装程序（`Setup.exe`）或 macOS 构建包，请前往上游仓库 [W.O.F_NAI_Launcher Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)。

> 发行包暂未做代码签名，第一次运行时 Windows 可能提示“已保护你的电脑”。点“更多信息 → 仍要运行”即可。每个版本都附有 SHA-256 校验值。

## 漫画工作台（附属版核心新增）

在侧边栏 **「创作 → 漫画工作台（`Ctrl+0`）」** 打开，完整保留原版生图习惯的同时提供纯手动、高可控的多页漫画分镜创作体验：

- **100% 复用 WOF 原生生图工作台**：左侧操作栏原样复用 WOF 模型选择（V1~V5 / Turbo）、积木药丸、翻译块、多角色定位板、图生图、Vibe 风格迁移、精准参考、参数抽屉与实时 Anlas 报价；每个分镜格独立保存完整提示词与参数，通过独立串行生图队列执行单格或整页依次生成（支持一键按画框比例自动推荐 Opus 免费/高清分辨率），**零污染主生图画布与全局历史**，且支持将满意分镜一键另存至主画廊。
- **共享无限画布与 14 套视觉通道**：原生接入 WOF 无限画布、14 套 GPU 视觉通道与磨砂侧栏；默认横向 10 列逐排多页总览，**单击平滑放大进入分页编辑**，**长按 240ms 拖拽重排或自由摆放页面**，分页下 `Ctrl+滚轮` 缩至 `<=35%` 无缝承接相机退回总览；按住 **`Tab`** 键弹出类 Windows Display 风格的全部分镜编号高亮卡（点击秒切分镜），右下角提供可折叠的快捷操作指南。
- **168 套 / 10 大分类分镜模板 & 模板管理中心**：涵盖基础均分、四格条漫、全年龄日漫经典、电影景别、R18 日漫本子特写、韩漫 / Webtoon 竖条漫、跨页大场面，以及 **16 套自带多图层叠层演出模板**（如跨格人物介绍镜、立绘破框压三格、画中画反应监视格）。支持**左键直接拖拽到总览新建页**，以及**右键三选一**：新建空白页、替换已有页（按阅读序自动继承各格图片与参数，超出新模板格数的分镜自动转为当前页叠格不丢图）、作为独立叠层叠加；内置「分镜模板管理中心」统一管理默认与自定义模板，支持自定义分类组、多选批量归类、拖拽换位、RTL 镜像与格号预览及 `.json` 模板包导入导出。
- **157 枚三分区内置贴纸库**：全部程序化原创内置（普通日漫通用 / 黑白本子网点与墨线 / 成人向合规抽象特效、拟声词与经典修正条），支持混合模式（网点默认正片叠底）、单色改色与平铺；支持直接往 `user-data/comic_stickers/custom/` 放入 PNG/WebP/SVG 热扫描导入，并内置外部免费素材站推荐直链（外部站素材不随包再分发）。
- **16 族 SIL OFL 1.1 开源字库 & 16 套一键漫画文字模板**：随包内置仿 Claude 风格组合（`Source Serif 4`、`Inter`、`LXGW WenKai Lite`）及日漫对白/本子拟声词/中韩现代共 16 族正版开源字体，同时整合 WOF 原生字体、系统字体与 `user-data/comic_fonts/` 自定义 `.ttf/.otf` 热加载；提供 16 套一键漫画样式模板与专业日漫排字引擎（横排/竖排、纵中横、80% 长体横向缩放、字重/斜体/倾斜、厚描边、双层柔光白晕、颤音发抖特效）。
- **全漫画统一磨砂大色轮 & 像素级画布吸管**：贴纸改色、文字主色/描边/柔光/底衬、气泡填充/边框、画笔与分镜边框色全部接入统一 WOF 磨砂玻璃大色轮（360° 色相环 + SV 方块 + RGBA/HEX + 最近使用色持久化），并支持离屏像素级画布吸管实时取色。
- **1:1 像素级导出与规范存储**：画布与离线导出共享同一渲染引擎，支持单页 PNG、跨页自动按 RTL/LTR 拆图、整本多页 ZIP 与可编辑工程包 `.wofcomic.zip` 导入导出；工程、自定义贴纸、自定义模板与自定义字体均落在 `user-data/comic_*` 下，并已纳入「设置 → 存储」容量统计与快捷打开。

## 2.2 新增与增强

- **独立资源小窗**：本地画廊、积木、Vibe 和精准参考可多开、置顶、拖回创作区；小窗内直接看大图，并共用图库时间线和缩略图缓存。
- **中文提示词补全**：基础框和角色框支持本地候选、中文名称与关联标签；创作区字号独立可调，工具栏溢出后横向滚动。
- **临时积木与翻译调整**：Agent 改写的积木可对比、还原或另存；译文支持追加调整、拆分、合并和撤销。
- **Agent 工作流增强**：斜杠指令、下一句建议、缓存保温状态和可搜索的历史导航；代码块换行及逐块复制。
- **图库与存储管理**：整段／完整标签搜索、搜索历史、复制 Prompt、可调缓存上限及更清楚的容量统计。

**2.2.1 补充**：Agent 可直接把提示词拆成临时块，块内支持整段／多段翻译；历史单击详情、权重区域光标与无限画布逐张浏览已修复或增强，并修复应用内更新清单解析。

**2.3.0 更新**带来大图自动适应、画布按显示尺寸解码、图库 RAG 增量索引、Agent 空闲回收，以及生图报价和重试修复。Windows 应用内更新显示安装进度，macOS 通用测试包由 GitHub Actions 构建。

**2.4.5** 重构本地标签语义检索，结合 DanbooruSearch 规则与完整本地标签；旧索引支持明确升级、暂停续建和错误重试。新增默认关闭的轻量翻译自动补译，修复第三方 API 连接、整段提示词检索和输入法问题；Agent 升级至 Pi 1.5.2。生成中可继续修改下一轮提示词，资源小窗支持一键唤回，图库修复了原图缩放和「仅 NAI」筛选。Windows 新增从旧安装目录迁移账号与素材路径。

**2.4.1 修复**轻量翻译对 V5 XML 分区、字段及混合散文的错位，继续共用现有模型和术语表。短标签保持紧凑双行，长原文与完整译文依次换行，不再省略或互相覆盖；保留原文直接编辑、输入法、框选、复制／剪切／撤销及待更新。同步修复权重底色越界、行尾绿块、接缝与手动换行光标。 修复中文输入法重复组词和纯原文选区细缝；补全候选完整换行、键盘选框正常滚动，仅实际键入触发。提示词补全与 Ctrl 标签扩展默认开启，保留已有关闭偏好；底部快捷提示与热度数字不再异常拆行。

详细功能、修复与升级说明见 [2.4.5 更新日志](CHANGELOG.md#245---2026-11-18) 和 [正式版下载](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/tag/v2.4.5)。Agent 建议、缓存保温及翻译调整使用你自己的模型服务，可在设置中调整相关功能。

## 三步上手

1. **登录**：用 NovelAI 的 API Token（推荐）或账号密码登录；也可以先用游客身份进入，体验本地功能。
2. **生成**：在左侧写提示词，按 `Ctrl+Enter`。结果会一批批铺在中间的画布上。
3. **积累**：把常用的画师串、质量词存成积木；满意的图自动进本地画廊，随时复用参数。

更详细的说明见 [快速上手](docs/guide/zh-CN/quick-start.md)。

## 能做什么

### 积木：写一次，反复用

<img src="docs/images/readme/zh/blocks-library.webp" alt="积木库" width="100%">

把画师池、质量词、负面词、服装清单这些常用片段存成“积木”，拖进提示词就能用。一个积木还能同时带上负面词和生图参数，把喜欢的画风整套存成“画风块”，插入后一键套用参数。每个积木可以设成三种方式：

- **固定**：每次原样放入，适合质量词和负面词；
- **顺序**：每次生成往后换一项，适合把一组服装或场景挨个试一遍，也可以把一个故事写成几幕，一幕一幕往下推进；
- **随机**：每次从池里抽几项，还能设抽几个、出现概率和随机权重，适合批量试画师组合。

抽到满意的结果就**锁定**它，再去重抽别的积木。→ [积木教程](docs/guide/zh-CN/blocks.md)

### 画风遗传：让好看的组合自己“进化”

<img src="docs/images/readme/zh/explore-evolution.webp" alt="画风探索与遗传" width="100%">

不知道哪几位画师混在一起好看？在画风探索里放一个随机画师池，一次抽几十张候选。挑出喜欢的几张，开始进化：程序会对它们的画师串做交叉、变异和注入新画师，生成下一代。你只管挑，几代之后画风就会朝你想要的方向靠拢。满意的组合可以一键存成积木。→ [画风遗传教程](docs/guide/zh-CN/style-explore.md)

### 翻译块、标签扩展与标签百科：看懂每一个标签

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/translation.webp" alt="翻译块"></td>
    <td width="50%"><img src="docs/images/readme/zh/tag-expansion.webp" alt="标签扩展"></td>
  </tr>
  <tr>
    <td>
      <b>翻译块</b>：把英文提示词翻成中文在原位显示，中键一点就能在原文和译文之间切换。生成时永远使用原文，翻译只帮你读。翻译时会附上本地标签库和 Wiki 里命中的术语表，防止模型把画师、作品名当成普通词。→ <a href="docs/guide/zh-CN/translation.md">教程</a>
    </td>
    <td>
      <b>标签扩展</b>：<code>Ctrl+单击</code>提示词里的标签，搜索本地标签库；<code>Ctrl+拖选</code>一段，看哪些标签常和它一起出现。→ <a href="docs/guide/zh-CN/tags-wiki.md">教程</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/zh/wiki.webp" alt="标签百科" width="100%">

**标签百科**随软件附带本地 Danbooru Wiki，离线就能查一个标签是什么意思、常和什么一起用，并一键加进积木。

### 本地语义检索（RAG）：用意思找东西

<img src="docs/images/readme/zh/settings-rag.webp" alt="语义检索设置" width="100%">

<sub>截图为较早版本；当前版本只有一个嵌入模型和一个 RAG 总开关，以以下说明及实际界面为准。</sub>

可选组件。开启后，标签推荐、标签百科、积木库和本地画廊都能按“意思”搜索：输入“下雨的街道”也能找到相关的英文标签、积木和你以前画过的图，还能用一张图找相似的图。全部在你的电脑上运行，不上传任何内容。→ [语义检索教程](docs/guide/zh-CN/rag.md)

### NAI Agent：把杂活交给 AI 助手

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/zh/gen-agent.webp" alt="生图页里的 NAI Agent"></td>
    <td width="38%"><img src="docs/images/readme/zh/agent-approval.webp" alt="Agent 操作确认"></td>
  </tr>
</table>

在生图页或画风探索页打开侧栏，用聊天的方式让 AI 帮你改提示词、查标签和百科、整理积木和图库、设置参考图，甚至准备一次生成。它使用你自己在“模型与接口”里配置的大模型服务。

- 修改、删除、运行命令前会先问你，权限分只读、询问、自动、完全四档；
- **模型主动发起生图时，任何档位都要你在价格卡上亲自确认**；提示词组卡由你点击“生成”直接授权单张生成，不再二次确认；
- 一次写好一组提示词（几幕故事、一组试衣、几个分镜），在提示词组卡里逐项切换、导入画布或单张生成；
- 支持技能（Skill）、MCP 服务器和 CodeMode，可以按自己的工作流扩展。

→ [NAI Agent 教程](docs/guide/zh-CN/nai-agent.md)

### 无限画布与视觉通道

<img src="docs/images/readme/zh/channel.webp" alt="无限画布与视觉通道" width="100%">

生成结果按批次铺在一张可以无限拖动的画布上，滚轮平移、`Ctrl+滚轮`缩放、WASD 导航，按住空格看局部重绘前的原图。画布两侧可以开启“视觉通道”装饰：星图、像素电路、深海、地铁等 11 种主题，只画在图片之外，不挡图。→ [画布教程](docs/guide/zh-CN/canvas.md)

### 本地画廊与在线画廊

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/gallery.webp" alt="本地画廊"></td>
    <td width="50%"><img src="docs/images/readme/zh/online.webp" alt="在线画廊"></td>
  </tr>
</table>

- **本地画廊**：多个图库文件夹统一浏览，按天或月分组的连续时间线，按提示词搜索，收藏集、批量移动和删除池；任何一张 NAI 图都能一键复用参数。
- **在线画廊**：Danbooru、Safebooru、Gelbooru、AI TAG 四个来源，支持排行榜、收藏和黑名单，看到喜欢的作品可以直接复用它的生成参数。

→ [画廊教程](docs/guide/zh-CN/gallery.md)

### 参考图、导演工具、局部重绘与放大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘"></td>
    <td width="50%"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大"></td>
  </tr>
</table>

- **风格迁移与精准参考**：参考图库统一管理 Vibe 和精准参考，编码过的 Vibe 可以重复使用；
- **导演工具**：背景移除、线稿提取、上色、表情修复、像素对齐等；
- **局部重绘**：画笔、选区、魔棒、图层齐全的全屏编辑器，画完直接“应用并生成”；
- **放大**：NovelAI 云端放大，或在本机用 Real-ESRGAN、NVIDIA RTX Video、SeedVR2 放大，不花 Anlas。

→ [图像工具教程](docs/guide/zh-CN/image-tools.md)

### 还有这些

- **NovelAI 全模型**：V1 到 V4.5、V5（Full / Curated）、多角色框和角色定位、透明背景、Anlas 实时估算和高消耗提醒；
- **统计**：创作日历、模型与产量、Anlas 消耗，点图表直接跳到当天的图；
- **本机桥接**：外部脚本或 AI 工具可以通过随附的 `studio-bridge.exe` 读写参数，生图前同样要报价确认；也支持 Krita 插件联动；
- **快捷键**：按 `F1` 查看全部快捷键，都能自定义；
- **五种界面语言、浅色和深色主题**。

## 隐私与网络

- 账号 Token 和各家 API 密钥保存在 Windows 系统安全存储里，只在本机使用。
- 只有这些情况会联网：调用 NovelAI 接口；使用你自己配置的翻译或 Agent 模型服务；浏览在线画廊；检查更新；以及你主动点击下载的可选组件（语义检索模型、放大模型等）。
- 语义检索、本地放大、图库整理都在本机完成。
- 自动翻译默认关闭；Danbooru 在线关联标签只发送相关的标签，不发送完整提示词。

更多问题见 [常见问题](docs/guide/zh-CN/faq.md)。

## 教程目录

| 教程 | 内容 |
| --- | --- |
| [快速上手](docs/guide/zh-CN/quick-start.md) | 安装、登录、第一次生成、数据位置 |
| [积木](docs/guide/zh-CN/blocks.md) | 临时块、固定 / 顺序 / 随机、锁定、权重规则、典型用法 |
| [画风遗传](docs/guide/zh-CN/style-explore.md) | 抽候选、开始进化、两两比较、存为积木 |
| [翻译块](docs/guide/zh-CN/translation.md) | 配置翻译模型、双语阅读、切换与还原 |
| [标签扩展与标签百科](docs/guide/zh-CN/tags-wiki.md) | 本地标签搜索、关联标签、离线百科 |
| [本地语义检索](docs/guide/zh-CN/rag.md) | 安装、建库、在哪些地方能用 |
| [NAI Agent](docs/guide/zh-CN/nai-agent.md) | 配置模型、权限、生图确认、技能与 MCP |
| [无限画布与视觉通道](docs/guide/zh-CN/canvas.md) | 画布操作、原图对比、装饰主题 |
| [画廊](docs/guide/zh-CN/gallery.md) | 本地画廊整理、在线画廊浏览与复用 |
| [图像工具](docs/guide/zh-CN/image-tools.md) | 参考图、导演工具、局部重绘、放大 |
| [常见问题](docs/guide/zh-CN/faq.md) | 安装提示、数据备份、旧版迁移、隐私 |

<details>
<summary><b>从源码构建</b></summary>

需要 Windows 10/11 x64、Flutter 3.47.7（见 `tool/flutter-sdk.json`）、Visual Studio 2022 的“使用 C++ 的桌面开发”、Git LFS 和 NuGet CLI。

```bash
git clone https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic.git
cd W.O.F_NAI_Studio_Comic
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

打包安装版与便携版用 `scripts/package_windows_release.ps1`。开发约定见 [DEVELOPMENT.md](DEVELOPMENT.md)，版本记录见 [CHANGELOG.md](CHANGELOG.md)。

</details>

## 致谢与许可

- 本附属版 Fork 自 [z15087716457-stack/W.O.F_NAI_Launcher](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher)（MIT），完整同步上游至 `v2.7.0`，衷心感谢原作者及其上游 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）的杰出开源工作。本附属版与上游作者无隶属关系，问题请优先提到本仓库的 [Issues](https://github.com/Clarkekyyy-X/W.O.F_NAI_Studio_Comic/issues)。
- 漫画工作台的纯手动分镜工作流与部分基础模板交互原型参考致敬自 [YILING0013/novelai_local_web](https://github.com/YILING0013/novelai_local_web)（AGPL-3.0）；本项目为围绕 W.O.F NAI Studio 架构的独立 Dart / Flutter 原创实现，未复制其源码。
- 感谢上游项目贡献者 [Miint-Sunny](https://github.com/Miint-Sunny) 提交 macOS 支持、图库与生图改进等 18 个 PR，并提供测试验证。
- 画风遗传的算法思路参考 [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0），本项目为独立的 Dart 实现，未复制其源码。
- NAI Agent 基于 [Pi](https://github.com/earendil-works/pi)（MIT）。
- 本项目以 [MIT License](LICENSE) 开源；随附的数据、字体、贴纸和组件遵循各自许可，详见 [第三方声明](THIRD_PARTY_NOTICES.md)。

README 中的界面截图使用演示数据渲染，示例提示词与画师名均为虚构。
