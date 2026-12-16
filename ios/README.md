# Hyperanchor for iPhone and iPad

Нативное приложение (SwiftUI, iOS 17+, Swift 6) с тем же функционалом и видом, что и [hyperanchor.app](https://hyperanchor.app):
Tasks (Day · Week · Month), Goals и Roadmap (пока «Soon»), Analytics, режим Focus, поиск, голос, вход через Apple и
Google, общие с сайтом задачи. Agent сайта в приложении пока нет. Сторонних зависимостей нет.

## Запуск

Xcode лежит в `~/Downloads/Xcode.app`, поэтому команды — с `DEVELOPER_DIR`:

```bash
export DEVELOPER_DIR=~/Downloads/Xcode.app/Contents/Developer
open ios/Hyperanchor.xcodeproj                      # или из командной строки:
xcodebuild -project ios/Hyperanchor.xcodeproj -scheme Hyperanchor -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project ios/Hyperanchor.xcodeproj -scheme Hyperanchor -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Аргументы запуска (Scheme → Run → Arguments) для работы без сервера и аккаунта:

| Аргумент | Что делает |
|---|---|
| `-demo` | вход уже выполнен, пример задач на четыре недели, сервер в памяти |
| `-uitest` | то же, но настройки каждый раз сбрасываются (для UI-тестов) |
| `-signedOut` | вместе с `-demo`/`-uitest`: экран входа с кнопками-заглушками |
| `-offline` | демо-сервер «без сети»: изменения копятся в очереди |
| `-today 2026-10-22` | фиксирует «сегодня» (скриншоты, тесты) |
| `-appearance light\|dark`, `-accent graphite\|blue\|orange\|green`, `-tab tasks\|day\|week\|month\|goals\|roadmap\|analytics` | внешний вид и страница при запуске (`tasks` — Day) |

Скриншоты всех экранов в светлой и тёмной теме (для проверки дизайна и для App Store) снимает `ScreenshotTour`;
по умолчанию он пропускается:

```bash
TEST_RUNNER_SCREENSHOTS=1 xcodebuild test -project ios/Hyperanchor.xcodeproj -scheme Hyperanchor \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:HyperanchorUITests/ScreenshotTour -resultBundlePath Tour.xcresult
xcrun xcresulttool export attachments --path Tour.xcresult --output-path Screenshots
```

## Каркас: шапка, сайдбар, меню аккаунта

Как на сайте (`Sidebar.tsx`, `TaskApp.tsx`), от края до края, без таб-бара. Страницы те же и в том же порядке, что в
сайдбаре сайта: Tasks (Day · Week · Month), Goals, Roadmap, Analytics. Страницы (`PageContent` в `App/MainView.swift`,
по строке на страницу) рисуют только содержимое — без своих навигационных панелей и заголовков; Goals и Roadmap пока
страницы-анонсы «Soon» (`Features/Soon/ComingSoon.swift`).

- **iPhone** — шапка в две строки. Первая: `hyperanchor` текстом, переключатель Day / Week / Month (на Analytics — Week /
  Month / Year), аватар. Вторая: стрелки ‹ ›, название и дата («Today Fri, Nov 13»), иконка возврата к сегодня (только
  вдали от него), «Saving…» / «Offline · 3 waiting», кольцо со счётом дня «2/5» и Focus (только знак). Первая строка
  стоит на месте, вторая уезжает вместе со страницей, и у первой появляется линия снизу, только когда под ней что-то
  есть (iOS 18+, `onScrollGeometryChange`; на iOS 17 обе строки стоят). На iOS 26 вместо линии первая строка становится
  Liquid Glass (страница видна под ней; вторая строка, уезжая под стекло, тает); с Reduce Transparency — по-прежнему
  белая с линией. Шапка, как системные панели iOS, растёт с
  размером текста только до предела (первая строка не растёт вовсе), а при самых крупных размерах долгое нажатие
  показывает кнопку крупно (Large Content Viewer); подписи переключателя никогда не обрезаются.
- **iPad** — слева сайдбар во всю высоту: название, Tasks / Goals / Roadmap / Analytics со знаками сайта
  (`App/Shell/PageIcon.swift` рисует `NavTasksIcon`… из `icons.tsx`), статус сохранения, аккаунт с «⋮». Прячется кнопкой в его шапке или клавишей `[`, выбор запоминается (`prefs.sidebarHidden`). Справа одна
  строка в три части: стрелки, название и полная дата («Today Friday, November 13», а если не влезает — короткая);
  переключатель в середине; счёт дня и Focus справа. Когда места мало (портрет рядом с сайдбаром, узкое окно),
  переключатель сужается и встаёт рядом с Focus, а Focus — только знаком, чтобы дата осталась хотя бы короткой.
- **Название дня и недели** — кнопка: месяц, чтобы выбрать день (на iPhone — лист снизу, на iPad — поповер): сегодня —
  залитая плитка, выбранный день — с обводкой, дни с незакрытыми задачами — тёмные.
- **Меню аккаунта** (аватар на iPhone; строка аккаунта в сайдбаре на iPad — меню открывается сбоку, от «⋮»): только
  слова, как на сайте. На iPhone сверху — кто вошёл, страницы с точкой у текущей и Search (на телефоне нет клавиатуры
  для ⌘K и `/`). Дальше Usage с остатком дня в конце строки («13,160 left today»; только если сервер предлагает AI,
  `GET /api/usage`), Settings, последней строкой — Sign out.
- **Usage** — своё окно (iPhone — на весь экран, iPad — окно), как `UsageSheet.tsx`: Today — сколько токенов ушло из
  дневных 15,000, полоса и «13,160 left · starts over at 1:00 AM» (лимит обнуляется в полночь UTC, время — по часам
  телефона); последние 14 дней — столбики со штриховой линией дневного лимита (касание дня — его цифры в строке
  заголовка, вместо среднего) и строки Last 7 days / Busiest day / Days with AI; в конце — что расходует токены.
  Расчёты (`Features/Settings/UsageChart.swift`) сверены с `usage.ts` сайта в `UsageChartTests`. Дни приходят
  отдельным запросом (`GET /api/usage?history=14`); пока идут — тихие серые столбики, а если сервер их не отдал, блока
  нет.
- **Settings** — один тихий лист (iPhone — на весь экран, iPad — окно), как `SettingsSheet.tsx`: строки одной высоты
  (52 pt на iPhone, 48 на iPad) с волосяными линиями между ними под маленькими названиями групп, без рамок; любое
  изменение применяется сразу. General — Appearance и Week starts on (тихий выбор из двух: `groove` и `thumb`), Accent (в
  iOS остаётся выбор: Graphite по умолчанию, Blue, Orange, Green), Spoken language (Automatic или конкретный; только
  если сервер предлагает голос), Task order, Sounds и App icon badge (переключатели сайта: дорожка ink / ink-4, ручка с
  тенью `knob`, `Design/Controls.swift`; VoiceOver видит обычный переключатель). Claude — строка «Hyperanchor in Claude»
  («Connected», если подключено), уровнем ниже только слова: подключено ли, Open Claude / Add to Claude, три шага,
  Try asking (открывает новый чат в Claude с вопросом), Connected apps с Disconnect, Connect by hand (адрес с Copy; на
  iPad ещё команда для Claude Code; см. README сайта, «Коннектор»). Account — уровнем ниже: имя (поле: сохраняется при
  уходе из поля, по Return и при закрытии, `PATCH /api/account`; пустое не сохраняется; если сервер не принял — прежнее
  имя и строка об ошибке), почта, чем вошли,
  Export tasks (CSV, `GET /api/export` → «Сохранить в Файлы»), Sign out и в самом конце удаление аккаунта в два шага.
  Внизу Privacy · Terms · Support (на iPad рядом Keyboard shortcuts `?`), под ними версия.
- **Поиск** (`/` и ⌘K с клавиатуры, как на сайте; на iPhone ещё строка Search в меню аккаунта): поле сразу с
  фокусом, результаты по дням (сегодня и вперёд, потом прошлое), совпадения выделены, выполненные — тихие; ↑ ↓ и Return
  или касание открывают день с выбранной задачей. Без сети — «You’re offline» вместо «No tasks match».
- **Клавиатура** (только iPad с клавиатурой; `App/AppCommands.swift`, видно при удержании ⌘): N, V, F, `/`, ⌘K, T, ← →,
  D W M, G R A (Goals, Roadmap, Analytics), `[`, ⌘Z, ↑ ↓, ⌥↑ ⌥↓, Space, Return, ⌫, Esc, `,`, `?`. Список в Settings
  (`?`) — как на сайте, с клавишами карты Roadmap (↑ ↓, + −, ← →). Пока печатаешь в поле, клавиши без ⌘ уходят в поле,
  а ⌘Z отменяет набор.
- **Отмена**: ⌘Z и встряхивание iPhone (после вопроса, как везде в iOS) отменяют последнее действие (`store.undoLast`),
  тост говорит, что вернулось. Тост — один за раз: новый сразу занимает место старого, ушедший тает за 110 мс. На iOS 26
  тост — капсула Liquid Glass (Undo — стеклянная кнопка), с Reduce Transparency и до iOS 26 — чёрная плашка, как на
  сайте. Страница со своей панелью внизу поднимает тосты над ней (`toastInset(_:)`; Day на iPhone — на 64 pt).

Идентификаторы для UI-тестов: `viewSwitch`, `periodSwitch`, `bar.title`, `bar.back`, `bar.count`, `focus`,
`syncStatus`, `account`, `sidebar.hide`, `sidebar.show`, `page.tasks|goals|roadmap|analytics`, `settings` (строка в
меню), `account.usage`, `account.search`, `account.signOut`, `dayPicker`, `day.YYYY-MM-DD`, `settings.close|appearance|
accent|language|weekStart|order|sounds|badge|claude|account|shortcuts|privacy|terms|support|version|name|name.error|
export|export.error|signOut|delete|delete.cancel|delete.confirm|delete.error|addToClaude|copyConnector|copyCommand|disconnect`,
`usage.close|used|left|reading|chart|failed`, `search.field|cancel|result|note`, `toast`, `toast.action`,
`signin.apple|google|error`.

## Логотип, иконка и экран запуска

Логотипа в интерфейсе нет, как на сайте: везде название `hyperanchor` текстом (`Wordmark`). Иконка приложения — как
иконка сайта на домашнем экране: знак «hy» (h, перетекающая в y, `src/app/icon.svg`) цвета #111111 на белом, высотой 60%
плитки; тёмная — белый знак на почти чёрном; tinted — серый вариант, iOS 18+ выбирает сама. Экран запуска — знак 44 pt
по центру цвета страницы (белый / #141414); приложение рисует ту же картинку на том же месте и растворяет её, а экран
под ней (вход или планировщик) проявляется. Всё это рисует `swift ios/scripts/render-icon.swift` (из корня репозитория)
прямо по пути знака из `src/app/icon.svg` — сайт остаётся единственным источником, в веб скрипт ничего не пишет. В
симуляторе iOS кэширует экран запуска: после его изменения сотрите симулятор (`xcrun simctl erase`), на устройстве —
удалите и поставьте приложение заново.

Экран входа в приложении намеренно не повторяет лендинг сайта: один экран без прокрутки — `hyperanchor`, заголовок
«Own your day.» (последнее слово один раз проходит day / week / month), «Hyperanchor is a calm, fast planner. Sign in to
get started.», кнопки Apple и Google и юридическая строка в две строки, как на сайте.

## Настройка для настоящего входа

Значения для своего аккаунта кладутся в `ios/Config/Local.xcconfig` (в git не попадает), см. `ios/Config/App.xcconfig`:

```
HA_DEVELOPMENT_TEAM = ABCDE12345
GOOGLE_IOS_CLIENT_ID = 1234567890-abc123.apps.googleusercontent.com
API_BASE_URL = http:/$()/localhost:3000     // по умолчанию https://hyperanchor.app
```

1. **Apple Developer:** App ID `app.hyperanchor` с Sign in with Apple и App Groups (`group.app.hyperanchor` — для виджета).
   Team ID — в `HA_DEVELOPMENT_TEAM`. Сервер проверяет Apple-токены по `APPLE_BUNDLE_ID` (см. корневой README).
2. **Google Cloud:** OAuth client ID типа *iOS* с Bundle ID `app.hyperanchor`; его ID — в `GOOGLE_IOS_CLIENT_ID`
   здесь и на сервере. Вход идёт через системный `ASWebAuthenticationSession` (OAuth 2.0 + PKCE), без SDK.
3. Удаление аккаунта (Settings → Account → Delete account…) для Apple-пользователей просит подтвердить вход через Apple:
   свежий `authorizationCode` нужен серверу, чтобы отозвать токен (требование App Store 5.1.1(v)).

## Как устроено

```
Config/                  xcconfig, Info.plist, entitlements (приложение и виджет)
Hyperanchor/
  App/                   точка входа, AppModel, Router (навигация и запросы от клавиатуры), шорткаты, встряхивание
  App/Shell/             шапка (BarModel, AppBar), сайдбар и знаки страниц, меню аккаунта, выбор дня, кусочки шапки
  Auth/                  экран входа (один экран, проявляется из экрана запуска), Sign in with Apple, Google OAuth + PKCE
  Data/                  Backend (HTTP с Bearer-токеном и демо в памяти), TaskStore, GoalStore, SizeGuesser, кэш на
                         диске, Keychain, сессия
  Design/                Tokens.swift (генерируется), тема, чекбокс, кольцо, конфетти, кнопки, переключатель, тосты
  Model/                 DayKey, даты, сортировка, аналитика, размеры, части, цели — порт src/lib с проверкой
                         против веба
  Features/              Day, Focus, Week, Month, Analytics, Search, Settings (и Usage), Soon (Goals и Roadmap),
                         Voice, общие строки задач
  Resources/             иконка, цвета, PrivacyInfo.xcprivacy
Shared/                  снимок «на сегодня» для виджета (App Group)
HyperanchorWidget/       виджет Today (small, medium)
HyperanchorTests/        unit-тесты: даты/сортировка/аналитика/цели/части и Usage против веба, TaskStore, GoalStore,
                         TaskPatch, страницы (Router)
HyperanchorUITests/      основные сценарии на демо-аккаунте
scripts/render-icon.swift  знак «hy» из src/app/icon.svg: иконка (светлая, тёмная, tinted) и знак экрана запуска
```

**Данные.** `TaskStore` повторяет веб-`useTasks`: изменения применяются сразу, запросы по одной задаче идут строго
по очереди, ввод сохраняется через 600 мс тишины, задачу с несохранёнными изменениями данные с сервера не
перезаписывают, при отказе сервера — тост и перезагрузка загруженных диапазонов. Сверх веба: очередь изменений
хранится на диске вместе с кэшем задач — приложение открывается сразу с сохранённым, а сделанное без сети уходит,
когда сеть появляется (несохранённые операции по одной задаче склеиваются).

**Цели, размеры, части.** У задачи есть цель (`goalID`), размер 0…5 с тем, кто его дал (`size`, `sizeBy`: человек или
догадка Claude), части (`parts`; задача сделана, когда сделана последняя) и предложение частей от Claude (`split`).
Старые ответы сервера и кэш читаются мягко: чего нет — nil. Изменение задачи (`TaskPatch`) знает три состояния поля
(`PatchField`: не трогать, `.set`, `.cleared`) и хранит их в очереди на диске; очистить поле можно только явно
(`.cleared` или `.to(nil)`). Новые части уходят вместе со списком, из которого сделаны (`TaskPatch(parts:from:)`), и
сливаются с тем, что сейчас на сервере, как это делает сервер (`Parts.merge`, `Parts.settle`) — два устройства не
затирают друг друга. `Sizes`, `Parts` и `Goals` — порт `sizes.ts`, `parts.ts` и `goals.ts`. `GoalStore` повторяет
веб-`useGoals` и данные Roadmap (`useObstacles`, `usePlans`): цели и предложенные шаги недели, своя очередь изменений
на диске (`GoalCache`), план недели — один запрос, когда цель его ждёт, после исчерпанного лимита — пауза на час.
Шаги целей — это задачи `TaskStore`: принятый шаг создаётся со `stepId`, отменённый удаляется с `?step=back` и снова
предлагается; Undo всех действий — общий стек `TaskStore`. `SizeGuesser` — догадки Claude о размере
(`src/components/sizing.ts`): для пишущейся задачи и фоном для задач без размера. Демо-сервер (`-demo`, `-uitest`)
умеет всё это: цели со всеми видами сроков и без, достигнутые, шаги и препятствия, размеры, задачу в частях и
предложение частей, итоги периодов.

**Паритет с вебом.** Расчёты аналитики, даты и сортировка — порт `src/lib/*.ts`. `node scripts/ios-fixtures.mjs`
прогоняет настоящий TypeScript веба на сгенерированных задачах и пишет эталоны в
`HyperanchorTests/Fixtures/web-fixtures.json`; `WebParityTests` и `GoalsParityTests` требуют точного совпадения
(включая округление JavaScript). Цвета, радиусы и тени — из `design/tokens.json` (`npm run tokens`).

**Проект.** `Hyperanchor.xcodeproj` использует синхронизированные с диском папки (Xcode 16+): новые файлы в
`Hyperanchor/`, `Shared/`, тестах и виджете подхватываются без правки проекта.
