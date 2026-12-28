# Hyperanchor в App Store

Всё, что нужно для карточки и для каждого обновления: тексты (их вставляют в App Store Connect как есть), ответы на анкеты,
заметки для ревьюера, скриншоты и порядок шагов.

Скриншоты в `Screenshots/` собраны для 1.1 (28 декабря 2026) как витрина: чёрная, белая, чёрная, белая, на каждой заголовок в два-три слова, тихая
строка под ним и устройство с одним экраном. Восемь по порядку: Just say it (Speak), It’s planned (Today), One thing at a time (Focus), Too big?
Split it (части большой задачи), One tick a day (цель по дням), All goals. One road (Roadmap), It notices for you (Agent), Your week at a glance
(Analytics). Первые три видны в поиске и вместе говорят, что делает приложение. Три размера: iPhone 6.9″ (1320×2868), iPhone 6.3″ (1206×2622,
обязательный слот «iPhone with Dynamic Island (medium display)») и iPad Pro 13″ (2064×2752); JPEG без альфа-канала: PNG с ним App Store Connect не
берёт. Загрузка — Media Manager версии (один файл за раз, до 10 МБ).

Переснять (с каждой версией, где экраны изменились): запустить приложение с `-demo -aiConsent yes -today <сегодня> -lang en -appearance light|dark
-tab <страница>` (для агента `-finding full`, для Speak `-speak` и снимок на 9-й секунде, для аналитики день в конце недели), подождать секунд пять,
`xcrun simctl io <udid> screenshot`; строка состояния — `xcrun simctl status_bar <udid> override --time 9:41 --wifiBars 3 --cellularBars 4
--batteryState discharging --batteryLevel 100`. На iPad в строке состояния видна дата, поэтому `-today` там настоящее. На витрине в дне мало задач и нет
«Earlier»: лишние задачи образца на время съёмки убраны.

## Карточка (App Store Connect → App Information / Version)

| Поле | Значение |
|---|---|
| Name (≤30) | Hyperanchor |
| Subtitle (≤30) | Daily planner, tasks and goals |
| Bundle ID | app.hyperanchor |
| SKU | hyperanchor-ios |
| Primary category | Productivity |
| Secondary category | Lifestyle |
| Price | Free |
| Support URL | https://hyperanchor.app/support |
| Marketing URL | https://hyperanchor.app |
| Privacy Policy URL | https://hyperanchor.app/privacy |
| Copyright | 2026 Hyperanchor |
| Age rating | 13+ (так решил владелец 29 декабря 2026: в Terms сайта минимум 13 лет; посчитанный рейтинг 4+, в последнем шаге анкеты «Override to Higher Age Rating». Во всех вопросах анкеты — None / No: нет чата с людьми, нет открытого веба, нет рекламы, нет контента от других людей; AI работает только с задачами и целями самого человека: раскладывает сказанное и, когда попросят, пишет план) |

**Promotional text (≤170):**
New: tasks that repeat, meetings from your calendar, and an Agent that notices what you miss. Say your day out loud, and it is planned. Free, with no ads.

**Keywords (≤100):**
todo,list,weekly,focus,timer,adhd,habit,tracker,calendar,schedule,voice,reminder,routine,agenda,ai

**What's New in 1.1 (≤4000)** — поле версии «What's New in This Version»:

The biggest update yet: tasks that repeat, meetings from your calendar, and an Agent that notices what you miss.

REPEAT
Any task can come back every day, on the days of the week you pick, or once a month. You can also just write "Take out the trash every Monday". Miss a day, and nothing piles up.

YOUR CALENDAR
Meetings from the calendars on your iPhone or iPad (Apple, Google, Outlook) can stand right above the tasks of the day. Turn it on in Settings. They are read on your device and sent nowhere.

SEARCH
Find any task by its words, on any day. On iPhone, tap "Today" at the top, then Search. On iPad, tap the magnifier in the sidebar.

AGENT
The Agent looks at your days and tells you what it sees, one thing at a time: a goal that went quiet, a day that is too full, something you keep putting off. Say yes, and it is done. You can also ask it to plan tomorrow or the whole week. One Undo takes it all back.

GOALS DAY BY DAY
Some goals are one small thing every day. Pick 30 days, 100 days or your own number, and the days of the week. Tick them off one by one. A day you miss moves to the end.

ROADMAP
All your goals on one road, right beside Goals. Open a goal to see its route: the next step, the steps after it and when you may arrive.

FOCUS
The timer is now a simple disc that empties as time goes by. Set any length from 1 minute to 3 hours, and add 5 more minutes when you need them. It is also on your Lock Screen and in the Dynamic Island.

REMINDERS
In the morning, the day ahead. In the evening, what is still open. And a note before a task with a time in it, like "Dentist at 10:00". All of them are off until you turn them on.

ALSO NEW
A simple menu at the bottom with four pages. A calm, dark Speak that opens at once. The app in Russian, Polish and Belarusian. The same new look on iPad.

Ideas and questions are welcome at support@hyperanchor.app.

**What's New in 1.0.1** — так вышла прошлая версия, для истории:

- Speak adds your tasks right away. Your words show up as you talk, and when you tap Done the tasks land in your list. No extra step to review them.
- Focus is calmer and easier to use. Set a timer from 1 minute to 3 hours, and undo a task you finished by mistake.
- Settings are rebuilt. Your account comes first, Sign out is easy to find, and you can erase all your data while keeping your account.
- Drag a task to a new place in its day.
- Suggestions for the day: your goals' next steps and your habits, in one group.
- Gentle haptics when you add, finish and move things.
- Many fixes for the keyboard, larger text sizes, VoiceOver and iPad.

**Description:**

An anchor for your day.

Hyperanchor is a calm planner for people with ADHD, for anyone who wants to stick to a plan at last, and for days that keep drifting away. Plan your day, your week and your month, and the goals they lead to.

JUST SAY IT
Talk the way you think: "Buy oat milk today, call the dentist tomorrow, and on Friday book the tickets." Your words turn into tasks, each one on its own day. One Undo takes them all back.

YOUR DAY
Write down what matters, check it off, and move the rest to tomorrow with a swipe. What was left on earlier days waits for you, and one tap brings it to today. Nothing piles up on you.

ONE THING AT A TIME
Focus shows a single task and a timer you read at a glance: a disc that empties as time goes by. Tap Done, and the next task rises. Tap Later, and it goes to the back. From 1 minute to 3 hours, on your Lock Screen and in the Dynamic Island too.

TOO BIG? SPLIT IT
When a task is too big to begin, Hyperanchor offers to split it into parts. The first one is easy to do right now.

TASKS THAT REPEAT
Every day, on the days of the week you pick, or once a month. Write "Water the plants every Friday", and it is set.

YOUR CALENDAR
Meetings from the calendars on your iPhone or iPad (Apple, Google, Outlook) can stand right above the tasks of the day. They are read on your device and sent nowhere.

GOALS
Write down what you want to reach, as many goals as you need. Take a goal step by step, or tick off one day at a time: 30 days, 100 days or your own number. The goals you reach get a shelf of their own.

ALL GOALS, ONE ROAD
The Roadmap shows where your goals are going. Each one has its own route: the next step, the steps after it, when you may arrive and what could get in the way.

AN AGENT THAT NOTICES
A goal that went quiet, a day that is too full, something you keep putting off: the Agent sees it, tells you one thing at a time, and does it when you say yes. Ask it to plan tomorrow or the whole week, and give it rules to keep to. One Undo takes everything back.

QUIET REMINDERS
The day ahead in the morning, what is still open in the evening, and a note before a task with a time in it. All of them are off until you turn them on.

WEEK, MONTH AND SEARCH
See the whole week day by day, and the month as a calendar of what is planned and what is done. Find any task by its words.

YOUR PROGRESS
What got done this week, month or year, day by day and by effort, with a short AI summary when you want one.

ON EVERY SCREEN
The same tasks on iPhone, on iPad and on the web at hyperanchor.app. What you change offline is kept and sent when you are back online. A widget shows what is left today. You can also connect Hyperanchor to your AI chat and ask about your tasks and goals there.

YOUR CHOICE ON AI
These features use AI: Speak, size guesses, Plan with AI, the AI summary, plans by the Agent and obstacles on the Roadmap. The app asks you before anything is sent. Say no, and everything else still works.

MADE WITH CARE
Light and dark, Dynamic Type and VoiceOver, keyboard shortcuts on iPad. In English, Russian, Polish and Belarusian.

Free. No ads. No tracking. Sign in with Apple or Google.

Hyperanchor is a planner, not a medical product.

## App Privacy (анкета «Data Collection»)

Do you or your third-party partners collect data from this app? — **Yes**. Ни одна категория не используется для трекинга.

| Категория | Тип | Связано с пользователем | Цель |
|---|---|---|---|
| Contact Info | Name | Yes | App Functionality |
| Contact Info | Email Address | Yes | App Functionality |
| Identifiers | User ID | Yes | App Functionality |
| User Content | Other User Content (задачи и цели; текст, который сортируется в задачи; просьбы к Agent и его правила) | Yes | App Functionality |
| User Content | Audio Data (голос на экране Speak) | No | App Functionality |

Всё остальное — Not collected. Это совпадает с `PrivacyInfo.xcprivacy` в приложении и с Privacy Policy на сайте.

**Согласие на AI** (Guideline 5.1.2(i), для ответов выше и для ревьюера). В приложении шесть функций отправляют слова человека
сторонним AI: Size guesses — названия задач в Claude (Anthropic); Speak — запись и несколько последних названий задач в
OpenAI, текст в Claude; Plan with AI — название, заметка, срок и шаги цели в Claude; AI summary — числа периода и
названия задач в Claude; Obstacles on the Roadmap — цели с заметками, сроками и шагами и сколько задач в неделях, в
Claude; Agent — по просьбе спланировать: сама просьба, задачи, цели и его правила, в Claude. До первой отправки приложение
спрашивает (лист «Allow AI features?» после входа; то же — при нажатии Speak, Summarize, Plan with AI или просьбе к Agent,
пока AI выключен): что уходит, кому и зачем, ссылка на Privacy Policy, Allow и Not now. Кто разрешил AI в 1.0.1 или раньше,
того о двух новых спрашивают отдельно, до первой отправки: «Mark obstacles on the Roadmap?» и «Let the Agent plan?». Без
согласия ничего не уходит, даже догадки размеров в фоне; приложение работает без AI. Ответ меняют в Profile → AI features
(iPad: Settings → AI features). Тот же вопрос задаёт сайт.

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
- Текст (расшифровка, а где устройство не слушает — набранный вручную) сервер передаёт в Anthropic (Claude), который
  раскладывает его на задачи. Сохраняются только задачи — это Other User Content; лишние человек отменяет одним Undo.
- Почему Audio Data всё же «collected»: по определению Apple данные собраны, если они доступны вам или партнёрам
  дольше, чем нужно для ответа на запрос. API-провайдеры хранят содержимое запросов ограниченное время для контроля
  злоупотреблений (и не обучают на нём модели). Если для ключа OpenAI включено zero data retention, Audio Data можно
  отметить как Not collected.
- Если на сервере нет расшифровки (нет ключа OpenAI), слова для задач тоже пишет Apple Speech — на устройстве, где это
  возможно, иначе на серверах Apple; это обработка Apple, разработчик записи не получает.
- Громкость и спектр для неба на экране считаются на устройстве; с записью уходит только её длина и сколько секунд звучал голос.
  Расход ИИ сервер считает в токенах, без слов.
- Разрешения: микрофон (`NSMicrophoneUsageDescription`) и распознавание речи (`NSSpeechRecognitionUsageDescription`, для слов
  по ходу речи; без него Speak работает, слова просто не видны).

## Export Compliance

`ITSAppUsesNonExemptEncryption = NO` уже в Info.plist — вопросов про шифрование при загрузке не будет.

## App Review Information

- Sign-in required: **No** (в форме просят логин и пароль, а вход — через Apple или Google).
- Contact: имя, телефон и email человека, с которым Apple свяжется при вопросах.

**Notes (≤4000), версия 1.1** — обновлять с каждой версией: первый раздел и пути в приложении:

```text
Hello,

Thank you for reviewing this update. Version 1.0.1 was approved on December 23, 2026 and is live now.

1. What is new in 1.1
- Four buttons at the bottom on iPhone (Tasks, Goals, Agent, Profile) instead of the side menu.
- Repeat: tap a task, then Repeat. It comes back every day, on chosen weekdays or once a month.
- Calendar (optional, off by default): Profile > Settings > Calendar. iOS asks for access. Events are shown above the day's tasks. They are only read on the device and sent nowhere.
- Search: tap "Today" at the top left, then Search (iPad: the magnifier in the sidebar).
- Agent: it notices things in the person's own tasks, on the device and without AI, and offers one thing at a time with two answers. The person can also write a wish such as "Plan tomorrow" and gets ordinary tasks. It is not an open chat. One Undo takes a plan back.
- Goals can be a tick a day. Roadmap: all goals on one road.
- Reminders (optional, off by default): Profile > Settings > Notifications. Local notifications only.
- Focus has a new timer and is also a Live Activity.
- Speak has a new dark screen. What it sends is the same as in 1.0.1.
- The consent question names six AI features. People who allowed AI earlier are asked separately about the Agent and the obstacles on the Roadmap.

2. Purpose
Hyperanchor is a personal day planner. Every task belongs to a day. The same account works on iPhone, iPad and the web (hyperanchor.app), which is why sign-in is needed.

3. How to try it
No demo account is needed. "Continue with Apple" (any Apple ID) or Google creates a new, empty account, and the welcome screen offers a few tasks to begin with.
- AI consent: after the first sign-in, "Allow AI features?" lists what each feature sends and to whom. Nothing is sent before Allow, and the app works fully without it. Change it in Profile > AI features (iPad: Settings).
- Tasks: type in "New task" and press Return. Tap the circle to complete a task, swipe left to move it to tomorrow. Tap a task for Repeat and Focus.
- Speak: the round button next to "New task". Allow the microphone and speech recognition, speak and tap Done.
- Goals: the second button, then +. Roadmap: at the top of Goals.
- Agent: the third button.
- Account deletion: Profile > your name > Delete account > Delete for good (iPad: your name at the foot of the sidebar > Settings > your name). It permanently deletes the account and its data and revokes Sign in with Apple.

4. External services
- Sign in with Apple and Google Sign-In.
- OpenAI speech-to-text turns a Speak recording into text. The recording is not kept. The words shown while the person talks are written down on the device by Apple's speech recognition.
- Anthropic's Claude turns the text into tasks, estimates task sizes, suggests steps for goals, writes the summary, marks obstacles and writes plans for the Agent. It gets only the words these need, after consent.
- Vercel hosts the website and API, Supabase stores accounts and tasks.
- Optional: Settings > Hyperanchor in AI chats connects the person's own AI chat, only with their approval.
The AI features are free, with a daily allowance. No third-party SDKs, ads, analytics or tracking.

5. Other
The app works the same in every country where it is available, in English, Russian, Polish and Belarusian. It is not offered in mainland China. No regulated industry, no third-party material, no In-App Purchases: the app is free.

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
   (тексты согласия, Privacy Policy, дневной лимит в 20 000 токенов: пока он не выложен, сервер считает прежние 15 000). Кнопка Google на экране входа есть всегда,
   поэтому шаг 3 обязателен до отправки: без `GOOGLE_IOS_CLIENT_ID` она показывает ошибку, и ревьюер это увидит.
   В Xcode схема Hyperanchor, устройство «Any iOS Device (arm64)» → Product → Archive →
   Distribute App → App Store Connect → Upload. Номер сборки (`CURRENT_PROJECT_VERSION`) для каждой следующей
   загрузки увеличивать на 1.
7. **TestFlight**: сборка появится через 10–30 минут; поставить себе через приложение TestFlight и пройти вход,
   добавление задачи, удаление аккаунта.
8. **Карточка**: тексты из этого файла и заново снятые скриншоты (6.9″ iPhone и 13″ iPad), App Privacy, возраст, цена.
9. **Submit for Review**. Проверка обычно занимает 1–2 дня.
