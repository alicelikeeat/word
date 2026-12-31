# word

阅读和写作是同一件事，所以这里没有两种模式：读到哪里，就能在哪里提笔。每一篇可以摊开成四种样子，随时换，字一个不动。

| 样子 | 怎么读 | 自己的话写在哪里 |
| --- | --- | --- |
| **手卷** | 竖排，左右滑，后面是一幅真画 | 行间，和画的空水面上 |
| **白页** | 横排，上下滑，大题目 | 行间和文末 |
| **磁青经** | 竖排，银栏金字 | 同样的栏里，用银 |
| **线装书** | 竖排，木板边栏 | 朱笔，批在书眉上，正文一个字不挪 |

- **左右滑是读，点两下就写**，再一划键盘自己退下。上下滑换一篇，捏拢看全部。白页是上下滑着读，翻到头再拉一下换篇。
- **点一下是选字**：两头有把手能拖，菜单里翻译、拷贝、查字、朗读、请 AI 升级，也能一步扩到整句、整段。**长按是批注**这一句，按着拖就圈一截再批。
- 最下面印着**页码**：按纸书一页的字数折算，全书连着编，换字体、换字号都不变；EPUB 自己带纸书页码的用它的。横排印数字，竖排印汉字。
- **空白模式**：沉浸里点「白」。纯白的底，很细的字，点一个字它就消失、位置空着，再点又回来，书上的字不动。哪款字体都行，粗细能拖；细字是手机当场从那款字体上削出来的（`Sources/Thin.c`）。
- 在书的一句话上连点两下，字就写进书的行间。没写字就走开，书会自己合回原样。
- 写在卷尾的字落在画的水面上，写长了，画自己往左让。
- **AI 升级**每一段，或选中的几个字。自己写的字逐处改动、逐处可退；书上的字原文永远不动，白话和解释用朱笔写在旁边。
- **多重宇宙**：一种字体配一种材料，就是一个宇宙，每一卷可以在自己的宇宙里。

需要 iOS 26。安装包在 [Releases](../../releases)，未签名，用 TrollStore、AltStore 或 Sideloadly 自行签名。

## 放书，排版

「看全部」里的「放一本书」，或者从别的 App 分享过来。TXT（GBK、Big5、UTF-8、UTF-16）、EPUB 2 和 3、DOCX、ODT、RTF、PDF、Markdown、HTML、webarchive，和没上锁的 MOBI、AZW3（PalmDOC 压法）。扫描的 PDF 用系统自带的文字识别。带版权锁的不解。全在手机里读，只有贴网址时会去取那一页。

- **一本书是一卷**，纸上只摊开眼前这一章，太长的章分成几页，所以几十万字的书也不占内存。读到头再拉一下是下一章。
- 分章先听书自己的目录，没有目录就认「第几回」「卷几」「序」「Chapter 3」这样的行；书前面抄的目录不会当成章。
- **一键排版**全是规则，只动空格、换行和标点：整本书一起看，折成一样宽的行接回去，诗的分行留着。排之前的样子留一份，随时退回；排完又写过字的那几页不退，免得丢字。

书存在「文件」App 的 `书架` 里，一本一个文件夹。

## 材料都是真的

纸、绢、漆不是算出来的花纹，是博物馆里实物的照片；字的颜色也从同一件东西上量来。

| 材料 | 实物 |
| --- | --- |
| 旧纸，和卷尾那幅画 | 姚廷美《有余闲》，元 1360，克利夫兰艺术博物馆 1954.791 |
| 磁青纸，泥金 | 《妙法莲华经》，南宋，1970.64 |
| 绢 | 王冕《月下梅花图》，元，1974.26 |
| 黑漆，螺钿 | 螺钿漆箱，明，1975.10 |
| 青铜 | 西周青铜鼎，前 1000 年代，2003.2 |
| 石碑 | 石灰岩经幢，唐，1929.983 |
| 竹 | 《池上篇》刻字竹笔筒，清 1800 年代，1988.75 |
| 洒金笺 | 洒金诗笺，日本约 1600 年，1978.87 |
| 紫笺 | 《玉海》紫色书皮，明，1975.254.2 |
| 金箔 | 金地屏风《桐菊图》，日本，1964.386 |
| 裂纹瓷 | 仿官釉裂纹瓶，清雍正，1944.460 |
| 古玉 | 玉璧，新石器时代，1917.974 |
| 珐琅 | 掐丝珐琅坛城座，明永乐到宣德，1987.58 |
| 青绸 | 织金凤纹绸，宋元之间，1994.292 |
| 缂丝地 | 缂丝补子，清 1800 年代后半，1916.1330 |
| 孔雀羽 | 孔雀羽线盘绣补子，清，1948.70 |
| 纯白，纯黑 | 不是实物：就是 #FFFFFF 和 #000000，没有纹理 |
| 新纸，书页 | 旧纸去掉黄色、提亮得到，不是实物，是估计 |

金的颜色按金的光学实测数据算，钻石按钻石的折射率算光路，不是调出来的。

这几件都是公版（CC0）。照片里有字有画有虫洞的地方不能用，空白处剪下来重新拼成大张。画上原有的题诗和印章去掉了，留出地方给你写。

## 材质库

`Library/` 是一份公开的材质库，App 直接读它，别的软件也可以读。`catalog.json` 是目录，每种材料一个文件夹：

- `material.json`：名字、颜色、字怎么落上去、出处和许可。每个数都标着依据：`measured` 照片里量的，`computed` 由物理数据算的，`reconstructed` 拼出来的，`estimated` 估计的。
- `base.jpg`：1536×2048 的照片，四边能接上。`height.jpg`：纤维的高低。

加一种材料就是加一个文件夹，再写进目录，不用改代码。格式的细节在 [Library/README.md](Library/README.md)。

### 自己加

在 App 里点「字」，材质那一排最后一格是「加」：

- **拍一张、从相册选**：圈一块干净的地方，App 去掉光照不匀，拼成四边能接上的底，配好看得清的字色。全在手机上算。
- **打开文件**：别人发来的 `.wordmaterial`，一个文件就是一份材质。长按自己的材质能分享出去。
- **用我的接口**：填一个 `https` 网址，App 向它 `POST {"prompt": "你写的描述", "model": "可空"}`，密钥放在 `Authorization: Bearer` 里。回一张图、一份材质，或者 `{"data": [{"b64_json" 或 "url"}]}` 都认。密钥存在系统钥匙串里，文章不会发出去。

### 给别的 App 用

- **快捷指令**：列出材质、导出材质、收进材质、用材质排一段字。
- **公开目录**：`Library/` 可以按网址直接读，只读。

没有服务器，也没有账号。

## 里面怎么分工

| 文件 | 管什么 |
| --- | --- |
| `Model.swift` | 有哪些卷：一段段字、每个字的编号、行间落笔与合拢、AI 改动的逐处比对 |
| `Layout.swift` `Board.swift` | 四种版式：避头尾、点号靠右上、引号和洋文转身；每一卷多长、画从哪里开始、点到了哪个字 |
| `Atlas.swift` `Photos.swift` | 字和照片送进显存 |
| `Brush.c` | 从字形里算出笔毛的走向：哪里先枯，哪里后枯。每个字只算一次 |
| `Matter.metal` | 铺卷子、落字：墨顺着纤维咬边，泥金有厚有薄，螺钿一片片拼 |
| `Craft.h` `Skins.swift` | 底怎么反光、十七种字的材质怎么一笔一笔做出来，和它们的清单 |
| `Relief.c` `Gem.c` | 量出每一笔的高低，把任何字切成钻石 |
| `PaperView.swift` | 镜头、手势、动画 |
| `Reader.swift` `Zip.swift` `Markup.swift` `Pdf.swift` | 认格式、认编码、取出字、分章 |
| `Tidy.swift` | 一键排版的规则，和怎么认章名 |
| `Shelf.swift` | 书架：一章章存取，排版和撤回 |
| `Maker.swift` `Workshop.swift` | 照片做成材质，和做材质的那张台子 |
| `Outside.swift` `Shortcuts.swift` | 玩家自己的接口，和快捷指令 |
| `Desk.swift` | 读、写、圈、升级、换宇宙 |
| `AI.swift` | 苹果的本机模型（Foundation Models）。文字不离开手机 |
| `Latin.swift` | 英文字体的清单，和每种中文字体配哪一种 |
| `Twin.swift` | 中英对照：拆开对照书、把两个版本的章和段对齐、把译文挂到原文那一段上 |
| `Universe.swift` | 字体的清单，和怎么读一份材质 |
| `WordApp.swift` | 印章和纸条。界面里没有玻璃 |

**写字的地方避开键盘**：正文排到屏幕的一半多一点就换行，下面留给远山，键盘升起来正好盖住山，不盖住字。

**省电**：全静下来就停止绘制，一帧都不画。等墨干的几秒里一秒画三十张，手机发热或开着低电量时最多六十张。

写的字存在手机的「文件」App 里：`纸.json` 是全部，`我写的字.md` 是只含你自己文字的成稿，`材质库` 里是自己加的材质。

## 开发

```
brew install xcodegen && xcodegen generate && open Word.xcodeproj
```

不碰苹果界面的部分（存取、旧纸升级、换着篇写、AI 的改动、发给接口的信、读书和排版）不用 Mac，在 Linux 上 `swift test` 就能测；材质库用 `python3 Tests/library.py` 查，笔毛用 `python3 Tests/brush.py` 查。

推送后 GitHub Actions 先在 Linux 上测这些，再在 Mac 上编译未签名 IPA，用模拟器看一遍长相、走一遍手势和键盘。提交说明带 `[发布]` 时，按 `VERSION` 和 `RELEASE_NOTES.md` 建一个 Release。加一种字体：把 `.ttf` 或 `.otf` 放进 `Sources/Fonts`，在 `faces` 里加一行，把许可文本放进 `Sources/Licenses`。只收允许随 App 分发的字体。

## 许可

随 App 附带的中文字体二十四种、英文字体十一种，许可全文都在 `Sources/Licenses`。苹方和圆体用系统自带的。

| 字体 | 来源 | 许可 | 改动 |
| --- | --- | --- | --- |
| 秋鸿楷、春风行楷（寒蝉书体·春秋） | [Warren2060/ChillCalligraphy](https://github.com/Warren2060/ChillCalligraphy) | OFL 1.1 | 无 |
| 灵飞清楷 | [gradetwo/lingfei](https://github.com/gradetwo/lingfei) | Arphic Public License | 无 |
| 多宝颜楷 | 自己做的：笔画底稿来自 [Make Me a Hanzi](https://github.com/skishore/makemeahanzi)（文鼎楷体），字架和粗细照唐《多宝塔碑》宋拓本学 | Arphic Public License | 每一笔都重新摆过、调过粗细，标点重画，改了名字。改动日期和说明也写在字体文件里 |
| 多宝颜楷补（生僻字） | [lxgw/LxgwWenKaiGB](https://github.com/lxgw/LxgwWenKaiGB) | OFL 1.1 | 照《多宝塔碑》改过笔形，改了名字，只留上面那款没有的字 |
| 兰亭集行 | 自己做的：笔画底稿来自 [Make Me a Hanzi](https://github.com/skishore/makemeahanzi)（文鼎楷体），墨迹照唐人摹《兰亭序》神龙本（公有领域），和台北國立故宮博物院的唐陸柬之《文賦》、宋拓《聖教序》（CC BY 4.0 @ www.npm.gov.tw） | Arphic Public License | 笔画骨架改成行书，照真迹的墨迹重写轮廓；真迹切过字、变过形、重新拼过 |
| 智永集草 | 自己做的：字形取自《草書智永千字文》（1937）和清石梁《草字彙》（日本国立国会图书馆数字馆藏 1101971、852857 至 852862，公有领域），四个残字另取自國立故宮博物院墨拓智永書真草千文（CC BY 4.0 @ www.npm.gov.tw） | 同左，出处见 [Licenses](Sources/Licenses/ZhiyongCao-Regular-来源.txt) | 切字、描边；帖上和字典里没有的，用现成的偏旁拼 |
| 三家体 | 自己做的可变字体：骨架来自 [Make Me a Hanzi](https://github.com/skishore/makemeahanzi)（文鼎楷体），写法学赵孟頫《行書右軍四事》（大都会艺术博物馆 1989.363.30，CC0）、《洛神賦》《膽巴碑》，颜真卿宋拓《多寶塔碑》，唐人摹《蘭亭序》神龙本（公有领域），另有台北國立故宮博物院藏《文賦》《聖教序》《赤壁二賦》（CC BY 4.0 @ www.npm.gov.tw，有改动） | Arphic Public License | 骨架、粗细、墨边都重写，三家连成一片可调 |
| 玄宗体 | [kaonashi-tyc/Zi-XuanZongTi](https://github.com/kaonashi-tyc/Zi-XuanZongTi) | OFL 1.1 | 只留毛笔写的 6763 个简体字，原文件里用宋体顶替的繁体字去掉了 |
| 夏行楷、悠然小楷（演示字体） | [maoken-fonts/slidefont](https://github.com/maoken-fonts/slidefont) | OFL 1.1 | 无 |
| 东坡行书 | [gradetwo/sushi](https://github.com/gradetwo/sushi) | Arphic Public License，西文 Bitstream Vera | 无 |
| 马善政毛笔、志莽行书、流江毛草、龙藏体、站酷快乐体、站酷庆科黄油体、滑油字、霞鹜漫黑 | [google/fonts](https://github.com/google/fonts) | OFL 1.1 | 无 |
| 站酷小薇体 | [google/fonts](https://github.com/google/fonts) | OFL 1.1 | 去掉了九个写坏的字：回圃圄圊崮徊痼蛔庭 |
| 霞鹜文楷 GB | [lxgw/LxgwWenKaiGB](https://github.com/lxgw/LxgwWenKaiGB) | OFL 1.1 | 无 |
| 印刷楷体 | 文鼎 PL 简中楷（AR PL KaitiM GB 2.11）和 [AR PL UKai CN](https://www.freedesktop.org/wiki/Software/CJKUnifonts/) 0.2 拼成 | Arphic Public License | 简体和标点用前一款，它没有的繁体、生僻字用后一款；逗号、句号这些挪到左下角；去掉英文，改了名字。拼的办法在 `tools/kaiti` |
| 朱雀仿宋 0.212 | [TrionesType/zhuque](https://github.com/TrionesType/zhuque) | OFL 1.1 | 原样 |
| 思源宋体（Noto Serif SC） | [google/fonts](https://github.com/google/fonts) | OFL 1.1 | 中等字重，只留常用的一万多个字 |
| EB Garamond（正、斜）、Italianno、Pinyon Script、Caveat、Cinzel、Courier Prime | [google/fonts](https://github.com/google/fonts) | OFL 1.1 | 只留拉丁字母，粗细定成一种 |
| IM Fell English、Uncial Antiqua、UnifrakturMaguntia | [google/fonts](https://github.com/google/fonts) | OFL 1.1 | 无 |
| Word English Sans | 由 [Source Sans 3](https://github.com/adobe-fonts/source-sans) 裁剪 | OFL 1.1 | 只留拉丁字母，按许可改了名 |

毛笔的墨法是看着黄庭坚《廉颇蔺相如传》（约 1095 年，[大都会博物馆](https://www.metmuseum.org/art/collection/search/39918)，公有领域）定的。

照片来自[克利夫兰艺术博物馆的开放馆藏](https://www.clevelandart.org/open-access)，CC0。自带的几篇古文都已进入公有领域。
