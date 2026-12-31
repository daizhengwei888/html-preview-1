# 我们家派单（iPad）

给金华市婺城区“我们家家政服务部”自己用的派单 App。左边是员工的派单单子，右边是苹果地图，底下的大麦克风用说话或打字指挥，后面是 DeepSeek。

用的人是 55 岁的老板。改界面时守住这几条：

- 字跟着 `AppSettings.textSize` 走，不写死字号。地图图钉和两边的小工具栏除外。
- 按钮至少 48 高，主要按钮 56 高。图标下面一定写字。
- 黄色只表示一件事：还没派人。
- 要她确认的事用 `bigAsk`，不用系统的小弹框。
- 动画从 `Motion` 里拿，不另外写时长。系统开了“减弱动态效果”时它会自动变短。

## 打开

用 Xcode 27 打开 `WomenjiaDispatch.xcodeproj`，在 Signing & Capabilities 里选自己的 Team，选 iPad，按运行。最低 iPadOS 26。

## 代码在哪

| 文件夹 | 里面是什么 |
| --- | --- |
| `App` | `AppModel` 把数据、界面、语音、助手接在一起。每个按钮按下去做什么都在这里 |
| `Data` | `Store` 是唯一能改数据的地方，每次改动都走 `change`，撤销和记录才跟得上。`Checkup` 找问题，`Ranking` 挑人，`Planner` 排固定客户，`Texts` 写微信 |
| `Agent` | `AgentTools` 告诉模型能做什么，`AgentActions` 真的去做，`Briefing` 是每次带给模型的背景 |
| `Voice` | 听（`SpeechListener`）、念（`Reader`）、麦克风那一块界面（`VoiceDock`） |
| `MapUI` | 地图、图钉、四级范围（`Area`）、搜地址 |
| `Orders`、`People`、`Settings` | 各个页面 |
| `System` | 提醒、到期、Siri |
| `Design` | 颜色、动画、大按钮、大输入框、确认框 |

## 助手的规矩

- 新增直接做。改、删、派人、发消息，先在 `Agent.ask` 里问老板，她点头才做。
- 模型不能替她点头：同一句话里问过的事，要等她下一句话。
- 每次带给模型的背景里不写客户和员工的电话，见 `Briefing`。她自己说出来的号码、拍本子的照片，还是会发给 DeepSeek。

## 测试

在 Xcode 里按 Command 加 U。`WomenjiaDispatchTests` 查规则，`WomenjiaDispatchUITests` 真的打开 App 点一遍并截图。

带 `-demo` 启动时用临时的假数据，碰不到真单子。还能加 `-page 派人`、`-size 特大`、`-dark`，直接看某个页面、某档字号、深色的样子。
