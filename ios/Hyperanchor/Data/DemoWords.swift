import Foundation

/// The sample tasks and goals of `-demo` in the language on screen (Russian and Polish; English is how they are written in
/// `DemoBackend`, and what the UI tests read).
enum DemoWords {
    /// What stands for an English sample here.
    static func here(_ english: String) -> String {
        let at: Int
        switch Language.shared.current {
        case .ru: at = 0
        case .pl: at = 1
        case .en, .be: return english
        }
        if let known = words[english] { return known[at] }
        // "Portrait 3: Mom", "Finish book 4", "Run 5 km".
        for (start, said) in counted where english.hasPrefix(start) {
            return said[at] + english.dropFirst(start.count).split(separator: " ", omittingEmptySubsequences: false).map { words[String($0)]?[at] ?? String($0) }.joined(separator: " ")
        }
        return english
    }

    /// The English of a sample, to tell what it is about.
    static func english(_ title: String) -> String { words.first { $0.value.contains(title) }?.key ?? title }

    static func here(_ task: TaskItem) -> TaskItem {
        var task = task
        (task.title, task.notes) = (here(task.title), here(task.notes))
        task.parts = task.parts?.map { var part = $0; part.title = here(part.title); return part }
        task.split = task.split?.map { SplitPart(title: here($0.title), size: $0.size) }
        return task
    }

    static func here(_ goal: Goal) -> Goal {
        var goal = goal
        (goal.title, goal.notes) = (here(goal.title), here(goal.notes))
        return goal
    }

    static func here(_ step: GoalStep) -> GoalStep {
        var step = step
        step.title = here(step.title)
        return step
    }

    static func here(_ obstacle: Obstacle) -> Obstacle {
        var obstacle = obstacle
        (obstacle.title, obstacle.why, obstacle.step) = (here(obstacle.title), here(obstacle.why), here(obstacle.step))
        return obstacle
    }

    static func here(_ saved: SavedSummary) -> SavedSummary {
        var saved = saved
        saved.summary = AISummary(headline: here(saved.summary.headline), points: saved.summary.points.map(here), next: here(saved.summary.next))
        return saved
    }

    private static let counted: [(String, [String])] = [
        ("Push-ups: ", ["Отжимания: ", "Pompki: "]), ("Portrait ", ["Портрет ", "Portret "]), ("Finish book ", ["Дочитать книгу ", "Dokończyć książkę "]), ("Run ", ["Пробежать ", "Przebiec "]),
    ]

    private static let words: [String: [String]] = [
        // What the agent notices.
        "50 push-ups in a row": ["50 отжиманий подряд", "50 pompek z rzędu"],
        "One more each time.": ["Каждый раз на одно больше.", "Za każdym razem jedna więcej."],
        "Call Grandma": ["Позвонить бабушке", "Zadzwonić do babci"],
        "Return the library books": ["Вернуть книги в библиотеку", "Oddać książki do biblioteki"],
        "Fix the kitchen tap": ["Починить кран на кухне", "Naprawić kran w kuchni"],
        "Print the photos": ["Распечатать фотографии", "Wydrukować zdjęcia"],
        "Look for the warranty card": ["Найти гарантийный талон", "Znaleźć kartę gwarancyjną"],
        "Write the first paragraph of the About page": ["Написать первый абзац страницы «О нас»", "Napisać pierwszy akapit strony „O nas”"],
        "Ask Dana to look at the two case studies": ["Попросить Дану посмотреть два кейса", "Poprosić Danę o spojrzenie na dwa studia przypadku"],
        "Pick the photo for the About page": ["Выбрать фото для страницы «О нас»", "Wybrać zdjęcie na stronę „O nas”"],
        // Goals.
        "Half-marathon in April": ["Полумарафон в апреле", "Półmaraton w kwietniu"],
        "Run 21 km with Dana, without walking breaks. I want to feel strong again.":
            ["Пробежать 21 км с Даной, не переходя на шаг. Хочу снова чувствовать силу.", "Przebiec 21 km z Daną, bez przechodzenia w marsz. Chcę znów czuć siłę."],
        "Portfolio site": ["Сайт-портфолио", "Strona z portfolio"],
        "So studios can see my work: six best projects, two case studies and an About page.":
            ["Чтобы студии видели мои работы: шесть лучших проектов, два кейса и страница «Обо мне».", "Żeby studia widziały moje prace: sześć projektów, dwa case studies i strona O mnie."],
        "Speak Polish at the market": ["Говорить по-польски на рынке", "Mówić po hiszpańsku na targu"],
        "Order, ask and joke at the corner shop without switching to English.":
            ["Заказать, спросить и пошутить в магазине, не переходя на английский.", "Zamówić, zapytać i zażartować bez przechodzenia na angielski."],
        "Read 12 books this year": ["Прочитать 12 книг за год", "Przeczytać 12 książek w tym roku"],
        "One a month. Fiction counts.": ["По одной в месяц. Романы считаются.", "Jedna na miesiąc. Powieści też się liczą."],
        "Save $5,000 for Japan": ["Накопить $5000 на Японию", "Odłożyć 5000 $ na Japonię"],
        "Two weeks in October: Tokyo, Kyoto and the Alps. $500 a month.":
            ["Две недели в октябре: Токио, Киото и Альпы. По $500 в месяц.", "Dwa tygodnie w październiku: Tokio, Kioto i Alpy. Po 500 $ miesięcznie."],
        "Draw a portrait a week": ["По портрету в неделю", "Portret co tydzień"],
        "Pencil first, then ink. Faces of friends from photos.": ["Сначала карандаш, потом тушь. Лица друзей с фотографий.", "Najpierw ołówek, potem tusz. Twarze przyjaciół ze zdjęć."],
        "Run 10 km without stopping": ["Пробежать 10 км без остановки", "Przebiec 10 km bez przerwy"],
        "The first step to the half.": ["Первый шаг к полумарафону.", "Pierwszy krok do półmaratonu."],
        "30 days of yoga": ["30 дней йоги", "30 dni jogi"],
        "Twenty minutes before breakfast.": ["Двадцать минут до завтрака.", "Dwadzieścia minut przed śniadaniem."],
        // Today and the days around it.
        "Plan the week": ["Спланировать неделю", "Zaplanować tydzień"], "Three things that matter most": ["Три самых важных дела", "Trzy najważniejsze rzeczy"],
        "Send the proposal to Dana": ["Отправить предложение Дане", "Wysłać ofertę do Dany"], "Attach the updated budget": ["Приложить новый бюджет", "Dołączyć nowy budżet"],
        "Review the design feedback": ["Разобрать отзывы о дизайне", "Przejrzeć uwagi do projektu"],
        "Call Mom": ["Позвонить маме", "Zadzwonić do mamy"],
        "30-minute walk": ["Погулять 30 минут", "Spacer, 30 minut"],
        "Launch the new website": ["Запустить новый сайт", "Uruchomić nową stronę"],
        "Write the home page copy": ["Написать текст главной", "Napisać tekst strony głównej"], "Pick the photos": ["Выбрать фотографии", "Wybrać zdjęcia"],
        "Set up the domain": ["Настроить домен", "Ustawić domenę"], "Test on a phone": ["Проверить на телефоне", "Sprawdzić na telefonie"],
        "Write the about page": ["Написать «О нас»", "Napisać stronę O nas"], "Write the About page": ["Написать «Обо мне»", "Napisać stronę O mnie"],
        "Gather what to say": ["Собрать, о чём сказать", "Zebrać, co powiedzieć"], "Write the first draft": ["Написать черновик", "Napisać szkic"],
        "Pick a photo": ["Выбрать фото", "Wybrać zdjęcie"], "Read it aloud and trim": ["Прочитать вслух и сократить", "Przeczytać na głos i skrócić"],
        "List what changed": ["Выписать, что изменилось", "Spisać, co się zmieniło"], "Sketch the plan": ["Набросать план", "Naszkicować plan"],
        "Ask for feedback": ["Попросить отзывы", "Poprosić o uwagi"],
        "Dentist at 10:00": ["Стоматолог в 10:00", "Dentysta o 10:00"], "Bring the insurance card": ["Взять полис", "Zabrać kartę ubezpieczenia"],
        "Draft the newsletter": ["Набросать рассылку", "Naszkicować newsletter"], "Team retro": ["Ретро с командой", "Retro zespołu"],
        "Pick up the dry cleaning": ["Забрать вещи из химчистки", "Odebrać pranie z pralni"],
        "Quarterly planning": ["План на квартал", "Plan na kwartał"], "Book a room": ["Забронировать комнату", "Zarezerwować salę"],
        // Steps.
        "Easy 5 km": ["Лёгкие 5 км", "Lekkie 5 km"], "Easy 6 km": ["Лёгкие 6 км", "Lekkie 6 km"], "Intervals, 6 × 400 m": ["Интервалы, 6 × 400 м", "Interwały, 6 × 400 m"],
        "Long run, 8 km": ["Длинная, 8 км", "Długi bieg, 8 km"], "Long run, 10 km": ["Длинная, 10 км", "Długi bieg, 10 km"], "Long run, 12 km": ["Длинная, 12 км", "Długi bieg, 12 km"],
        "Stretching and core": ["Растяжка и пресс", "Rozciąganie i brzuch"], "Tempo run, 4 km": ["Темповая, 4 км", "Bieg tempowy, 4 km"], "Hill repeats": ["Забеги в горку", "Podbiegi"],
        "Sign up for the April race": ["Записаться на забег в апреле", "Zapisać się na bieg w kwietniu"],
        "Easy 4 km before breakfast": ["Лёгкие 4 км до завтрака", "Lekkie 4 km przed śniadaniem"], "Foam roll for 15 minutes": ["Ролл, 15 минут", "Rolowanie, 15 minut"],
        "Easy 5 km before breakfast": ["Лёгкие 5 км до завтрака", "Lekkie 5 km przed śniadaniem"], "Stretch and foam roll": ["Растяжка и ролл", "Rozciąganie i rolowanie"],
        "Pick the six best projects": ["Выбрать шесть лучших проектов", "Wybrać sześć najlepszych projektów"],
        "Write the first case study outline": ["Набросать план первого кейса", "Naszkicować plan pierwszego case study"],
        "Ten minutes of flashcards": ["Карточки, десять минут", "Fiszki, dziesięć minut"], "Order coffee in Polish": ["Заказать кофе по-польски", "Zamówić kawę po hiszpańsku"],
        "Write down the very next step": ["Записать самый ближайший шаг", "Zapisać najbliższy krok"], "Spend 30 minutes on it": ["Уделить этому 30 минут", "Poświęcić temu 30 minut"],
        "Look back at the last month and pick the next step": ["Оглянуться на месяц и выбрать следующий шаг", "Spojrzeć na miesiąc wstecz i wybrać krok"],
        "Pick a domain": ["Выбрать домен", "Wybrać domenę"], "Hero section copy": ["Текст первого экрана", "Tekst pierwszego ekranu"],
        "Two case studies: outline": ["Два кейса: план", "Dwa case studies: plan"], "Photograph the prints": ["Снять отпечатки", "Sfotografować wydruki"],
        "Write the About page draft": ["Черновик «Обо мне»", "Szkic strony O mnie"], "Choose a template": ["Выбрать шаблон", "Wybrać szablon"],
        "Learn the numbers to 100": ["Выучить числа до 100", "Nauczyć się liczb do 100"], "Flashcards: fruit and vegetables": ["Карточки: фрукты и овощи", "Fiszki: owoce i warzywa"],
        "Listen to a podcast episode": ["Послушать подкаст", "Posłuchać podcastu"], "Ask for bread at the bakery": ["Попросить хлеб в пекарне", "Poprosić o chleb w piekarni"],
        "Move $500 to the trip account": ["Отложить $500 на поездку", "Odłożyć 500 $ na podróż"], "Book the Kyoto ryokan": ["Забронировать рёкан в Киото", "Zarezerwować ryokan w Kioto"],
        "Compare flights to Tokyo": ["Сравнить билеты в Токио", "Porównać loty do Tokio"], "Cancel the unused subscriptions": ["Отменить лишние подписки", "Anulować zbędne subskrypcje"],
        "Sell the old camera": ["Продать старую камеру", "Sprzedać stary aparat"], "Price the rail pass": ["Узнать цену проездного", "Sprawdzić cenę biletu kolejowego"],
        "Dana": ["Дана", "Dana"], "Sam": ["Сэм", "Sam"], "Mom": ["Мама", "Mama"], "Alex": ["Алекс", "Alex"], "Lena": ["Лена", "Lena"], "Tom": ["Том", "Tom"],
        "Grandpa": ["Дедушка", "Dziadek"], "Mia": ["Мия", "Mia"], "Ola": ["Оля", "Ola"], "km": ["км", "km"],
        // What was done before.
        "Gym — upper body": ["Зал: верх тела", "Siłownia: góra"], "Reply to Sam about the offsite": ["Ответить Сэму о выезде", "Odpisać Samowi o wyjeździe"],
        "Send the invoice to Northwind": ["Отправить счёт Northwind", "Wysłać fakturę do Northwind"], "Grocery run": ["Купить продукты", "Zrobić zakupy"],
        "Oat milk, lemons, rice": ["Овсяное молоко, лимоны, рис", "Mleko owsiane, cytryny, ryż"], "Read 20 pages": ["Прочитать 20 страниц", "Przeczytać 20 stron"],
        "Review Q4 roadmap draft": ["Прочитать план на IV квартал", "Przejrzeć plan na IV kwartał"], "Leave comments by Friday": ["Замечания до пятницы", "Uwagi do piątku"],
        "Call the dentist": ["Позвонить стоматологу", "Zadzwonić do dentysty"], "Water the plants": ["Полить цветы", "Podlać kwiaty"],
        "Write the project update": ["Написать новости проекта", "Napisać o postępach projektu"], "Pay the electricity bill": ["Оплатить электричество", "Zapłacić za prąd"],
        "Book flights for March": ["Купить билеты на март", "Kupić loty na marzec"], "Window seat": ["Место у окна", "Miejsce przy oknie"],
        "Stretch for 10 minutes": ["Растяжка, 10 минут", "Rozciąganie, 10 minut"], "Clean up the downloads folder": ["Разобрать папку «Загрузки»", "Uporządkować folder pobranych"],
        "Prepare slides for Monday": ["Слайды к понедельнику", "Slajdy na poniedziałek"], "Answer the landlord": ["Ответить хозяину квартиры", "Odpisać właścicielowi"],
        "Back up the photos": ["Сохранить копию фото", "Zrobić kopię zdjęć"], "Book the train": ["Купить билет на поезд", "Kupić bilet na pociąg"],
        "Fix the bike light": ["Починить фонарь на велосипеде", "Naprawić lampkę roweru"], "Order a water filter": ["Заказать фильтр для воды", "Zamówić filtr do wody"],
        "Call the bank": ["Позвонить в банк", "Zadzwonić do banku"], "Reply to Sam": ["Ответить Сэму", "Odpisać Samowi"], "Gym": ["Зал", "Siłownia"],
        "Review the pull request": ["Посмотреть пулреквест", "Przejrzeć pull request"], "Prepare slides for the sync": ["Слайды к созвону", "Slajdy na spotkanie"],
        "Pay the rent": ["Заплатить за квартиру", "Zapłacić czynsz"], "Back up the laptop": ["Сохранить копию ноутбука", "Zrobić kopię laptopa"],
        "Clean the kitchen": ["Убрать на кухне", "Posprzątać kuchnię"], "Book the dentist": ["Записаться к стоматологу", "Umówić dentystę"],
        "Update the budget sheet": ["Обновить таблицу бюджета", "Uzupełnić tabelę budżetu"], "Laundry": ["Стирка", "Pranie"], "Tidy the inbox": ["Разобрать почту", "Uporządkować pocztę"],
        "Order printer paper": ["Заказать бумагу для принтера", "Zamówić papier do drukarki"], "Walk 8,000 steps": ["Пройти 8000 шагов", "Przejść 8000 kroków"],
        // What may stand in the way.
        "Shin splints from a jump in distance": ["Боль в голени от резкого роста дистанции", "Ból piszczeli od zbyt szybkiego wzrostu dystansu"],
        "The long runs grow fast in January.": ["В январе длинные пробежки быстро растут.", "W styczniu długie biegi szybko rosną."], "Buy trail shoes": ["Купить трейловые кроссовки", "Kupić buty terenowe"],
        "Race-week nerves": ["Волнение перед забегом", "Nerwy przed startem"], "Your first half: the last week feels long.": ["Первый полумарафон: последняя неделя тянется.", "Pierwszy półmaraton: ostatni tydzień się dłuży."],
        "Run the course once in March": ["Пробежать трассу в марте", "Przebiec trasę raz w marcu"], "Choosing what to show": ["Что показать", "Wybór prac"],
        "Picking the projects is where portfolios stall.": ["На выборе проектов портфолио и застревают.", "Na wyborze projektów portfolio zwykle się zatrzymuje."],
        "List five projects to show": ["Выписать пять проектов", "Wypisać pięć projektów"], "The holidays": ["Праздники", "Święta"],
        "Lessons stop over the holidays.": ["На праздниках занятий нет.", "W święta nie ma lekcji."],
        // What the agent has in mind.
        "Call an old friend": ["Позвонить старому другу", "Zadzwonić do starego przyjaciela"], "Cook something new": ["Приготовить что-то новое", "Ugotować coś nowego"],
        "Stretch for 15 minutes": ["Растяжка, 15 минут", "Rozciąganie, 15 minut"], "Tidy one drawer": ["Разобрать один ящик", "Uporządkować jedną szufladę"],
        "Outline the second case study": ["Набросать план второго кейса", "Naszkicować plan drugiego case study"], "Easy 5 km in the park": ["Лёгкие 5 км в парке", "Lekkie 5 km w parku"],
        "20 words for the market": ["20 слов для рынка", "20 słów na targ"], "Pick three photos for the home page": ["Выбрать три фото для главной", "Wybrać trzy zdjęcia na stronę główną"],
        "Set up a monthly transfer": ["Настроить перевод раз в месяц", "Ustawić przelew co miesiąc"], "Ask for the price in Polish": ["Спросить цену по-польски", "Zapytać o cenę po hiszpańsku"],
        "Write to two studios": ["Написать в две студии", "Napisać do dwóch studiów"], "Long run, 14 km": ["Длинная, 14 км", "Długi bieg, 14 km"], "A page of ink studies": ["Страница набросков тушью", "Strona szkiców tuszem"],
        "Cook for the week": ["Приготовить еду на неделю", "Ugotować na cały tydzień"], "Long walk by the river": ["Долгая прогулка у реки", "Długi spacer nad rzeką"],
        "Breakfast with Dana": ["Завтрак с Даной", "Śniadanie z Daną"], "A film in the evening": ["Фильм вечером", "Film wieczorem"], "Nothing before noon": ["До полудня ничего", "Nic przed południem"],
        "a walk": ["прогулка", "spacer"], "twenty pages": ["двадцать страниц", "dwadzieścia stron"], "a call to a friend": ["звонок другу", "telefon do przyjaciela"],
        "something new to cook": ["что-то новое на ужин", "coś nowego do ugotowania"], "some stretching": ["растяжка", "rozciąganie"], "one drawer": ["один ящик", "jedna szuflada"],
        "the case study": ["кейс для портфолио", "case study"], "an easy run": ["лёгкая пробежка", "lekki bieg"], "a few words for the market": ["пара слов для рынка", "kilka słów na targ"],
        "three photos": ["три фотографии", "trzy zdjęcia"], "the transfer": ["перевод", "przelew"], "a portrait": ["портрет", "portret"], "a word with the baker": ["разговор с пекарем", "rozmowa z piekarzem"],
        "the flights": ["билеты", "loty"], "two letters": ["два письма", "dwa listy"], "the long run": ["длинная пробежка", "długi bieg"], "a page of ink": ["страница тушью", "strona tuszem"],
        "the groceries": ["продукты", "zakupy"], "the budget": ["бюджет", "budżet"], "the inbox": ["почта", "poczta"], "a backup": ["копия ноутбука", "kopia laptopa"], "the kitchen": ["кухня", "kuchnia"],
        "the laundry": ["стирка", "pranie"], "the plants": ["цветы", "kwiaty"], "the rent": ["квартплата", "czynsz"], "cooking for the week": ["еда на неделю", "gotowanie na tydzień"],
        "a long walk": ["долгая прогулка", "długi spacer"], "breakfast with Dana": ["завтрак с Даной", "śniadanie z Daną"], "a film": ["фильм", "film"], "a slow morning": ["спокойное утро", "spokojny poranek"],
        // Summaries.
        "A steady week: most of what you planned got done, and the long run happened.":
            ["Ровная неделя: почти всё задуманное сделано, и длинная пробежка состоялась.", "Równy tydzień: prawie wszystko zrobione, długi bieg też."],
        "Tuesday carried the most, with four tasks done before noon.": ["Больше всего сделано во вторник: четыре задачи до полудня.", "Najwięcej we wtorek: cztery zadania przed południem."],
        "“Write the about page” moved twice. It may be too big for one sitting.":
            ["«Написать „О нас“» дважды переезжала. Возможно, для одного раза это много.", "„Napisać stronę O nas” przesunęło się dwa razy. To może być za dużo na raz."],
        "Three of the half-marathon steps are done; the plan is on track for April.": ["Три шага к полумарафону сделаны, план на апрель в силе.", "Trzy kroki do półmaratonu zrobione, plan na kwiecień idzie dobrze."],
        "Split the about page into parts and put the first one on Monday morning.":
            ["Разделите страницу «О нас» на части и поставьте первую на утро понедельника.", "Podziel stronę O nas na części, a pierwszą zaplanuj na poniedziałek rano."],
        "Your busiest month since summer, and almost nothing left open.": ["Самый насыщенный месяц с лета, и почти ничего не осталось.", "Najbardziej pracowity miesiąc od lata i prawie nic nie zostało."],
        "Team call": ["Созвон с командой", "Rozmowa z zespołem"],
        "Lunch with Anna": ["Обед с Аней", "Obiad z Anną"],
        "Weekdays did the work; weekends stayed light, as you planned.": ["Всё сделано в будни, выходные остались лёгкими.", "Praca w dni robocze, weekendy lekkie, tak jak w planie."],
        "The portfolio moved from a domain to a template and two case studies.": ["Портфолио дошло от домена до шаблона и двух кейсов.", "Portfolio przeszło od domeny do szablonu i dwóch case studies."],
        "Savings for Japan are on schedule: four transfers out of ten.": ["Накопления на Японию идут по плану: четыре перевода из десяти.", "Oszczędności na Japonię idą zgodnie z planem: cztery przelewy z dziesięciu."],
        "Keep Mondays for planning: the weeks that started with it finished best.": ["Оставьте понедельники для плана: такие недели заканчивались лучше всего.", "Zostaw poniedziałki na planowanie: takie tygodnie kończyły się najlepiej."],
        "A year of small, steady days: a goal reached every few months.": ["Год спокойных ровных дней: по цели раз в несколько месяцев.", "Rok małych, równych dni: cel co kilka miesięcy."],
        "You ran your first 10 km in October and kept going.": ["В октябре вы пробежали первые 10 км и не остановились.", "W październiku pierwsze 10 km, a potem dalej."],
        "Twelve books read. The reading goal is done.": ["Двенадцать книг прочитано. Цель достигнута.", "Dwanaście książek przeczytanych. Cel osiągnięty."],
        "July was quiet: a week off, then a strong August.": ["Июль был тихим: неделя отдыха, потом сильный август.", "Lipiec był spokojny: tydzień wolnego, potem mocny sierpień."],
        "Pick the one goal for January and give it the first hour of each Monday.": ["Выберите одну цель на январь и отдайте ей первый час понедельника.", "Wybierz jeden cel na styczeń i daj mu pierwszą godzinę poniedziałku."],
    ]
}
