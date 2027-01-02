# InkCrypto v0.1.17

把 **Xteink X4 Pro** 变成墨水屏行情看板。自选四个币种，查看 K 线、市场情绪和今日新闻。锁屏后，行情仍可按你选择的间隔更新。

**[下载安装包 inkcrypto-0.1.17.xtapp](https://github.com/DataCody/inkcrypto/releases/download/v0.1.17/inkcrypto-0.1.17.xtapp)** · [发布说明](https://github.com/DataCody/inkcrypto/releases/tag/v0.1.17) · [English](README.md)

| 行情看板 | 休眠锁屏 |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.13/dashboard.png" width="320" alt="行情看板"> | <img src="docs/screenshots/v0.1.13/lockscreen.png" width="320" alt="休眠锁屏"> |

同一个 **AUTO 30 MIN** 设置在前台和锁屏都生效。锁屏顶部时间表示上次重绘时间，底部 `Refreshed at` 表示最近一次成功获取币价的时间。

## 安装与升级

需要支持 Ink App 的 XTOS Licorice 固件。应用使用 API 2.26，联网更新行情。

1. 下载上方的 `.xtapp` 文件。将阅读器切换到 USB 模式，把安装包复制到 SD 卡根目录。
2. 安全弹出设备并退出 USB 模式。在「全部文件」中选择「全部」筛选，点击安装包并确认安装。
3. 连接 Wi-Fi，打开「侧边菜单 → Ink App → InkCrypto」。如果找不到 Ink App，进入「设置 → 关于」，快速连点「型号」十次。

点击底部 🔓 并确认，将行情页设为休眠锁屏。点击 🔒 可取消。左侧按钮设置前台和锁屏共用的刷新间隔，右侧 **REFRESH** 立即刷新。

## 自选币种与新闻

点击币种名称更换自选币种，点击标题栏下方的新闻打开阅读页。图表币种可单独选择。

| 自选币种 | 新闻阅读 |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.13/asset-picker.png" width="320" alt="自选币种"> | <img src="docs/screenshots/v0.1.13/news.png" width="320" alt="新闻阅读"> |

*以上四张截图均来自 v0.1.13 的 inkemu 模拟器。价格仅供展示，真机字体、闪屏和耗电表现可能不同。*

## 功能

各来源独立刷新、独立失败：

| 区块 | 来源 | 刷新 |
| --- | --- | --- |
| 自选币种价格、BTC 24h 区间 | Binance 公共行情 REST（USDT 计价，作为 USD 的近似） | 1 分钟（默认）、5 分钟、15 分钟、30 分钟、1 小时或手动，点击底部左侧按钮切换并记住 |
| 自选币种的 24 小时走势线及图表 K 线（XMR 除外） | Binance `/klines` | 5 分钟 |
| XMR 图表 K 线与成交量 | Kraken XMR/USD OHLC | 5 分钟 |
| XMR 价格与走势线（选中时，`sparkline_in_7d` 的最后 24 小时） | CoinGecko `/coins/markets` | 跟随所选间隔 |
| 总市值、24h 成交额、BTC 占比 | CoinGecko `/global` | 5 分钟 |
| 恐惧与贪婪指数 | Alternative.me | 1 小时 |
| 今天的头条与摘要（市值栏下方轮播，点击进入阅读页） | CoinDesk / The Block RSS | 前台 15 分钟，锁屏 30 分钟 |

- **新鲜度**：底部 `Refreshed at` 显示 Binance 币价最近一次成功获取时间。请求失败或超过实际刷新间隔至少 1 分钟时，显示缓存币价距今多久。XMR、全市场指标与图表各有独立的更新周期。
- **锁屏断网恢复** 以最近一次成功更新币价的时间为准。比如 10:00 更新成功、10:05 请求失败，11:00 起首次唤醒时会再试一次。时钟仍按 AUTO 更新。此后币价每过一小时只请求一次，错过多个小时也不补发。恢复后，下一轮正常更新其他到期数据。首次安装还没有报价时，重试间隔为一小时。前台仍可手动刷新。
- **低电量保护**：未充电时，10% 至 19% 的自动刷新间隔至少为 30 分钟，低于 10% 暂停自动联网，仍可点 REFRESH。充电或电量恢复后，下次检查时恢复用户选择。前台每分钟检查，锁屏在唤醒时检查。详见[真机续航测试](docs/battery/README.md)。
- **手动刷新** 选择 MANUAL 后前台和锁屏均停止自动联网。锁屏每小时唤醒一次显示缓存。在前台点 REFRESH 或未选中控件时按 OK 即可刷新。10 秒内不会重复请求同一来源。
- **锁屏** 在系统允许联网时更新 Binance 币价和到期的全市场指标、恐惧贪婪指数与新闻。K 线、走势和 XMR 价格沿用前台缓存。低电量或 Wi-Fi 连续失败时，固件可能暂停联网。
- **新闻** 最多轮播今天最新的 5 条标题。点标题阅读摘要，用上下键滚动，按 BACK 或 OK 关闭。新闻源限流时保留缓存，30 分钟后再尝试另一个来源。
- **侧键** 上下键移动焦点，OK 确认。选择币种时快速双击同一方向键可翻页。40 个备选币种中，已在其他行显示的币种会与当前行交换位置。
- **图表** 1H 和 1D 展示最近 48 根小时线或日线，1Y 将最近 365 根日线按每 7 天汇总。走势虚线表示当前价。
- **缓存** 失败时保留上次成功数据，并在相关区块显示缓存或不可用状态。表中各来源的更新周期是最短间隔，实际抓取取决于 AUTO 和联网状态。

## 目录结构

```
inkcrypto/
├── manifest.json        应用清单（app_id、API 版本、net 权限、入口）
├── index.lua            打包产物（应用），由 bundle.py 生成 —— 不要手改
├── lockscreen.lua       打包产物（锁屏），由 bundle.py 生成 —— 不要手改
├── bundle.py            把 src/*.lua 合并为单文件 index.lua 和 lockscreen.lua
├── assets/inkcrypto-logo-candles.png  品牌设计稿
├── src/
│   ├── refresh_options.lua  前台与锁屏共用的刷新档位
│   ├── power.lua        电量读取与自动降频
│   ├── freshness.lua    币价更新时间与过期提示
│   ├── battery_test.lua 可选的锁屏续航记录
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

设备运行打包后的 `index.lua` 与 `lockscreen.lua`。修改 `src/` 后请重新生成两个入口文件。

```bash
python3 bundle.py
```

### 运行流程

1. `on_load`：读取缓存与偏好 → 根据偏好与电量设置 `C:set_tick(ms)` → 允许自动联网时拉取到期的来源。
2. 宿主按 tick 周期调用 `on_tick(c, dt)`（**不是** `on_input` 的 `tick` 事件）：价格每个 tick 刷新；XMR、全市场指标、恐惧贪婪指数仅在各自间隔到期后请求；失败的来源按退避时间重试。
3. 成功请求写入缓存。看板在队列清空后统一重绘，整分钟更新避开在途请求。固件决定实际刷屏区域。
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
lua tests/test_power.lua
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
