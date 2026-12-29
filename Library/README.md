# Word 材质库

这里就是 App 里装着的材质库，也是一份公开目录：任何程序都能按网址读，只读，不用密钥。

```
https://raw.githubusercontent.com/alicelikeeat/word/<版本，例如 v0.6>/Library/catalog.json
```

`catalog.json` 列出每一份的 `id`、名字、许可和 `material.json` 的位置；图和 `material.json` 在同一个文件夹里。

## 一份材质

| 文件 | 内容 |
| --- | --- |
| `material.json` | 名字、颜色、写法、来源、许可 |
| `base.jpg` | 底，1536×2048，sRGB，四边能接上 |
| `height.jpg` | 纤维的高低，1536×2048，灰度，128 是平的 |

`look` 里的每个值写成 `{"value": …, "evidence": …, "note": …}`。`evidence` 说明依据：`measured` 实测，`computed` 由数据算出，`reconstructed` 由照片拼出，`estimated` 估计。

- `base`、`text`、`mine`、`note`：底、正文、自己写的字、批注的颜色，0 到 255
- `write_style`：`ink` 墨，`gold` 泥金，`shell` 螺钿，`press` 新墨
- `pure`：是 `true` 就只有一个颜色，不加纹理、不加明暗
- `depth`：墨有多实，0 到 1
- `painting`、`painting_strength`：画落在上面的颜色和深浅

## 一个文件就是一份

`.wordmaterial` 是一个 JSON 文件：`material.json` 的全部内容，再加一项

```json
"files": { "base.jpg": "<base64>", "height.jpg": "<base64>" }
```

App 收到时只认上面这些项，图会重新存一遍，`source.license` 必须写。尺寸不是 1536×2048 的，当成照片重新做一遍。

## 照片从哪里来

自带的照片都来自克利夫兰艺术博物馆的公版藏品（CC0-1.0），每一份的 `source` 写着藏品号和网址。
