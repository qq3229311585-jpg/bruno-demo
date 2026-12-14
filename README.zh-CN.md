# Bruno Demo

[English](README.md)

用 SwiftUI 写的 macOS 原生程序，设想 [Bruno](https://github.com/usebruno/bruno) 可以长成什么样。不是效果图，能真的发请求，也能打开 Bruno 项目。

![演示](docs/demo.gif)

> 非官方作品，与 Bruno 项目无关。界面目前只有简体中文。

## 主要想法

- **边打地址边上色：** 地址栏里的每个参数，和下面表格里那一行颜色相同。
- **上面文件夹，下面请求：** 各是一列平铺，不用一层层展开。
- **一行提示：** 保存、改名、删除都在地址栏下面的一条胶囊里完成。
- **AI 只提建议：** 先列出旧值和新值，点了才改，改了能撤销。
- **液态玻璃：** 只用在工具栏和标签上，内容区保持实底。

## 能做什么

支持参数、请求头、JSON / 文本 / 表单请求体，Bearer、用户名密码、API Key 认证，环境变量，响应、响应头和时间线，复制成 cURL / Java / JavaScript，标签、文件夹、项目和工作区，⌘Z 找回刚删的内容。

能打开 Bruno 项目（`.bru`、`.yml`），也能导入 Postman 和 OpenAPI 的 JSON。导入是**只读**的，不会改动电脑上原来的文件。

**和 Bruno 相比还没有：** 脚本、断言、测试、批量运行、Cookie 管理、GraphQL、gRPC、WebSocket，以及写回 Bruno 文件。正式工作请用 Bruno。

## 安装

需要 macOS 26 或更新，Apple 芯片。到 [Releases](../../releases) 下载压缩包，解压后拖进“应用程序”。程序没有经过苹果公证，第一次打开会被拦住：到“系统设置 → 隐私与安全性”点“仍要打开”。

## 自己编译

```bash
./build.sh
```

## AI 与隐私

AI 默认不开，要自己填 OpenAI 兼容的接口地址、模型和密码，密码存在系统钥匙串里。提问时会把当前项目、返回内容和打开的标签发给你填的接口；认证信息、Cookie 和像密码、token 的字段会先打码，但不保证全部识别，敏感数据请不要用。

## 致谢

Bruno 是 Anoop M D 的商标；小狗图标来自 OpenMoji（CC BY-SA 4.0）；透镜效果参考 liquid_glass_widgets（MIT）；字体是 JetBrains Mono（OFL 1.1）。代码由 Claude Code 编写，本仓库以 MIT 许可发布，以上内容除外。
