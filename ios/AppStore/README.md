# Hyperanchor в App Store

Всё, что нужно для карточки и для каждого обновления: тексты (их вставляют в App Store Connect как есть), ответы на анкеты,
заметки для ревьюера, скриншоты и порядок шагов. Скриншоты в `Screenshots/` — приложение на образцовых данных (`-uitest`) на
симуляторах нужных размеров: iPhone 17 (6.3″, 1206×2622) — обязательный слот «iPhone with Dynamic Island (medium display)»,
iPhone 17 Pro Max (6.9″, 1320×2868) — необязательный «large display», iPad Pro 13″ (2064×2752). Время 9:41, экраны: Today, Goals,
Speak, Week, Analytics и Today в тёмной теме; сняты с 1.0.1. Roadmap и Agent в приложении пока выключены (`Features` в
`App/Router.swift`) — ни в текстах, ни на снимках их нет.

Переснять (с каждой версией, где экраны изменились): запустить приложение с `-uitest -aiConsent yes -appearance light -tab
<страница>` (Speak — ещё `-speak`, снимок на 10–12-й секунде, когда вся фраза сказана и внизу «3 tasks in your list»), подождать
секунд пять, `xcrun simctl io <udid> screenshot`; строка состояния — `xcrun simctl status_bar <udid> override --time 9:41
--wifiBars 3 --cellularBars 4 --batteryState discharging --batteryLevel 100`. В углу снимка iPhone симулятор оставляет точку
4×4 px — закрасить. Загрузка — Media Manager версии (один файл за раз, до 10 МБ).

## Карточка (App Store Connect → App Information / Version)

| Поле | Значение |
|---|---|
| Name (≤30) | Hyperanchor — Daily Planner |
| Subtitle (≤30) | Own your day, week and month |
| Bundle ID | app.hyperanchor |
| SKU | hyperanchor-ios |
| Primary category | Productivity |
| Secondary category | Lifestyle |
| Price | Free |
| Support URL | https://hyperanchor.app/support |
| Marketing URL | https://hyperanchor.app |
| Privacy Policy URL | https://hyperanchor.app/privacy |
| Copyright | 2026 Hyperanchor |
| Age rating | 4+ (во всех вопросах анкеты — None / No: нет чата с людьми, нет открытого веба, нет рекламы, нет контента от других людей; AI только раскладывает слова самого человека) |

**Promotional text (≤170):**
Plan the day, set goals and take the steps toward them, and just say your tasks out loud. Free, no ads, the same tasks on iPhone, iPad and the web.

**Keywords (≤100):**
planner,to do,todo,tasks,daily,weekly,goals,focus,productivity,habit,calendar,schedule,voice

**What's New in 1.0.1 (≤4000)** — поле версии «What's New in This Version»; в описании выше поменялись абзацы SPEAK и
FOCUS:

- Speak adds your tasks right away. Your words show up as you talk, and when you tap Done the tasks land in your list. No extra step to review them.
- Focus is calmer and easier to use. Set a timer from 1 minute to 3 hours, and undo a task you finished by mistake.
- Settings are rebuilt. Your account comes first, Sign out is easy to find, and you can erase all your data while keeping your account.
- Drag a task to a new place in its day.
- Suggestions for the day: your goals' next steps and your habits, in one group.
- Gentle haptics when you add, finish and move things.
- Many fixes for the keyboard, larger text sizes, VoiceOver and iPad.

**Description:**

Hyperanchor is a calm, fast planner for your day, week and month — and for the goals they lead to.

TODAY
Write down what matters, check it off, move the rest to tomorrow with a swipe. Split a big task into parts and tick them off one by one. Tasks left open on earlier days wait for you in one tap.

SPEAK YOUR TASKS
Say what you need to do, and when, in your own words and in your own language. Your words show up as you talk, and when you tap Done they land in your list as tasks on their days. Typing or pasting works the same way, and one Undo takes them all back.

GOALS
Write down what you want to reach and by when. Each goal shows the days left and what you did for it week by week; reached goals go on a shelf of their own. Tasks can be steps towards a goal, and Plan with AI suggests the next ones.

FOCUS
One task at a time. Done lifts it away and the next one rises; Later sends it to the back. Set a timer from 1 minute to 3 hours, and jot down a stray thought without leaving.

WEEK AND MONTH
See the whole week day by day, and the month as a calendar with what's planned and what's done.

PROGRESS
What got done this week, month or year, day by day and by effort, a year of activity at a glance and what's still open, with a short AI summary when you want one.

EVERYWHERE YOU ARE
The same tasks on iPhone, iPad and hyperanchor.app. Changes you make offline are kept and sent when you're back online. A Today widget shows what's left at a glance. Connect Hyperanchor to Claude to ask about your tasks and goals there.

YOUR CHOICE ON AI
The AI features (Speak, size guesses, Plan with AI and the summary) ask before anything is sent, and the app works fully without them.

MADE TO FEEL RIGHT
Light and dark, Dynamic Type and VoiceOver, keyboard shortcuts on iPad, and a count of today's open tasks on the app icon if you want it.

Free. No ads. No tracking. Sign in with Apple or Google.

## App Privacy (анкета «Data Collection»)

Do you or your third-party partners collect data from this app? — **Yes**. Ни одна категория не используется для трекинга.

| Категория | Тип | Связано с пользователем | Цель |
|---|---|---|---|
| Contact Info | Name | Yes | App Functionality |
| Contact Info | Email Address | Yes | App Functionality |
| Identifiers | User ID | Yes | App Functionality |
| User Content | Other User Content (задачи; текст, который сортируется в задачи) | Yes | App Functionality |
| User Content | Audio Data (голос на экране Speak) | No | App Functionality |

Всё остальное — Not collected. Это совпадает с `PrivacyInfo.xcprivacy` в приложении и с Privacy Policy на сайте.

**Согласие на AI** (Guideline 5.1.2(i), для ответов выше и для ревьюера). В приложении четыре функции отправляют слова человека
сторонним AI: Size guesses — названия задач в Claude (Anthropic); Speak — запись и несколько последних названий задач в
OpenAI, текст в Claude; Plan with AI — название, заметка, срок и шаги цели в Claude; AI summary — числа периода и
названия задач в Claude. Ещё две — Obstacles on the Roadmap и Agent — пока только на сайте (`Features.roadmap` и
`Features.agent` в приложении выключены, их строк в вопросе нет). До первой отправки приложение спрашивает (лист «Allow AI features?» после входа; то же — при
нажатии Speak, Summarize или Plan with AI, пока AI выключен): что уходит, кому и зачем, ссылка на Privacy Policy, Allow
и Not now. Без согласия ничего не уходит, даже догадки размеров в фоне; приложение работает без AI. Ответ меняют в
Settings → AI features. Тот же вопрос задаёт сайт, где к ним добавляются Obstacles и Agent.

**Экран Speak — что куда уходит** (для ответов выше и для вопросов ревьюера):

- Speak открывается только после согласия на AI (см. выше): до него не пишется и не уходит ничего. Первый раз iOS спрашивает
  микрофон и распознавание речи.
- Пока человек говорит, каждая фраза после паузы уходит на наш сервер записью (`POST /api/voice/speak`); запись есть только в
  памяти и во временном файле. Сервер ничего не сохраняет: запись проходит дальше в OpenAI (speech-to-text) вместе с несколькими
  последними названиями задач (подсказка для слов), обратно приходит только текст. Провайдеру не передаются ни имя, ни ID, ни
  email — поэтому Audio Data «not linked». Версия 1.0 отправляла всю запись после Done (`/api/voice/transcribe`,
  `/api/tasks/parse` — на сервере они остаются, пока ею пользуются).
- Слова, которые видны по ходу речи, пишет Apple Speech на самом устройстве (`requiresOnDeviceRecognition`), на языках, которые
  оно умеет без сети; Apple речь не получает. Этот текст уходит с записью на наш сервер как подсказка.
- Текст (расшифровка или набранное вручную) сервер передаёт в Anthropic (Claude), который раскладывает его на задачи. Сохраняются
  только задачи — это Other User Content; лишние человек отменяет одним Undo.
- Почему Audio Data всё же «collected»: по определению Apple данные собраны, если они доступны вам или партнёрам
  дольше, чем нужно для ответа на запрос. API-провайдеры хранят содержимое запросов ограниченное время для контроля
  злоупотреблений (и не обучают на нём модели). Если для ключа OpenAI включено zero data retention, Audio Data можно
  отметить как Not collected.
- Если на сервере нет расшифровки (нет ключа OpenAI), слова для задач тоже пишет Apple Speech — на устройстве, где это
  возможно, иначе на серверах Apple; это обработка Apple, разработчик записи не получает.
- Громкость и спектр для шара считаются на устройстве; с записью уходит только её длина и сколько секунд звучал голос.
  Расход ИИ сервер считает в токенах, без слов.
- Разрешения: микрофон (`NSMicrophoneUsageDescription`) и распознавание речи (`NSSpeechRecognitionUsageDescription`, для слов
  по ходу речи; без него Speak работает, слова просто не видны).

## Export Compliance

`ITSAppUsesNonExemptEncryption = NO` уже в Info.plist — вопросов про шифрование при загрузке не будет.

## App Review Information

- Sign-in required: **No** (в форме просят логин и пароль, а вход — через Apple или Google).
- Contact: имя, телефон и email человека, с которым Apple свяжется при вопросах.

**Notes (≤4000), версия 1.0.1** — обновлять с каждой версией: первый раздел и пути в приложении:

```text
Hello,

Thank you for reviewing this update to Hyperanchor. Version 1.0 was approved on December 21, 2026.

1. What is new in 1.0.1
- Speak adds tasks right away. The words show up as the person talks and the tasks go straight to the list, with no review step. One Undo takes them back.
- Focus has a timer from 1 minute to 3 hours, and a task finished by mistake can be undone.
- Settings are rebuilt. "Erase all data…" is new: it deletes every task, goal and summary and keeps the account.
- Tasks can be dragged to a new place in the day, and the day suggests goal steps and habits in one group.
- The AI features, who receives what, and the consent question are the same as in 1.0. Speak now sends each phrase at a pause instead of the whole recording at the end.

2. Purpose and audience
Hyperanchor is a personal day planner for anyone who wants calmer, more focused days. Every task belongs to a day, so each day stays short and realistic. People can also set goals and get small weekly steps toward them, add tasks by saying them out loud, and see their progress in Analytics. The same account works on iPhone, iPad and the web (hyperanchor.app), which is why sign-in is needed: the plan stays in sync.

3. Setup and main features
No demo account or sample files are needed. "Continue with Apple" (any Apple ID) or "Continue with Google" creates a new, empty account, and "Try it with three examples" on the welcome screen adds sample tasks. On iPad the menu is the sidebar.
- AI consent: right after the first sign-in, "Allow AI features?" lists what each feature sends and to whom. Nothing is sent until the person taps Allow, the app works fully without it, and Settings > AI features changes it later.
- Tasks: type in "New task" and press Return. Tap the circle or swipe right to complete a task, swipe left to move it to tomorrow, touch and hold for more actions. Day, Week and Month are at the top.
- Speak: with "New task" empty, tap the round button next to it (on iPad, "Speak" at the top of the list). Allow the microphone and speech recognition, speak and tap Done.
- Goals: Menu (top left) > Goals > +. Name the goal, turn on "Plan with AI" and tap Save. Suggested steps appear on the goal's page and in Tasks under "Suggested for today", and one tap adds a step.
- Analytics: Menu > Analytics. The star button at the top right, then "Summarize", writes an optional AI summary.
- Account deletion: the round button with your initials at the bottom of the menu opens Settings. Then your name > Delete account… > Delete for good, and confirm with Apple. This permanently deletes the account and all its data and revokes Sign in with Apple.

4. External services
- Sign in with Apple and Google Sign-In, for signing in.
- OpenAI speech-to-text turns a Speak recording into text. Hyperanchor does not keep the recording. The words shown while the person talks are written down on the device by Apple's speech recognition.
- Anthropic's Claude turns the text into tasks, estimates task sizes, suggests steps for goals and writes the summary.
- Vercel hosts the website and API, and Supabase (PostgreSQL) stores accounts and tasks.
- Optional: Settings > Hyperanchor in Claude connects a person's own account to Claude (claude.ai), only with their approval.
The AI features are free, with a daily allowance per person. The iOS app has no third-party SDKs and no ads, analytics or tracking.

5. Other
The app works the same in every country where it is available, and its interface is in English. It is not offered in mainland China. No regulated industry, no third-party material, no In-App Purchases or subscriptions: the app is completely free.

Privacy Policy: https://hyperanchor.app/privacy
Terms of Use: https://hyperanchor.app/terms
Support: https://hyperanchor.app/support (support@hyperanchor.app)

Best regards,
Pete Zelinsky
```

## Порядок шагов

1. **Сервер** (сделано): вход для приложения работает на hyperanchor.app (`/api/auth/mobile`).
2. **Ключ Sign in with Apple** (нужен для отзыва доступа при удалении аккаунта — требование 5.1.1(v)):
   developer.apple.com → Certificates, Identifiers & Profiles → Keys → «+» → Sign in with Apple → Configure →
   Primary App ID `app.hyperanchor` → Continue → Register → скачать `.p8` (скачивается один раз).
   В Vercel → Settings → Environment Variables (Production) добавить: `APPLE_TEAM_ID = 68NMPH3BZ4`,
   `APPLE_KEY_ID` = Key ID ключа, `APPLE_PRIVATE_KEY` = содержимое `.p8`. Затем Redeploy.
3. **Вход через Google** (iOS-клиент): Google Cloud Console → проект с веб-клиентом сайта (номер 531124428771) →
   APIs & Services → Credentials → Create Credentials → OAuth client ID → iOS, Bundle ID `app.hyperanchor`,
   Team ID `68NMPH3BZ4`. Его Client ID — в `GOOGLE_IOS_CLIENT_ID` в `ios/Config/App.xcconfig` (он не секрет: лежит
   внутри приложения) и в Vercel (Production), затем Redeploy. Экран OAuth consent должен быть «In production».
4. **Почта поддержки**: `support@hyperanchor.app` (Support URL, Terms) и `privacy@hyperanchor.app` (Privacy Policy)
   должны принимать письма. 19 декабря у домена не было MX-записей — письма отскакивали. Пересылка: например,
   ImprovMX — две MX-записи и SPF (TXT) в DNS домена в Vercel (Domains → hyperanchor.app), пересылка на свою почту;
   проверить, что письмо доходит.
5. **App Store Connect** → Apps → «+» → New App: iOS, имя и SKU из таблицы, Bundle ID `app.hyperanchor`.
6. **Сборка**. Нужен Metal Toolchain (без него не соберётся шейдер кольца у Summarize, и архив упадёт): Xcode →
   Settings → Components → Metal Toolchain → Get или `xcodebuild -downloadComponent MetalToolchain` (на этом Mac
   стоит с 19 декабря). Team ID (`HA_DEVELOPMENT_TEAM`) уже в `ios/Config/App.xcconfig`; в Xcode → Settings → Accounts
   должен быть Apple ID этой команды. Сайт и сервер с этой веткой должны быть уже выкачены на hyperanchor.app
   (согласие на AI для Agent на сайте, тексты согласия, Privacy Policy). Кнопка Google на экране входа есть всегда,
   поэтому шаг 3 обязателен до отправки: без `GOOGLE_IOS_CLIENT_ID` она показывает ошибку, и ревьюер это увидит.
   В Xcode схема Hyperanchor, устройство «Any iOS Device (arm64)» → Product → Archive →
   Distribute App → App Store Connect → Upload. Номер сборки (`CURRENT_PROJECT_VERSION`) для каждой следующей
   загрузки увеличивать на 1.
7. **TestFlight**: сборка появится через 10–30 минут; поставить себе через приложение TestFlight и пройти вход,
   добавление задачи, удаление аккаунта.
8. **Карточка**: тексты и скриншоты из этого файла (6.9″ iPhone и 13″ iPad), App Privacy, возраст, цена.
9. **Submit for Review**. Проверка обычно занимает 1–2 дня.
