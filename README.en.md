<img src="docs/assets/app-icon-256.png" width="128" alt="Fanyi icon">

# Fanyi (翻译神器)

[中文](README.md) · **English**

**Press once. Natural English, in place.** For Chinese speakers who work in English every day: write your message in any chat box, email or document — Chinese, English or a mix — press `⌃⌥⌘T`, and it is replaced in place with natural English. Undo from the menu; turn on the diff panel in Settings to see what changed and switch tone. When reading, select text in any app to translate it; screenshots work too.

It uses the LLM you choose (DeepSeek, Claude API, AWS Bedrock, OpenAI, Qwen, any OpenAI-compatible service, or the Claude Code CLI on your Mac, `claude -p`), and your text only goes to that service. Add your own glossary and reference documents so it knows your company's terms. A three-step guide on first launch covers permission, model and a first rewrite.

> **Language note:** the app's interface is in Chinese. By default it translates between **English and Simplified Chinese**; in settings you can pick any two of 16 languages instead (Vietnamese ⇄ English, English ⇄ Korean, Japanese ⇄ Chinese …). One-key polish always produces English.

Homepage: <https://tianyaphoto.github.io/fanyi/en.html> · Download: [latest release](https://github.com/tianyaphoto/fanyi/releases/latest)

## Features

- **Select to translate**: select text in any app and a small icon appears next to the pointer; click it, or press `⌥D`.
- **Screenshot translation**: press `⌥S`, drag a box; text is recognised locally (Apple Vision) and translated. Optional "vision mode" sends the image itself to the model for tables, formulas and handwriting.
- **Input translation**: press `⌥A`, type, press Return.
- **Any two languages**: Simplified Chinese ⇄ English by default. In settings, choose a primary and a second language from 16 (Chinese, English, Japanese, Korean, Vietnamese, Thai, Indonesian, Malay, French, German, Spanish, Portuguese, Italian, Russian, Arabic …): each is translated into the other, and anything else goes into the primary language. The "→ language" chip in the popup overrides the target for one translation. Screenshot OCR follows the same languages.
- **Words with context**: looking up a word shows the macOS dictionary instantly, then an AI explanation of what the word means *in the sentence you selected it from*.
- **Translation scenes**: six built-in scenes — General, Document, Technical, Academic, Email & Chat, Contracts — each with its own rules (documents keep headings and lists; technical text keeps code, commands and identifiers; contracts translate *shall not* strictly). The scene is picked automatically from the current app, window title and URL (Google Docs → Document, GitHub → Technical, Slack → Chat …). Switch it in the popup, tell it to remember a site, edit the rules or add your own scenes.
- **Knowledge base and glossary**: add your docs, product notes or past translations (text, Markdown, PDF, Word, RTF, HTML); relevant passages are retrieved locally (BM25) and sent as reference. Glossary terms (`underwriting = 核保`) are always translated your way. The popup shows what was referenced.
- **One-key polish**: in any text field press `⌃⌥⌘T`. Fanyi selects all, copies, translates Chinese (or mixed text) into English or fixes English spelling and grammar, and pastes the result back — it never presses Return for you. `⌃⌥⌘C` polishes the clipboard and pastes the result into whichever field is focused when it finishes. British spelling by default (American optional), custom instructions, links and code kept verbatim.
- **Translates, never answers**: text to translate may be a question or an instruction ("What is the capital of China?"); it is translated, not answered. Fanyi decides word vs. sentence and target language locally, checks the output (language, questions kept as questions, length) and retries once if it doesn't look like a translation.
- **Vocabulary book and history**: save words with the sentence and document they came from; repeated lookups are flagged so you notice words worth learning.
- **Help me remember** (off by default): word lookups can add word parts, synonyms and how they differ, an antonym, collocations, easily confused words, and where you first met the word — every time, or from the third lookup of the same word.
- **Ask a follow-up** (off by default — turn it on in Settings → Translate): the translation popup gets a question box at the bottom, so you can keep asking the AI about what you just translated (translate "RTO", then ask "how is an RTO usually set?"), over several turns. It uses the LLM service you chose and sends the source, the translation and the earlier turns with each question; not available with System Translation. The conversation is not saved and is cleared when you translate something else.
- **Polish that fits where you write**: before rewriting, Fanyi looks at where you are typing. Slack, Teams, WeChat and Lark get a more casual tone, Mail, Outlook and Gmail a more formal one, and GitHub, GitLab, Jira, Linear, Xcode and VS Code a new technical tone. Matching uses the app name, bundle ID, window title or URL, and the lists can be edited or turned off in Settings → Polish. Polish also follows the tone and wording parts of the current translation scene, your glossary (your English spellings win) and relevant passages from your knowledge base. The diff panel shows which tone, scene and how many glossary terms were used.
- **Rewrite actions**: press `⌃⌥⌘A` for a menu next to the field, then a number (1–9) or a click, to turn the field's text into a prompt for an AI coding agent, a weekly update for your boss, a Jira ticket, a formal email, or a Chinese translation, replacing the original. The same actions are in the menu bar, and the diff panel's "Turn into" row reruns the original text with another action. Edit names, prompts, output language and knowledge-base use, or add your own, in Settings → Polish → Rewrite actions.
- **Learns your wording** (on by default): after a rewrite is pasted, Fanyi watches the field on your Mac for up to 5 minutes and notes the words you change before sending. When the same change happens twice, Settings → Polish suggests a "write B instead of A" rule; accepted rules are applied to later rewrites, and lightly edited results are used as examples of your style. Stored only on your Mac (polish-learning.json in the data folder); delete rules one by one or clear them all.
- **Reply assistant**: in a Slack, Teams or email reply box, press `⌃⌥⌘R`. Fanyi reads the conversation in the window (or use "Use clipboard" after copying it), tells you in Chinese what the other person wants, and drafts an English reply from your Chinese points and the tone you pick. It only says what is in your points. "Put in the box" pastes it back into the original field; it never sends. Needs Accessibility permission.
- **Live meeting captions**: press `⌃⌥⌘M` during a Zoom, Teams or Google Meet call. macOS speech recognition transcribes the audio your Mac plays and shows bilingual captions (original plus Chinese) at the bottom of the screen; optionally your microphone too. Press again to stop; the meeting window then makes Chinese minutes (summary, decisions, to-dos, follow-ups, key numbers), and the transcript is saved to the meetings folder in the data folder. Pick the language in Settings → Polish (English US / Singapore / UK / India, Chinese, Indonesian, Malay). Recognition runs on your Mac when the language supports it; translation and minutes use your translation service. Needs Screen Recording and Speech Recognition permission, plus Microphone for your own voice.
- **Whole-document translation**: menu → "整篇文档翻译…" (Translate a document). Drop in a PDF, Word, Markdown, plain-text, HTML or RTF file and it is translated paragraph by paragraph, shown side by side with progress. Before translating, Fanyi first collects the document's names and terms and fixes one translation for each (can be turned off), used together with your glossary and knowledge base in every paragraph so terms stay consistent. Short neighbouring paragraphs share one request and three requests run at once. Export a bilingual draft (original above, translation below) or translation only, as Markdown or Word. PDF line breaks are joined back into paragraphs; scanned PDFs need OCR first. This first version does not keep PDF layout and takes up to 300,000 characters. Also from Finder → right-click → Services → "用翻译神器翻译整篇文档", or `fanyi doc contract.pdf` in Terminal.
- **Southeast Asian reading (three languages)**: Settings → Translate → "还要读的语言" (Also read): tick Indonesian and Malay (or pick the Southeast Asia preset). Text in those languages is also translated into your primary language, and Fanyi now recognises which language it is locally instead of treating it as English, so prompts and checks use the real language. Writing is unchanged: Polish and the reply assistant still write English. Handy for reading Indonesian and Malaysian colleagues and OJK or BNM documents.
- **System-wide entry points and a command line**: select text in any app → right-click → Services → "用翻译神器翻译" (translate) or "用翻译神器改写成英文" (polish into English, result on the clipboard); two actions in the Shortcuts app; `fanyi://translate?text=…&to=en` and `fanyi://polish?text=…&action=weekly` links; after Settings → General → "安装 fanyi 命令" (install the fanyi command), `fanyi 这个需求下周上线`, `pbpaste | fanyi polish | pbcopy` or `fanyi polish --action weekly …` in Terminal, so Claude Code and scripts can use your glossary and rewrite rules too. Ready-made PopClip and Raycast setups are in [integrations](integrations). These need an LLM service (Apple's translation only works in the popup).
- **Clipboard history**: press `⌃⌥⌘V` for the last 10 things you copied, with search; click one (or press Return) to put it back on top of the clipboard and paste it into the current field. Kept in memory only and cleared on quit; items marked concealed by password managers are skipped; can be turned off in settings.
- **Google Docs** works too (its text is drawn on a canvas, so Fanyi copies the selection instead).
- **Long text**: a larger popup, collapsible source, paragraph-by-paragraph bilingual view; the popup is placed so it doesn't cover your selection.
- **New in 1.9**: after Polish replaces your text, a small panel (off by default — turn it on in Settings → Polish) shows what changed (removed in red, added in green) with one-click undo and tone options (more formal / shorter / more casual — or press the shortcut again to cycle); export vocabulary to Anki (via AnkiConnect, or a file to import); screenshot OCR straight to the clipboard (`⌥⇧S`); works without an API key using macOS's built-in on-device translation (macOS 15+); a light daily review of 5 due words plus simple stats.
- **Auto-update** via [Sparkle](https://sparkle-project.org/) (from 1.2). From 1.6 updates download in the background and install silently once you've been idle for 2 minutes (or on quit); turn off "auto download and install" in Settings to get a prompt instead. From 1.9 the update check goes through a small counting service (`cloudflare/`) that receives only the app version, to count active Macs per day: no IP is stored (only a salted fingerprint that rotates monthly), no translation content; if it is unreachable the app falls back to GitHub Pages. From 2.2 the app also sends at most one anonymous usage report a day (date, version, macOS major version, kind of service, translation and polish counts, days used in the last 7) and a crash report after a crash (version, macOS version, exception type, the crashed thread's stack: the app's own function addresses and system library function names). No text, keys, paths or device identifiers; no IP is stored, only a rough country from the network; turn off in Settings → General → Privacy.

## One-key polish in detail

- Before pasting, Fanyi checks you are still in the same app, window and field, that you didn't type or click while waiting, and that the clipboard wasn't replaced; otherwise it leaves the result on the clipboard for you to paste.
- In fields it can read (most native apps, Electron apps with accessibility enabled) it reads the whole field back after pasting and only reports success if it matches.
- Links, inline code and code blocks are replaced by placeholders and restored afterwards; a broken placeholder means nothing is written. Empty input, copy failures, network errors, more than 10,000 characters, or output that doesn't look like a rewrite leave your text untouched.
- One task at a time, 30-second timeout, cancel from the menu. A diagnostics log (last 250 steps, no text or keys) shows why something didn't paste.
- Uses the translation service you selected. With `claude -p` a rewrite takes 10–25 s; with an API it usually takes 1–2 s.

## Translation services

| Service | You need | Notes |
|---|---|---|
| Claude API | Claude API key, model name | Base URL can be changed. |
| AWS Bedrock (Claude) | Amazon Bedrock API key, model ID | Region + model ID with the `anthropic.` prefix. |
| Bedrock gateway (Claude) | Gateway URL, model ID, API key | Corporate gateway or proxy: `URL/model/{modelId}/invoke`, `x-api-key` or Bearer, extra headers. No SigV4 signing, no local AWS credentials. |
| OpenAI API | OpenAI API key, model name | Chat Completions. |
| DeepSeek | DeepSeek API key | Pick the model from a menu: `deepseek-flash` (default, fast) or `deepseek-v4-pro` (stronger). No vision. |
| Qwen (通义千问) | Alibaba Cloud Model Studio key, model name | OpenAI-compatible. |
| Custom (OpenAI-compatible) | URL and model | Kimi, Zhipu, OpenRouter, local Ollama (`http://localhost:11434/v1`, no key) … |
| claude -p | [Claude Code](https://claude.com/claude-code) installed and logged in, model name (e.g. `sonnet`) | No API key; uses your Claude plan. Runs with `--safe-mode` so your own CLAUDE.md and hooks don't leak into translations. |

API keys are stored per service in a plaintext file under `~/Library/Application Support/Fanyi/` (permissions 600, readable only by you; not encrypted, never bundled or committed), shared by translation and polish. HTTP redirects are never followed.

## Install

1. With Homebrew: `brew install --cask tianyaphoto/tap/fanyi`. Or download `Fanyi.zip` from the [latest release](https://github.com/tianyaphoto/fanyi/releases/latest), unzip, and drag `Fanyi.app` into Applications. Apple silicon and Intel; macOS 14 Sonoma or later.
2. It is signed with a Developer ID and notarised by Apple — just double-click to open. A speech-bubble icon with 「译」 appears in the menu bar and settings open on first launch.
3. Pick a translation service in settings and enter its key and a model name (no key needed for `claude -p`). DeepSeek has a model menu (deepseek-flash by default); for other services, use the model name from your provider.
4. Grant **Accessibility** (select-to-translate, one-key polish) and **Screen Recording** (screenshot translation) in System Settings → Privacy & Security; the settings window has shortcuts to both. Relaunch after granting Screen Recording.

## Default shortcuts

| Action | Shortcut |
|---|---|
| Translate selection | `⌥D` |
| Screenshot translation | `⌥S` |
| Input translation | `⌥A` |
| Polish current field | `⌃⌥⌘T` |
| Polish clipboard | `⌃⌥⌘C` |
| Clipboard history | `⌃⌥⌘V` |

All can be changed in Settings → Shortcuts.

## Tips

- **Can't read the selection in Chrome / VS Code**: "Enhanced capture" (on by default) turns on their accessibility support; if that still fails, "Compatibility mode" triggers the app's Copy command and restores your clipboard afterwards.
- **Dictionary language**: the dictionary shown depends on which dictionaries are enabled in the Dictionary app.
- **Permissions lost after switching builds**: a build signed with a different certificate counts as a different app to macOS; grant Accessibility and Screen Recording again.
- **Privacy**: vocabulary, history, knowledge base and keys stay on your Mac. The text you translate, the surrounding sentence and any retrieved reference passages are sent to the service you selected.

## Build from source

Requires Xcode (developed with Xcode 26.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/tianyaphoto/fanyi.git
cd fanyi
./build.sh install     # generate the project, build, install to /Applications and launch
```

`./build.sh` builds without installing. Release builds (Developer ID signing, notarisation, Sparkle appcast) are produced by `release.sh`; see the comments at the top of the script.

## License

[MIT](LICENSE)
