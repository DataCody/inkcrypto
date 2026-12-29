# InkCrypto v0.1.7

适用于 **Xteink X4 Pro** 的墨水屏加密货币行情看板。查看四个自选币种、K 线和新闻，也可以把行情页设为休眠锁屏。

**[下载安装包 inkcrypto-0.1.7.xtapp](https://github.com/DataCody/inkcrypto/releases/download/v0.1.7/inkcrypto-0.1.7.xtapp)** · [发布说明](https://github.com/DataCody/inkcrypto/releases/tag/v0.1.7) · [English](README.md)

## 安装与升级

需要支持 Ink App 的 XTOS Licorice 固件。应用使用 API 2.26，联网更新行情。

1. 下载上方的 `.xtapp` 文件。将阅读器切换到 USB 模式，把安装包复制到 SD 卡根目录。
2. 安全弹出设备并退出 USB 模式。在「全部文件」中选择「全部」筛选，点击安装包并确认安装。
3. 连接 Wi-Fi，打开「侧边菜单 → Ink App → InkCrypto」。如果找不到 Ink App，进入「设置 → 关于」，快速连点「型号」十次。

点击底部 **LOCK ON**，在系统弹窗中确认，再短按电源键查看锁屏。解锁后点击 **LOCK OFF** 可取消。左侧按钮切换 1 分钟、5 分钟和手动刷新，右侧 **REFRESH** 立即刷新。

## 界面预览

| 行情看板 | 休眠锁屏 |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.7/dashboard.png" width="320" alt="行情看板"> | <img src="docs/screenshots/v0.1.7/lockscreen.png" width="320" alt="休眠锁屏"> |

| 自选币种 | 新闻阅读 |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.7/asset-picker.png" width="320" alt="自选币种"> | <img src="docs/screenshots/v0.1.7/news.png" width="320" alt="新闻阅读"> |


*截图来自 inkemu 模拟器，价格仅供展示。v0.1.7 的锁屏唤醒、耗电和闪屏表现仍待真机验证。*

## 功能

各来源独立刷新、独立失败：

| 区块 | 来源 | 刷新 |
| --- | --- | --- |
| 自选币种价格、BTC 24h 区间 | Binance 公共行情 REST（USDT 计价，作为 USD 的近似） | 手动 / 1 分钟（默认）/ 5 分钟，点击底部左侧按钮切换并记住 |
| 自选币种的 24 小时走势线及图表 K 线（XMR 除外） | Binance `/klines` | 5 分钟 |
| XMR 图表 K 线与成交量 | Kraken XMR/USD OHLC | 5 分钟 |
| XMR 价格与走势线（选中时，`sparkline_in_7d` 的最后 24 小时） | CoinGecko `/coins/markets` | 跟随所选间隔 |
| 总市值、24h 成交额、BTC 占比 | CoinGecko `/global` | 5 分钟 |
| 恐惧与贪婪指数 | Alternative.me | 1 小时 |
| 今天的头条与摘要（市值栏下方轮播，点击进入阅读页） | CoinDesk / The Block RSS | 前台 15 分钟，锁屏 30 分钟 |

- **新鲜度**：底部 `Refreshed at` 显示全市场数据最近一次成功更新时间；出现错误时会显示错误信息。
- **失败隔离**：某个来源失败时保留它的最近缓存，只在对应区块标注 `(cached)`（有旧数据）或 `(unavailable)`（从未成功），其余区块不受影响；失败的来源按 1 → 2 → 4 … 分钟（上限 15 分钟）退避重试。
- **手动刷新**（点 `[ REFRESH ]`，或在没有侧键焦点时按 OK 键）会强制刷新全部来源一次，无视常规间隔与退避（同一来源 10 秒内不重复请求，新闻限流期间除外，始终只读缓存）。
- **侧键导航**：按上 / 下键可依次聚焦页面中的可点击控件，按 OK 等同点触。在币种选择页，上 / 下移动焦点。快速连按同一方向键两次，或在首行继续按上、末行继续按下，都可翻到相邻页。按 OK 选择当前币种。
- 底部按钮控制价格刷新和定时检查的间隔，其他来源到期才刷新；选择手动模式后自动 tick 停止。单次 tick 会产生多个串行 HTTP 请求（包括每个自选币种各自的走势请求）。
- **新闻**：任一新闻源返回 HTTP 429 后，前台、锁屏和手动刷新均只读本地新闻。满 30 分钟后，下次刷新时改用另一个新闻源重试。市值栏下方一行滚动播放今天的头条，每轮最多显示最新的 5 条，每页至少停留 6 秒，每轮只播放一次。点击该行（或用侧键聚焦后按 OK）打开阅读页：今天全部头条的可滚动列表，含时间、作者、栏目和摘要，可滑动、点右侧滚动条、点 UP / DOWN 或按侧键上下键滚动，BACK 或 OK 关闭。手动模式和阅读页打开时不滚动。同一批网络请求结束后统一重绘一次，系统仍可能执行全屏刷新。直播条目、赞助、新闻稿、观点、播客、视频、过短标题和近似重复的标题会被筛掉。RSS 只有最新 25 条和一句摘要，没有正文（CoinDesk 会拦截自动抓取文章页）；约 31 KB 的 feed 仅在模拟器里验证过，尚未在真机上验证。
- **锁屏**：设备锁屏或休眠时应用会被关闭，不再轮播也不再抓取，解锁后重新启动并立即刷新。应用还声明了自己的锁屏（`lockscreen.lua`）：每次锁屏唤醒时，在宿主允许联网的情况下（电量低或 Wi-Fi 连续失败时不允许）刷新价格和已到期的全市场数据、恐惧贪婪指数及头条，再用缓存绘制仪表盘，底部用 “LOCKED” 说明代替按钮。唤醒间隔跟随自动刷新的选择（1 或 5 分钟；手动模式下每小时一次且不联网），宿主最短 30 秒唤醒一次。锁屏时不刷新走势线和 K 线。应用自己无法按空闲时间锁屏，那是系统设置，应用也读不到。锁屏只在模拟器里测过，真机上的耗电和 manifest 入口尚未验证。
- 点击行情表中的币种名称可为该行选择资产，使用 PREV / NEXT 翻页；当前提供 40 个币种，默认 BTC / ETH / SOL / XRP，选择自动保存。列表以 CURRENT 标记当前行、以 ROW 1–4 标记其他行；选中其他行已有的币种会交换两行。点击图表名称也可选择币种，图表选择独立保存，缓存按币种和周期区分；BTC 区间始终显示 BTC。
- 界面自上而下：页眉（logo、币对、最近一次重绘时间）→ 全市场三栏（市值 / 成交额 / BTC 占比）→ 行情表（ASSET / LAST PRICE / 24H / TREND 四列；走势线中的虚线为当前价）→ 左右并排的恐惧贪婪仪表盘与 BTC 24h 区间条 → 可选币种的 K 线图（蜡烛与成交量同在一个图框内，1H / 1D / 1Y 可点击切换；1Y 将最近 365 根日 K 线按每 7 根汇总）→ 底部更新时间与按钮。
- 本地 JSON 缓存，启动即显示上次数据。
- 页眉时间由设备时钟提供，显示最近一次重绘的时间，不会自己走；应用不显示时区。
- 宿主每帧最多执行约 1024 条绘图命令，超出会被静默丢弃；新增图形时注意控制命令数量，用 `polyline` 合并。
- 密钥：仅 CoinGecko 可选使用 Demo key；Binance 与 Alternative.me 的公开读接口无需密钥。

## 目录结构

```
inkcrypto/
├── manifest.json        应用清单（app_id、API 版本、net 权限、入口）
├── index.lua            打包产物（应用），由 bundle.py 生成 —— 不要手改
├── lockscreen.lua       打包产物（锁屏），由 bundle.py 生成 —— 不要手改
├── bundle.py            把 src/*.lua 合并为单文件 index.lua 和 lockscreen.lua
├── assets/inkcrypto-logo-candles.png  品牌设计稿
├── src/
│   ├── main.lua         应用状态、各来源调度（间隔 / 退避 / 强制刷新）、宿主钩子
│   ├── api.lua          网络层：JSON GET（超时、HTTP 错误）、各数据源接口、退避、新鲜度标记
│   ├── market.lua       资产列表、行情解析、价格 / 涨跌幅格式化
│   ├── indicators.lua   全市场数据与恐惧贪婪指数解析、情绪标签、BTC 区间位置、大数格式化
│   ├── clock.lua        时钟值格式化、本地时区偏移
│   ├── lockscreen.lua   锁屏入口：唤醒时刷新缓存并绘制仪表盘
│   ├── news.lua         RSS 头条解析与质量筛选、今天的头条、轮播排程、本地时间格式化
│   ├── storage.lua      缓存（market.json）、偏好（prefs.json）、CoinGecko key（settings.txt）
│   └── renderer.lua     按来源分区绘制、新鲜度提示、底部按钮命中检测
└── tests/               纯 Lua 单元测试
```

模块依赖：`main` → `api` / `market` / `indicators` / `news` / `storage` / `renderer`；`renderer` → `market` / `indicators` / `news`。`market` 与 `indicators` 是不依赖设备 API 的纯模块，可直接用普通 Lua 测试。

设备端没有基于文件的 `require`，因此 **运行的是 `index.lua`**，它由 `bundle.py` 把 `src/` 内的模块打进一个文件。修改 `src/` 后必须重新生成：

```bash
python3 bundle.py
```

### 运行流程

1. `on_load`：读取缓存与偏好 → 按偏好设置 `C:set_tick(ms)`（手动模式为 0，即不 tick）→ 保持 Wi-Fi → 立即拉取到期的来源。
2. 宿主按 tick 周期调用 `on_tick(c, dt)`（**不是** `on_input` 的 `tick` 事件）：价格每个 tick 刷新；XMR、全市场指标、恐惧贪婪指数仅在各自间隔到期后请求；失败的来源按退避时间重试。
3. 请求完成后写入缓存并 `invalidate`，触发 `on_draw` 重绘。电子墨水屏只在数据到达或用户操作时重绘。
4. `on_leave`：释放 Wi-Fi 保持。

## 测试

需要本机安装 Lua（`brew install lua`）。先重新打包，再在项目根目录运行：

```bash
python3 bundle.py
lua tests/test_api.lua
lua tests/test_market.lua
lua tests/test_indicators.lua
lua tests/test_news.lua
lua tests/test_app.lua
lua tests/test_lockscreen.lua
```

`test_app.lua` 用假设备对象跑完整的 `index.lua`，覆盖 `on_tick` 调度、单来源失败隔离、退避、手动强制刷新与刷新间隔切换。

> `tests/` 下的 `.lua` 文件会被 `xtpack.py` 一并打进 `.xtapp`（体积很小，不会被执行）。如介意，打包前可临时移走该目录。

## 在 inkemu 模拟器中测试

先 `python3 bundle.py`，再在项目根目录运行（`--state` 指到临时目录，避免在项目里生成 `.emu/`）：

```bash
# 实时联网，一次性脚本，截图到 /tmp/emu_out
inkemu run . --net live --fresh --state /tmp/emu_state --steps "wait 130s; shot; log" --out /tmp/emu_out

# 带窗口手动操作（点击底部按钮、观察 tick）
inkemu window . --net live --fresh --state /tmp/emu_state

# 模拟全部来源失败（无 fixture 时每个请求都失败），检查 "(unavailable)" 显示
inkemu run . --net replay --fresh --state /tmp/emu_state --fixtures /tmp/nofix --steps "wait 5s; shot" --out /tmp/emu_out
```

模拟器使用虚拟时间，`wait 130s` 会立即快进，可用来验证 1 分钟 tick。

**设备只允许同时进行一个 HTTP 请求**：第二个 `net:request` 会返回 `nil, "busy"` 且不会触发回调。因此 `api.lua` 把请求排成队列依次发出，不要在其它地方直接调用 `C.net:request`。

## 固件 / API

`manifest.json` 声明 `api: "2.26"` 与 `net` 权限。社区逆向的 API 说明指出 Licorice build 26111201 提供 API 2.26。安装前请在 设置 > 关于 中确认固件版本；API 细节可能随固件变化。

## CoinGecko Demo API Key（推荐）

在 CoinGecko Developer Dashboard 免费创建 Demo key，然后在设备上创建：

`XTApps/inkcrypto/files/settings.txt`

内容：

```
cg_demo_key=YOUR_DEMO_KEY
```

应用会通过 `x-cg-demo-api-key` 请求头发送。不要公开该文件，也不要把 key 提交到 Git。

不配置 key 时仍会尝试请求 CoinGecko，但可能被限流或拒绝。

## Mac 构建环境

```bash
brew install git python@3.12
mkdir -p ~/Projects && cd ~/Projects
git clone https://github.com/omer-faruq-xteink/touch-licorice-apps.git
cd touch-licorice-apps
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip cryptography Pillow
```

先生成两个 Lua 入口，再将清单、入口和图标复制到上游仓库打包。

```bash
cd /path/to/inkcrypto
python bundle.py
cd -
mkdir -p apps/inkcrypto
cp /path/to/inkcrypto/{manifest.json,index.lua,lockscreen.lua,icon.png} apps/inkcrypto/
python xtpack.py apps/inkcrypto
```

产物位于 `dist/`（以打包器实际输出为准）。

也可以把该目录并入上游仓库后运行 `python build_all.py`，它会自动先执行各应用的 `bundle.py`。

## 注意事项

- Binance 的自选币种是 USDT 计价的交易所价格，不是综合 USD 指数，USDT 可能略微偏离 USD；XMR 行情表来自 CoinGecko，图表来自 Kraken XMR/USD，价格可能不同。
- CoinGecko 市场数据与 Binance 行情来源不同，数值可能不一致。
- 请勿将本应用用作交易或下单系统。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提出代码修改的常见流程：

1. 在 GitHub 上 Fork 本仓库，并将自己的 Fork 克隆到本地。
2. 创建功能分支，在 `src/` 中修改源码，不要直接编辑生成的 `index.lua` 和 `lockscreen.lua`。
3. 执行 `python3 bundle.py` 和上面列出的 Lua 测试；源码改动影响打包产物时，一并提交重新生成的 `index.lua` 和 `lockscreen.lua`。
4. 将分支推送到自己的 Fork，向本仓库发起 Pull Request。请说明改动和测试方式；涉及界面变化时，尽量附上截图。

你也可以 Fork 并按自己的需要修改，无须提交 Pull Request。如果觉得项目有用，欢迎在 GitHub 上点 Star。

## 开源许可证

本项目采用 [MIT 许可证](LICENSE)。你可以使用、修改和分发代码，也可以用于商业用途；分发代码或其重要部分时需保留版权和许可证声明。完整条款以许可证文件为准。
