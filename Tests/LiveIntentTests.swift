import Foundation

@main
struct LiveIntentTests {
    static func main() {
        expect(LiveIntent.parse("Создай документ в тексте с текстом \"Привет, мир\".") == .create("Привет, мир"))
        expect(LiveIntent.parse("Добавь текст, вторая строка.") == .append("вторая строка"))
        expect(LiveIntent.parse("Создай документ с текстом — это черновик из лайф.") == .create("это черновик из лайф"))
        expect(LiveIntent.parse("Добавь строку. Вторая строка.") == .append("Вторая строка"))
        expect(LiveIntent.parse("Добавь строку, вторая строка.") == .append("вторая строка"))
        expect(LiveIntent.parse("Открой ГРФ и покажи нагрузку на стейдж за последние 3 часа.")
               == .question("Открой ГРФ и покажи нагрузку на стейдж за последние 3 часа."))
        expect(LiveIntent.parse("Нажми Save") == .press("Save"))
        expect(LiveIntent.parse("type hello into Search") == .type("hello", "Search"))
        expect(LiveIntent.steps("Нажми File, затем нажми Save") == [.press("File"), .press("Save")])
        expect(LiveIntent.steps("создай документ с текстом Hello and then добавь текст world")
               == [.create("Hello"), .append("world")])
        for (phrase, expected) in [("Стоп!", LiveIntent.stop), ("подожди.", .pause),
                                   ("продолжай", .resume), ("дальше я сам", .stop)] {
            expect(LiveIntent.parse(phrase) == expected)
        }
        for phrase in ["не стоп", "не останавливайся", "подожди минуту", "continue writing"] {
            expect(LiveIntent.parse(phrase) == .question(phrase))
        }
        for secret in ["пароль 123", "API key", "Bearer abc", "ghp_abc", "4111 1111 1111 1111",
                       "https://user:pass@example.com"] {
            expect(LiveScope.sensitive(secret))
        }
        expect(!LiveScope.sensitive("Покажи нагрузку stage за три часа"))
        expect(LiveScope.allows("com.apple.TextEdit", allowed: "COM.APPLE.TEXTEDIT, com.example.app", denied: ""))
        expect(!LiveScope.allows("com.apple.TextEdit", allowed: "com.apple.TextEdit", denied: "COM.APPLE.TEXTEDIT"))
        expect(!LiveScope.allows("com.other.app", allowed: "com.apple.TextEdit", denied: ""))
        expect(!LiveScope.allows("", allowed: "", denied: ""))
        let table = """
        #1 AXButton "Save" @(10, 20)
        #2 AXTextField "Search" @(20, 30)
        #3 AXButton "Disabled" @(30, 40) (disabled)
        #4 AXButton "Unavailable" @(30, 40) (Disabled)
        #5 AXSecureTextField "Account" @(40, 50)
        #6 AXTextField "Account" @(40, 50) (secure)
        #7 AXTextField "Password" @(40, 50)
        #0 AXButton "Invalid" @(0, 0)
        #8 AXButton "user@example.com" @(0, 0)
        invalid
        """
        expect(LiveElement.parse(table) == [LiveElement(number: 1, role: "AXButton", label: "Save"),
                                            LiveElement(number: 2, role: "AXTextField", label: "Search")])
        print("Live intent: passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, line: Int = #line) {
        guard condition() else { fatalError("LiveIntentTests failed at line \(line)") }
    }
}
