# Bruno Demo

[简体中文](README.zh-CN.md)

An unofficial, native macOS take on what [Bruno](https://github.com/usebruno/bruno) could look like. It is a working app written in SwiftUI, not a mockup: it sends real requests and opens Bruno collections.

![Typing a URL, sending it, saving and asking the assistant](docs/demo.gif)

> Not affiliated with or endorsed by the Bruno project. The interface is currently in Simplified Chinese only.

## Ideas worth a look

- **Query parameters are coloured as you type.** Each parameter in the address bar has the same colour as its row in the table below.
- **Folders on top, requests below.** One flat list each, instead of a nested tree.
- **One-line prompts.** Saving, renaming and deleting happen in a single capsule under the address bar instead of a dialog with a title, a paragraph and buttons.
- **Assistant that proposes edits.** It shows old and new values and changes nothing until you accept. Every change can be undone.
- **Liquid Glass** for toolbars and tabs; content areas stay solid.

| | |
|---|---|
| ![Dark](docs/dark.png) | ![Light, with the assistant](docs/light.png) |
| ![Saving a new request](docs/save.png) | ![Assistant proposing a change](docs/ai.png) |

## What works

Requests with query, headers, JSON, text and form bodies; Bearer, Basic and API key auth; environments with `{{variables}}`; response, headers and timeline; copy as cURL, Java or JavaScript; tabs, folders, projects and workspaces; `⌘Z` to bring back deleted items.

It opens Bruno collections (`.bru` and `.yml`) and imports Postman and OpenAPI JSON. Import is **read-only**: your files on disk are never modified, and changes stay inside this app.

**Missing compared with Bruno:** scripts, assertions, tests, the collection runner, cookies management, GraphQL, gRPC, WebSocket, and writing back to Bruno files. Use Bruno for real work.

## Install

Requires macOS 26 or later on Apple silicon. Download the zip from [Releases](../../releases) and move the app to Applications. It is not notarized, so macOS blocks the first launch: open System Settings → Privacy & Security and choose Open Anyway.

## Build

Needs the Xcode command line tools with the macOS 26 SDK and the Metal toolchain.

```bash
./build.sh
```

The app ends up in `build/`.

## Assistant and privacy

The assistant is optional and off until you enter an OpenAI-compatible endpoint, a model name and a key. The key is stored in the macOS Keychain. When you ask something, the current project, its responses and open tabs are sent to that endpoint. Auth values, cookies and fields that look like passwords or tokens are masked first; masking is best effort, so avoid it with sensitive data.

Requests and chats are stored locally in `~/Library/Application Support/Bruno Demo`.

## Credits

- Bruno is a trademark held by Anoop M D. The dog is from [OpenMoji](https://openmoji.org/library/emoji-1F436/), CC BY-SA 4.0.
- Lens shader based on [liquid_glass_widgets](https://github.com/sdegenaar/liquid_glass_widgets), MIT.
- [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), SIL OFL 1.1.

Designed by the repository owner through many rounds of use and feedback; the code was written with Claude Code. MIT licensed, except for the items above.
