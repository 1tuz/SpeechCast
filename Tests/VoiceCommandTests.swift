import Foundation

@main
struct VoiceCommandTest {
    static func main() {
        typealias P = SpeechVoiceCommandParser
        let defaults = UserDefaults(suiteName: "voice-command-test")!
        defaults.removePersistentDomain(forName: "voice-command-test")
        let apps: [P.Target] = [
            .init(kind: .application, id: "onepassword", name: "1Password"),
            .init(kind: .application, id: "telegram", name: "Telegram", aliases: ["Телеграм", "Телега"]),
            .init(kind: .application, id: "telegram-beta", name: "Telegram Beta"),
            .init(kind: .application, id: "obsidium", name: "Obsidium", aliases: ["Обсидиум"]),
            .init(kind: .application, id: "safari", name: "Safari"),
            .init(kind: .application, id: "jira", name: "Jira", aliases: ["Джира"]),
            .init(kind: .customCommand, id: "clear", name: "Очистка кэша"),
            .init(kind: .shortcut, id: "work", name: "Рабочее окружение"),
            .init(kind: .quicklink, id: "link", name: "Документация"),
            .init(kind: .extensionCommand, id: "extension:issues/find", name: "Find Issue",
                  aliases: ["найди задачу", "поиск задач"]),
            .init(kind: .extensionCommand, id: "extension:issues/create", name: "Create Issue",
                  aliases: ["создай задачу"])
        ]
        var tested = 0
        func expect(_ text: String, _ expected: P.Resolution, line: Int = #line) {
            let actual = P.parse(
                text, targets: apps, aiTriggers: AIVoiceTriggerStore.normalizedTriggers(defaults: defaults))
            guard actual == expected else {
                fatalError("Line \(line): \(text): \(actual) != \(expected)")
            }
            tested += 1
        }
        expect("Открой Telegram", .action(.target(.application, "telegram")))
        expect("Открой телеграм", .action(.target(.application, "telegram")))
        expect("Открой телеграмм", .action(.target(.application, "telegram")))
        expect("Открой тетеграм", .action(.target(.application, "telegram")))
        expect("Открой тилеграм", .action(.target(.application, "telegram")))
        expect("Открой тлеграм", .action(.target(.application, "telegram")))
        expect("Открой телега", .action(.target(.application, "telegram")))
        // No hand-written Telegram aliases: Russian ASR still matches the Latin app name.
        let bareTelegram = [P.Target(kind: .application, id: "plain", name: "Telegram")]
        guard P.parse("Открой тетеграм", targets: bareTelegram)
                == .action(.target(.application, "plain")) else {
            fatalError("Universal fuzzy transliteration needs no per-app aliases")
        }
        tested += 1
        expect("Открой Telegram Beta", .action(.target(.application, "telegram-beta")))
        expect("Тини каст открой Обсидиум", .action(.target(.application, "obsidium")))
        expect("Тини-каст открой Обсидиум", .action(.target(.application, "obsidium")))
        expect("Открой Sfaari", .action(.target(.application, "safari")))
        expect("Открой Джира", .action(.target(.application, "jira")))
        expect("Запусти сценарий Рабочее окружение", .action(.target(.shortcut, "work")))
        expect("Выполни команду Очистка кэша", .action(.target(.customCommand, "clear")))
        expect("Открой ссылку Документация", .action(.target(.quicklink, "link")))
        expect("Запусти расширение Find Issue", .action(.target(.extensionCommand, "extension:issues/find")))
        expect("Запусти расширение Find Issue с текстом DEV-123",
               .action(.extensionInvocation("extension:issues/find", argument: "DEV-123")))
        expect("Найди задачу DEV-123",
               .action(.extensionInvocation("extension:issues/find", argument: "DEV-123")))
        expect("Создай задачу", .action(.target(.extensionCommand, "extension:issues/create")))
        expect("Отправь окно на рабочий стол 3", .action(.workspace(index: 3, moveWindow: true)))
        expect("Переключись на рабочий стол 3", .action(.workspace(index: 3, moveWindow: false)))
        expect("Отправь окно на рабочий стол 99", .unknown("Номер рабочего стола должен быть от 1 до 20"))
        expect("Поставь окно справа", .action(.window("right-half")))
        expect("Перемести окно вправо", .action(.window("move-right")))
        for (direction, command) in [("вправо", "move-right"), ("влево", "move-left"),
                                     ("вверх", "move-up"), ("вниз", "move-down")] {
            for verb in ["сдвинь", "перемести", "подвинь", "передвинь", "двинь",
                         "сдвинуть", "переместить", "подвинуть", "передвинуть", "двинуть"] {
                expect("\(verb) окно \(direction)", .action(.window(command)))
            }
        }
        expect("  ПОДВИНЬ,  ОКНО — ВПРАВО, пожалуйста! ", .action(.window("move-right")))
        expect("Пожалуйста, передвинь окно влево.", .action(.window("move-left")))
        expect("Перемести окно на правую половину", .action(.window("right-half")))
        expect("Окно вниз", .action(.window("bottom-half")))
        expect("Подвинь окно, пожалуйста!",
               .invalidWindowCommand("Укажи направление: влево, вправо, вверх или вниз"))
        expect("Как подвинуть окно вправо?", .notCommand)
        expect("Подвинь кресло", .notCommand)
        expect("Подвинь окно к соседнему столу", .notCommand)
        expect("Посмотри подвинь окно", .action(.aiPrompt(trigger: "посмотри", prompt: "подвинь окно")))
        AIVoiceTriggerStore.save([AIVoiceTrigger(trigger: "подвинь")], defaults: defaults)
        expect("Подвинь окно", .action(.aiPrompt(trigger: "подвинь", prompt: "окно")))
        AIVoiceTriggerStore.save([AIVoiceTriggerStore.builtin], defaults: defaults)
        expect("Отправь окно на следующий монитор", .action(.window("next-display")))
        expect("Громкость 25 процентов", .action(.volume(25)))
        expect("Сверни окно", .action(.window("minimize")))
        expect("Свернуть окно", .action(.window("minimize")))
        expect("Закрой окно", .action(.window("close-window")))
        expect("Закрыть окно", .action(.window("close-window")))
        expect("Закрой приложение", .action(.system("quit-front-app")))
        expect("Закрой телеграм", .action(.quitApp("telegram")))
        expect("Закрой приложение телеграм", .action(.quitApp("telegram")))
        expect("Закрой Джира", .action(.quitApp("jira")))
        expect("Закрой неизвестную программу", .unknown("Не найдено: неизвестную программу"))
        expect("Закрой его", .action(.quitLastApp))
        expect("Яркость двадцать пять", .action(.brightness(25)))
        expect("Яркость 50 процентов", .action(.brightness(50)))
        expect("Яркость ноль", .action(.brightness(0)))
        expect("Яркость 101", .unknown("Яркость должна быть числом от 0 до 100"))
        expect("Найди телеграм", .action(.builtIn("search", query: "телеграм")))
        expect("Поиск докер компоуз", .action(.builtIn("search", query: "докер компоуз")))
        expect("Громкость 101", .unknown("Громкость должна быть числом от 0 до 100"))
        expect("Найди файл docker-compose.yml", .action(.builtIn("files", query: "docker-compose.yml")))
        expect("Найди заметку Kubernetes", .action(.builtIn("searchNotes", query: "Kubernetes")))
        expect("Покажи историю буфера", .action(.builtIn("clipboard")))
        expect("Присоединись к следующей встрече", .action(.builtIn("meeting")))
        // ASR punctuation, politeness and spelled-out numbers must not push commands to the AI.
        expect("Открой телеграм.", .action(.target(.application, "telegram")))
        expect("Открой телеграм!", .action(.target(.application, "telegram")))
        expect("Открыть телеграмм", .action(.target(.application, "telegram")))
        expect("открой телеграм", .action(.target(.application, "telegram")))
        expect("Эм открой телеграм", .action(.target(.application, "telegram")))
        expect("Открой телеграм спасибо", .action(.target(.application, "telegram")))
        expect("Открой один пассворд", .action(.target(.application, "onepassword")))
        expect("Громкость двадцать пять", .action(.volume(25)))
        expect("Ну поставь громкость тридцать", .action(.volume(30)))
        expect("Установи громкость ноль", .action(.volume(0)))
        expect("Найди файл докер compose.", .action(.builtIn("files", query: "докер compose")))
        expect("Найди заметку Kubernetes!", .action(.builtIn("searchNotes", query: "Kubernetes")))
        // New direct mappings reuse already shipped Tinycast actions (no AI model).
        expect("Покажи рабочий стол", .action(.system("show-desktop")))
        expect("Окно в верхний правый угол", .action(.window("top-right-quarter")))
        expect("Окно на среднюю треть", .action(.window("center-third")))
        expect("Перемести окно вниз", .action(.window("move-down")))
        expect("Создай заметку", .action(.builtIn("createNote")))
        expect("Скопируй ссылку на встречу", .action(.builtIn("copyMeetingLink")))
        expect("Поиск по меню", .action(.builtIn("menuSearch")))
        expect("Вставь следующий элемент буфера", .action(.builtIn("pasteNext")))
        expect("Сделай скриншот", .action(.system("screenshot")))
        expect("Включи фокус", .action(.system("focus-mode")))
        expect("Режим фокусировки", .action(.system("focus-mode")))
        expect("Начни запись экрана", .action(.system("screen-recording")))
        expect("Переведи буфер", .action(.builtIn("translateClipboard")))
        // The Agents window opens by voice; a task itself and dictation never start by phrase.
        expect("Покажи агентов", .action(.builtIn("speechCastAgents")))
        expect("Открой агентов", .action(.builtIn("speechCastAgents")))
        expect("Покажи задачи агентов", .action(.builtIn("speechCastAgents")))
        expect("Надиктуй задачу агенту", .notCommand)
        expect("Запусти задачу для агента", .unknown("Не найдено: задачу для агента"))
        expect("Продиктуй агенту почини сборку", .notCommand)
        // Conservative ASR typo correction: verb or one fixed-phrase token, not arbitrary prose.
        expect("Отрой Telegram", .action(.target(.application, "telegram")))
        expect("Поствь окно справа", .action(.window("right-half")))
        expect("Покажи историю будера", .action(.builtIn("clipboard")))
        expect("Наиди файл docker-compose.yml", .action(.builtIn("files", query: "docker-compose.yml")))
        let customAliases = [P.Target(kind: .application, id: "myapp", name: "Claude",
                                       aliases: ["Клод", "Клауд"])]
        guard P.parse("Открой Клод", targets: customAliases)
                == .action(.target(.application, "myapp")) else {
            fatalError("User-defined spoken aliases must match cross-script application names")
        }
        tested += 1
        expect("Как открыть Telegram в macOS?", .notCommand)
        expect("Объясни как изменить громкость", .notCommand)
        expect("Выключи компьютер", .notCommand)
        expect("Открой неизвестную программу", .unknown("Не найдено: неизвестную программу"))
        expect("Открой т", .unknown("Не найдено: т"))
        let ambiguous = [
            P.Target(kind: .application, id: "a1", name: "Telegram"),
            P.Target(kind: .application, id: "a2", name: "Телеграм")
        ]
        guard case .ambiguous(let choices) = P.parse("Открой телеграм", targets: ambiguous),
              choices.count == 2 else {
            fatalError("Ambiguous target executed instead of offering a choice")
        }
        tested += 1
        expect("Начни фокус на сорок пять минут", .action(.focus(.start(profile: nil, minutes: 45))))
        expect("Запусти профиль работа на час", .action(.focus(.start(profile: "работа", minutes: 60))))
        expect("Пауза фокуса на 5 минут", .action(.focus(.pause(minutes: 5))))
        expect("Продолжи фокус", .action(.focus(.resume)))
        expect("Заверши фокус", .action(.focus(.stop)))
        expect("Заблокируй приложение Telegram", .action(.focus(.blockApplication("telegram"))))
        expect("Разреши сайт youtube.com на 5 минут", .action(.focus(.allowWebsite("youtube com", minutes: 5))))
        // The catalog's static example phrases must be parsed by the same command grammar.
        for item in P.builtinCatalog {
            for phrase in item.phrases {
                guard case .action = P.parse(phrase, targets: apps) else {
                    fatalError("Catalog advertises unsupported phrase: \(phrase)")
                }
                tested += 1
            }
        }
        print("Voice command parser: \(tested) assertions passed")
    }
}
