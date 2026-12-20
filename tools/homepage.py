# 生成主页 docs/index.html 和 docs/en.html（两页同一结构）。改文案改这里，然后运行 python3 tools/homepage.py
import os
DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs') + '/'
K = lambda s: f'<span class="kbd">{s}</span>'
DL = 'https://fanyi-updates.pages.dev/Fanyi.zip'
GH = 'https://github.com/tianyaphoto/fanyi'
SVG = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/></svg>'

# 每个功能：(画面, 标题, 快捷键或空, 说明)
ZH = dict(
  lang='zh-CN', file='index.html', page='zh', other='en.html', other_label='English',
  title='翻译神器 Fanyi：按一下，原地变成地道英文',
  desc='给用英语上班的中文母语者：在任何输入框里按一下快捷键，把中文或不地道的英文原地换成自然的英文；读英文时划词就翻译。用你自己的模型，认识你公司的术语。macOS，免费开源。',
  brand='翻译神器', nav=[('#features','功能'),('#trust','为什么放心'),('#install','安装')], nav_dl='下载',
  h1='选中，按一下，<br>原地变成地道英文。',
  lead='给每天用英语上班的中文母语者：写英文、读英文、开会、回消息，都在原来的窗口里完成。用你自己选的模型，认识你公司的术语。',
  dl='下载 macOS 版', src='查看源码',
  meta=f'免费开源（MIT）· 已通过苹果公证 · macOS 14 及以上 · Apple 芯片和 Intel 通用 · <a href="{GH}/releases">所有版本</a>',
  film_label='翻译神器宣传片：一分四十秒看完全部功能', sound='🔊 打开声音', film_note='1 分 40 秒看完全部功能 · 默认静音播放',
  f_eyebrow='功能', f_h='上班要用英文的地方，它都在', f_p='常驻菜单栏，不用切窗口、不用复制到网页。选一个场景看看。',
  tabs=[
    ('write','写英文','中文、中英混写、不地道的英文，按一下原地换成自然的英文，不会替你按发送。',[
      ('polish','一键改写',K('⌃⌥⌘T'),'在聊天框、邮件、文档里写完一段话按一下：中文译成英文，英文纠正拼写语法、改得自然简洁，直接替换原文。复制后按 '+K('⌃⌥⌘C')+' 也行。'),
      ('tone','看场合改语气','','Slack、Teams 里更口语，邮件里更正式，GitHub、Jira 里按技术写法。改了哪里看得见，一键撤回，或「更正式 / 更简短 / 更口语」再来一次。'),
      ('actions','改写动作',K('⌃⌥⌘A'),'按数字把这段话改成老板周报、Jira 工单、给 AI 的指令或正式邮件。动作和提示词都能自己加；你改过两次的用词，以后自动照用。'),
    ]),
    ('talk','回复与开会','先看懂对方要什么再回；开会有双语字幕，散会自动出纪要。',[
      ('reply','回复助手',K('⌃⌥⌘R'),'在 Slack、Teams 或邮件的回复框里按一下：先用中文告诉你对方要你做什么，你写几句中文要点，它起草英文回复放进输入框，不替你发送。'),
      ('captions','会议实时字幕',K('⌃⌥⌘M'),'把电脑播放的会议声音（可加上你的麦克风）转成文字，屏幕下方显示中英双语字幕。语音识别优先在本机完成。'),
      ('minutes','散会出纪要','','再按一次结束，记录自动保存，一键生成中文纪要：结论、待办、要跟进的问题。记录只存在你的电脑上。'),
    ]),
    ('read','读英文','任何 App 里选中就翻；单词给音标、释义、例句，句子直接给通顺的译文。',[
      ('context','划词翻译，结合语境',K('⌥D'),'选中文字点一下小图标或按快捷键。会读取所在的原句，先告诉你这个词在这句话里的具体意思。Chrome、VS Code、Google 文档都能取词。'),
      ('followup','翻译后接着问','','打开后浮窗底部多一个提问框：翻译了 RTO，接着问“RTO 一般怎么定”，围绕这次翻译连着问几轮。默认关闭。'),
      ('screenshot','截图翻译',K('⌥S'),'框选屏幕区域，本机识别文字再翻译；打开「看图翻译」后表格、公式、手写体效果更好。按 '+K('⌥A')+' 还能直接打字翻译。'),
      ('languages','16 种语言','','默认中英互译，可换成任意两种语言；勾上印尼语、马来语后这些语言也会被认准。要翻译的问题和指令只会被翻译，不会被回答。'),
    ]),
    ('docs','长文档','PDF、Word、Markdown 整篇翻译，术语全文统一。',[
      ('bilingual','长文对照','','Google 文档、幻灯片、表格里的长段落也能取词，译文逐段对照，可以折叠原文。'),
      ('document','整篇文档翻译','','把文件拖进窗口，先统一全文术语，再按段翻译。导出中英对照或只要译文的 Markdown、Word。命令行里 <code>fanyi doc 合同.pdf</code> 也行。'),
    ]),
    ('fit','术语与模型','同一个词在你们公司有固定说法；用哪个大模型你自己选。',[
      ('glossary','术语表与资料库','','每行一条「claim = 理赔」，命中必须照用；把项目文档、以前的译文加进资料库，在本机检索参考。按 App 和网址自动选文档、技术、学术、聊天、合同等翻译场景。'),
      ('services','翻译服务任你选','','Claude、OpenAI、DeepSeek、通义千问、AWS Bedrock、任何 OpenAI 兼容服务（Kimi、智谱、Ollama…），装了 Claude Code 可直接用 <code>claude -p</code>。Key 只存在本机。'),
    ]),
    ('more','学单词与效率','查过的词记下来复习；复制过的、常用的工具都接得上。',[
      ('vocab','生词本',K('⌥D'),'一键收藏单词和当时的原句、来源；同一个词查到第二次会提醒你。'),
      ('review','每天复习','','每天抽 5 个到期的词，从原句想起；也可以一键导出到 Anki。'),
      ('clipboard','剪贴板历史',K('⌃⌥⌘V'),'最近 10 条复制过的文字，可以搜索；点一条就粘贴到当前输入框。'),
      ('cli','右键菜单到命令行','','右键 → 服务、快捷指令、fanyi:// 链接、PopClip、Raycast；终端里 <code>pbpaste | fanyi polish</code>。'),
    ]),
  ],
  t_eyebrow='放心用', t_h='免费、开源，数据在你自己手里',
  cards=[('🔓','免费开源','MIT 许可，代码都在 GitHub。已通过苹果公证，双击就能打开。'),
         ('🔑','用你自己的模型','填你自己的 API Key，或直接用 Claude Code。Key 只保存在本机，不经过任何中转。'),
         ('💻','数据留在本机','生词本、历史、资料库都只存在你的电脑上；文字只发给你选的翻译服务。')],
  i_eyebrow='安装', i_h='一分钟装好',
  itabs=[('dl','直接下载'),('brew','Homebrew'),('build','自己编译')],
  i_dl=f'<ol class="steps"><li><div><h3>下载并解压</h3><p><a href="{DL}">下载 Fanyi.zip</a>，双击解压，把 Fanyi.app 拖进「应用程序」。</p></div></li><li><div><h3>打开</h3><p>已经过苹果公证，双击就能打开。它常驻在屏幕右上角的菜单栏。</p></div></li></ol>',
  i_brew='<pre><code>brew install --cask tianyaphoto/tap/fanyi</code></pre><p class="n">以后用 <code>brew upgrade</code> 更新；App 自己也会自动更新。</p>',
  i_build=f'<pre><code>brew install xcodegen\ngit clone {GH}.git\ncd fanyi && ./build.sh install</code></pre>',
  setup_h='第一次打开', setup=f'<ol class="steps"><li><div><h3>选翻译服务</h3><p>设置会自动打开。选一个服务，填 API Key 和模型名（DeepSeek 默认 deepseek-flash）；装了 Claude Code 可以直接用 <code>claude -p</code>，不用 Key。</p></div></li><li><div><h3>授予权限</h3><p>划词和一键改写要「辅助功能」，截图翻译和会议字幕要「屏幕录制」，会议字幕还要「语音识别」。设置「通用」页有跳转按钮。</p></div></li></ol>',
  svc_h='支持的翻译服务', svc=[('Claude API','填 API Key 和模型名'),('AWS Bedrock','通过 Bedrock 使用 Claude'),('Bedrock 网关','企业网关或代理，x-api-key 或 Bearer'),('OpenAI API','自己填模型名'),('DeepSeek','下拉选择，默认 deepseek-flash；不能看图'),('通义千问','阿里云百炼，自己填模型名'),('自定义','任何 OpenAI 兼容服务：Kimi、智谱、OpenRouter、Ollama'),('claude -p','调用本机 Claude Code，用你的 Claude 额度')],
  p_eyebrow='隐私', p_h='发出去的是什么，写清楚',
  faq=[('哪些只存在本机？','生词本、查词历史、资料库、API Key 都只保存在本机（API Key 是明文文件，只有你的账号能读写）。'),
       ('翻译时发出去什么？','要翻译或改写的文字、划词时读取到的原句、从资料库检索出的片段和命中的术语，只发给你选择的翻译服务，不会发给其他任何地方。改写的原文和结果只在内存里，退出即清除。'),
       ('检查更新会上报什么？','每天检查更新时报一下版本号，服务器只用它统计有多少台机器在用、各是什么版本；不保存 IP 地址（只留一个每月更换、无法还原的匿名指纹去重），不含翻译内容。关掉自动检查就不会发。'),
       ('有使用统计和闪退报告吗？','每天最多一条匿名使用统计（日期、版本、macOS 大版本、用的哪种翻译服务、翻译和改写各成功 / 失败几次、近 7 天用了几天）；闪退后下次启动发一条闪退报告（版本、系统版本、异常类型、出错位置）。都不含原文、译文、API Key、文件路径和设备编号；服务器不保存 IP，只按网络粗略记国家。在「设置 → 通用 → 隐私」里可以关掉。'),
       ('这个主页记录什么？','打开主页、点下载时，会记一笔是哪一页、从哪个网站来、大致国家（只留每天更换的匿名指纹，不保存 IP）。')],
  cta_h='写完按一下，就是地道英文', cta_p='免费开源，用你自己的模型。',
  foot='翻译神器 Fanyi · MIT License', issues='反馈问题',
)

EN = dict(
  lang='en', file='en.html', page='en', other='./', other_label='中文',
  title='Fanyi — press once, natural English in place',
  desc='For Chinese speakers who work in English: press one shortcut in any text field to turn Chinese or rough English into natural English, and select text to translate while reading. Uses your own model and glossary. macOS, free and open source.',
  brand='Fanyi', nav=[('#features','Features'),('#trust','Why trust it'),('#install','Install')], nav_dl='Download',
  h1='Press once.<br>Natural English, in place.',
  lead='For Chinese speakers who work in English every day: write, read, reply and follow meetings without leaving the window you are in. It uses the model you choose and follows your own glossary.',
  dl='Download for macOS', src='View source',
  meta=f'Free and open source (MIT) · Notarised by Apple · macOS 14+ · Apple silicon and Intel · The app\'s interface is in Chinese · <a href="{GH}/releases">All releases</a>',
  film_label='Fanyi product film: every feature in 1 minute 40 seconds', sound='🔊 Sound on', film_note='Every feature in 1:40 · Plays muted · The film is in Chinese',
  f_eyebrow='Features', f_h='Everywhere work makes you use English', f_p='It lives in the menu bar — no switching windows, no pasting into a web page. Pick a job to see it.',
  tabs=[
    ('write','Write','Chinese, mixed text or rough English becomes natural English, replaced right where you typed it. It never sends for you.',[
      ('polish','One-key polish',K('⌃⌥⌘T'),'Write in any chat box, email or doc and press once: Chinese becomes English, English gets its spelling and grammar fixed and reads naturally, and the result replaces your text. Or copy text and press '+K('⌃⌥⌘C')+'.'),
      ('tone','Fits the place','','More casual in Slack and Teams, more formal in email, technical on GitHub and Jira. See what changed, undo in one click, or try More formal / Shorter / More casual.'),
      ('actions','Rewrite actions',K('⌃⌥⌘A'),'Press a number to turn your text into a weekly update, a Jira ticket, a prompt for an AI agent or a formal email. Add your own; wording you correct twice is reused from then on.'),
    ]),
    ('talk','Replies & meetings','Understand what people want before you answer; bilingual captions in meetings, minutes when they end.',[
      ('reply','Reply assistant',K('⌃⌥⌘R'),'In a Slack, Teams or email reply box: it tells you in Chinese what is being asked, you jot points in Chinese, and it drafts the English reply into the box. It never sends.'),
      ('captions','Live meeting captions',K('⌃⌥⌘M'),'The audio your Mac plays (optionally plus your microphone) is transcribed and shown as bilingual captions at the bottom of the screen. Recognition runs on your Mac when it can.'),
      ('minutes','Minutes when it ends','','Press again to stop. The record is saved automatically, and one click gives Chinese minutes: decisions, to-dos, follow-ups. It stays on your Mac.'),
    ]),
    ('read','Read','Select text in any app; words get pronunciation, senses and examples, sentences get a fluent translation.',[
      ('context','Select to translate, in context',K('⌥D'),'Click the little icon or press the shortcut. It reads the surrounding sentence and first tells you what the word means right there. Works in Chrome, VS Code and Google Docs.'),
      ('followup','Ask a follow-up','','Turn it on and the popup gets a question box: translate “RTO”, then ask “how is an RTO usually set?” and keep going. Off by default.'),
      ('screenshot','Screenshot translation',K('⌥S'),'Drag a box; text is recognised on your Mac and translated. Vision mode helps with tables, formulas and handwriting. Press '+K('⌥A')+' to type and translate.'),
      ('languages','16 languages','','Chinese ⇄ English by default, or any two of 16. Indonesian and Malay are recognised properly. Questions and instructions are translated, never answered.'),
    ]),
    ('docs','Documents','Translate a whole PDF, Word or Markdown file with consistent terms.',[
      ('bilingual','Side-by-side reading','','Long passages from Google Docs, Slides and Sheets are translated paragraph by paragraph, with the original foldable.'),
      ('document','Whole-document translation','','Drop a file in: key terms are fixed first, then each paragraph is translated with your glossary. Export bilingual or translation-only Markdown or Word, or run <code>fanyi doc contract.pdf</code>.'),
    ]),
    ('fit','Glossary & models','Your company\'s names always come out the same way, with the model you choose.',[
      ('glossary','Glossary & knowledge base','','One “claim = 理赔” per line, always applied; add project docs and past translations, searched on your Mac. Scenes (docs, technical, academic, chat, contracts) are picked from the app and URL.'),
      ('services','Your choice of model','','Claude, OpenAI, DeepSeek, Qwen, AWS Bedrock or any OpenAI-compatible service (Kimi, Zhipu, Ollama…), or <code>claude -p</code> with Claude Code. Keys stay on your Mac.'),
    ]),
    ('more','Vocabulary & tools','Keep the words you look up, and plug into the tools you already use.',[
      ('vocab','Vocabulary book',K('⌥D'),'Save words with the sentence and document they came from; repeated lookups are flagged.'),
      ('review','Daily review','','Five due words a day, recalled from the original sentence; export to Anki.'),
      ('clipboard','Clipboard history',K('⌃⌥⌘V'),'The last 10 things you copied, searchable; click one to paste it into the current field.'),
      ('cli','From right-click to the CLI','','Services menu, Shortcuts, fanyi:// links, PopClip, Raycast, and <code>pbpaste | fanyi polish</code> in Terminal.'),
    ]),
  ],
  t_eyebrow='Why trust it', t_h='Free, open source, and your data stays yours',
  cards=[('🔓','Free and open source','MIT licensed, all the code is on GitHub. Notarised by Apple, so it opens with a double-click.'),
         ('🔑','Your own model','Use your own API key or Claude Code. Keys are stored on your Mac and never pass through a middleman.'),
         ('💻','Data stays on your Mac','Vocabulary, history and knowledge base live on your Mac; text goes only to the service you chose.')],
  i_eyebrow='Install', i_h='Ready in a minute',
  itabs=[('dl','Download'),('brew','Homebrew'),('build','Build it')],
  i_dl=f'<ol class="steps"><li><div><h3>Download and unzip</h3><p><a href="{DL}">Download Fanyi.zip</a>, unzip it and drag Fanyi.app into Applications.</p></div></li><li><div><h3>Open</h3><p>Notarised by Apple, so it opens with a double-click. It lives in the menu bar.</p></div></li></ol>',
  i_brew='<pre><code>brew install --cask tianyaphoto/tap/fanyi</code></pre><p class="n">Update with <code>brew upgrade</code>; the app also updates itself.</p>',
  i_build=f'<pre><code>brew install xcodegen\ngit clone {GH}.git\ncd fanyi && ./build.sh install</code></pre>',
  setup_h='First launch', setup='<ol class="steps"><li><div><h3>Pick a service</h3><p>Settings open automatically. Choose a service and paste its API key and a model name (DeepSeek defaults to deepseek-flash) — or use <code>claude -p</code> with Claude Code, no key needed.</p></div></li><li><div><h3>Grant permissions</h3><p>Accessibility for select-to-translate and polish; Screen Recording for screenshots and meeting captions, plus Speech Recognition for captions. Settings → General links to each.</p></div></li></ol>',
  svc_h='Supported services', svc=[('Claude API','API key and model name'),('AWS Bedrock','Claude via Bedrock'),('Bedrock gateway','Corporate gateway or proxy, x-api-key or Bearer'),('OpenAI API','Enter a model name'),('DeepSeek','Pick from the list, deepseek-flash by default; no vision'),('Qwen','Alibaba Cloud Model Studio; enter a model name'),('Custom','Any OpenAI-compatible service: Kimi, Zhipu, OpenRouter, Ollama'),('claude -p','Claude Code on your Mac, uses your Claude plan')],
  p_eyebrow='Privacy', p_h='Exactly what leaves your Mac',
  faq=[('What stays on my Mac?','Vocabulary, history, knowledge base and API keys (keys in a plaintext file readable only by your account).'),
       ('What is sent when I translate?','The text you translate or polish, the surrounding sentence and any retrieved reference passages and glossary hits go to the service you chose — nowhere else. Polish keeps your original and the result in memory only.'),
       ('What does the update check send?','The app version, used only to count active Macs per version. No IP is stored (just an anonymous fingerprint that rotates monthly and cannot be reversed), no translation content. Turn off automatic checks to stop it.'),
       ('Are there usage and crash reports?','At most one anonymous usage report a day (date, version, macOS major version, which kind of service, how many translations and polishes succeeded or failed, how many of the last 7 days it was used), and after a crash one report on next launch (version, macOS version, exception type, where it failed). Neither includes your text, results, API keys, file paths or any device identifier; no IP is stored, only a rough country. Turn both off in Settings → General → Privacy.'),
       ('What does this page record?','Opening it or clicking Download records which page, which site you came from and a rough country (only a fingerprint that rotates daily, no IP).')],
  cta_h='Write it, press once, send good English', cta_p='Free and open source, with the model you choose.',
  foot='Fanyi · MIT License', issues='Report an issue',
)

def page(c):
    o = []
    w = o.append
    w(f'''<!doctype html>
<html lang="{c['lang']}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{c['title']}</title>
<meta property="og:image" content="https://tianyaphoto.github.io/fanyi/assets/fanyi-film-poster.jpg">
<meta name="description" content="{c['desc']}">
<link rel="icon" type="image/png" href="assets/favicon.png">
<link rel="apple-touch-icon" href="assets/app-icon-256.png">
<link rel="stylesheet" href="assets/site.css">
</head>
<body>
<header class="top">
  <div class="wrap">
    <a class="brand" href="{'./' if c['page']=='zh' else 'en.html'}"><img class="logo" src="assets/favicon.png" width="30" height="30" alt="">{c['brand']}</a>
    <nav>
''')
    for h, t in c['nav']:
        w(f'      <a href="{h}" class="hide-s">{t}</a>\n')
    w(f'''      <a href="{c['other']}">{c['other_label']}</a>
      <a href="{GH}" class="hide-s">GitHub</a>
      <a class="btn btn-primary" href="{DL}">{c['nav_dl']}</a>
    </nav>
  </div>
</header>

<div class="wrap hero">
  <img class="hero-icon" src="assets/app-icon-256.png" width="76" height="76" alt="">
  <h1>{c['h1']}</h1>
  <p class="lead">{c['lead']}</p>
  <div class="actions">
    <a class="btn btn-primary" href="{DL}">{SVG}{c['dl']}</a>
    <a class="btn btn-ghost" href="{GH}">{c['src']}</a>
  </div>
  <div class="meta">{c['meta']}</div>
  <div class="film">
    <video id="film" src="assets/fanyi-film.mp4" poster="assets/fanyi-film-poster.jpg" autoplay muted loop playsinline preload="metadata" controls aria-label="{c['film_label']}"></video>
    <button class="film-sound" id="film-sound" type="button">{c['sound']}</button>
  </div>
  <p class="film-note">{c['film_note']}</p>
</div>

<section id="features" class="alt">
  <div class="wrap">
    <div class="head"><span class="eyebrow">{c['f_eyebrow']}</span><h2>{c['f_h']}</h2><p>{c['f_p']}</p></div>
    <div class="tabs" role="tablist">
''')
    for i, (tid, name, _, _) in enumerate(c['tabs']):
        w(f'      <button role="tab" id="tab-{tid}" aria-controls="p-{tid}" aria-selected="{str(i==0).lower()}"{"" if i==0 else " tabindex=\"-1\""}>{name}</button>\n')
    w('    </div>\n')
    for i, (tid, name, intro, feats) in enumerate(c['tabs']):
        first = feats[0]
        w(f'''    <div class="panel" role="tabpanel" id="p-{tid}" aria-labelledby="tab-{tid}"{"" if i==0 else " hidden"}>
      <div>
        <p class="panel-intro">{intro}</p>
        <div class="feats">
''')
        for j, (img, t, k, d) in enumerate(feats):
            w(f'          <button class="feat" type="button" data-img="assets/shots/{img}.jpg" aria-pressed="{str(j==0).lower()}"><b>{t} {k}</b><span class="d">{d}</span></button>\n')
        w(f'''        </div>
      </div>
      <figure class="stage"><img src="assets/shots/{first[0]}.jpg" width="1280" height="720" alt="{first[1]}"{" fetchpriority=\"high\"" if i==0 else " loading=\"lazy\""}><figcaption>{first[1]}</figcaption></figure>
    </div>
''')
    w(f'''  </div>
</section>

<section id="trust">
  <div class="wrap">
    <div class="head"><span class="eyebrow">{c['t_eyebrow']}</span><h2>{c['t_h']}</h2></div>
    <div class="cards">
''')
    for ic, t, d in c['cards']:
        w(f'      <div class="card"><div class="ic" aria-hidden="true">{ic}</div><h3>{t}</h3><p>{d}</p></div>\n')
    w(f'''    </div>
  </div>
</section>

<section id="install" class="alt">
  <div class="wrap">
    <div class="head"><span class="eyebrow">{c['i_eyebrow']}</span><h2>{c['i_h']}</h2></div>
    <div class="install">
      <div class="box">
        <div class="tabs" role="tablist">
''')
    for i, (tid, name) in enumerate(c['itabs']):
        w(f'          <button role="tab" id="tab-i-{tid}" aria-controls="p-i-{tid}" aria-selected="{str(i==0).lower()}"{"" if i==0 else " tabindex=\"-1\""}>{name}</button>\n')
    w('        </div>\n')
    for i, (tid, _) in enumerate(c['itabs']):
        w(f'        <div role="tabpanel" id="p-i-{tid}" aria-labelledby="tab-i-{tid}"{"" if i==0 else " hidden"}>{c["i_"+tid]}</div>\n')
    w(f'''        <h3>{c['setup_h']}</h3>
        {c['setup']}
      </div>
      <div class="box">
        <h3>{c['svc_h']}</h3>
        <table><tbody>
''')
    for a, b in c['svc']:
        w(f'          <tr><td>{a}</td><td>{b}</td></tr>\n')
    w(f'''        </tbody></table>
      </div>
    </div>
  </div>
</section>

<section id="privacy">
  <div class="wrap">
    <div class="head"><span class="eyebrow">{c['p_eyebrow']}</span><h2>{c['p_h']}</h2></div>
    <div class="faq">
''')
    for q, a in c['faq']:
        w(f'      <details><summary>{q}</summary><p>{a}</p></details>\n')
    w(f'''    </div>
  </div>
</section>

<section class="cta alt">
  <div class="wrap">
    <h2>{c['cta_h']}</h2>
    <p>{c['cta_p']}</p>
    <div class="actions">
      <a class="btn btn-primary" href="{DL}">{SVG}{c['dl']}</a>
      <a class="btn btn-ghost" href="{GH}">{c['src']}</a>
    </div>
  </div>
</section>

<footer>
  <div class="wrap">
    <span>{c['foot']}</span>
    <span><a href="{GH}">GitHub</a> · <a href="{GH}/issues">{c['issues']}</a> · <a href="{c['other']}">{c['other_label']}</a></span>
  </div>
</footer>
<script src="assets/site.js"></script>
<script>try{{navigator.sendBeacon('https://fanyi-updates.pages.dev/api/visit',JSON.stringify({{page:'{c['page']}',ref:document.referrer?new URL(document.referrer).hostname:''}}))}}catch(e){{}}</script>
</body>
</html>
''')
    open(DOCS + c['file'], 'w').write(''.join(o))

for c in (ZH, EN):
    page(c)
