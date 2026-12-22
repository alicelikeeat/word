# word

阅读和写作是同一件事，所以这里没有两种模式，只有**一张无边的纸**。整张纸是一面液体，每个字各自浮在上面：水静是读，水动是写。

- **划一划是读，点一下就写**，再一划键盘自己退下。正在看的那一行不会跳。
- 在书的一句话上点一下，字就写进书的行间。没写字就走开，书会自己合回原样。
- **AI 升级**每一段，或圈起来的几个字。自己写的字逐处改动、逐处可退；书上的字原文永远不动，白话和解释长在下面。
- **多重宇宙**：一种字体配一种材质，就是一个宇宙。每一栏字可以在自己的宇宙里。

需要 iOS 26。安装包在 [Releases](../../releases)，未签名，用 TrollStore、AltStore 或 Sideloadly 自行签名。

## 里面怎么分工

| 文件 | 管什么 |
| --- | --- |
| `Model.swift` | 纸上有什么：一栏栏字、每个字的编号、行间落笔与合拢、AI 改动的逐处比对 |
| `Layout.swift` `Board.swift` | 排版（CoreText，中文避头尾）、光标、点到了哪个字 |
| `Atlas.swift` `Liquid.metal` | 每个字只画一次存进显存；水底的光、每个字脚下的水、玻璃、字，分层画 |
| `PaperView.swift` | 镜头、手势、动画 |
| `Desk.swift` | 读、写、圈、升级、换宇宙 |
| `AI.swift` | 苹果的本机模型（Foundation Models）。文字不离开手机 |
| `Universe.swift` | 字体和材质的清单 |

**玻璃是怎么来的**：先低分辨率画水底的光；再给每个字画一滴水，叠成高度图，靠得近的自己融成一片；然后按高度图的坡度弯折底下的光，加上迎光背光两道亮边、暗边、影子和一丝色散；最后把字放在上面。手指按下时再叠一层：透过一滴玻璃把整屏放大、折弯。底部按钮和菜单用的是系统的 Liquid Glass。苹果建议系统玻璃只用在控件上，不铺在内容里，而且系统的透明玻璃会把字磨糊，所以字下面的水和手指底下那滴是自己画的。调试版加 `-compare` 启动，可以把两种玻璃并排看。

**省电**：全静下来就停止绘制，一帧都不画。单个字的动画不经过 CPU。手机发热或开着低电量时降到 60 帧，太热就不再起涟漪。

**加一种材质**：在 `Universe.swift` 的 `materials` 里加一行数据。**加一种字体**：把 `.ttf` 放进 `Sources/Fonts`，在 `faces` 里加一行，把许可文本放进 `Sources/Licenses`。只收允许随 App 分发的字体。

写的字存在手机的「文件」App 里：`纸.json` 是整张纸，`我写的字.md` 是只含你自己文字的成稿。

## 开发

```
brew install xcodegen && xcodegen generate && open Word.xcodeproj
```

推送后 GitHub Actions 会在模拟器里跑测试、截图，并编译未签名 IPA。提交说明带 `[发布]` 时，按 `VERSION` 和 `RELEASE_NOTES.md` 建一个 Release。

## 字体许可

十一种随 App 附带的字体都用 SIL Open Font License 1.1，来自 [google/fonts](https://github.com/google/fonts) 和 [lxgw/LxgwWenKaiGB](https://github.com/lxgw/LxgwWenKaiGB)：楷书（霞鹜文楷 GB）、马善政毛笔、志莽行书、流江毛草、龙藏体、站酷小薇体、站酷快乐体、站酷庆科黄油体、滑油字、霞鹜漫黑，都是原样附带；宋体用思源宋体（Noto Serif SC），取中等字重，只留常用的一万多个字。许可全文在 `Sources/Licenses`。苹方和圆体用系统自带的。

自带的几篇古文都已进入公有领域。
