// «Ключі» (D-020; ark-hub D-003, D-004): карта, где лежит то, что нельзя потерять, — без самих секретов.
// Отдельная модель: вне ArkSection и lists.*, без вложений. Хранится только в Keychain этого Mac
// (WhenUnlockedThisDeviceOnly, без синхронизации) — в collection.json, экспорт, CSV и общий PDF ковчега не попадает.
import Foundation
import Security

/// Группа пам'ятки; порядок показа и печати — Pack 2.4 (от близкого к сложному). Сырые значения не менялись.
enum KeysGroup: String, Codable, CaseIterable {
    case family, documents, money, health, accounts, devices
}

/// Позиция шаблона: вопрос «де?», а не название секрета. Интерфейс — uk + en (D-012).
struct KeysTemplateItem: Equatable {
    var id: String, group: KeysGroup, en: String, uk: String
    var question: String { Bundle.main.preferredLocalizations.first == "uk" ? uk : en }
}

enum KeysTemplate {
    // 23 позиции — таблица D-004 (ark-hub d9eb840).
    static let items: [KeysTemplateItem] = [
        .init(id: "keys.family-first-steps", group: .family,
              en: "Where is the first-steps note for your family?",
              uk: "Де пам'ятка з першими кроками для рідних?"),
        .init(id: "keys.family-will", group: .family,
              en: "Where are the will and powers of attorney (the original, or which notary)?",
              uk: "Де заповіт і довіреності (де оригінал / у якого нотаріуса)?"),
        .init(id: "keys.id-documents", group: .documents,
              en: "Where are the passports (ID card, international), tax number and registration extract?",
              uk: "Де паспорти (ID-картка, закордонний), РНОКПП, витяг про реєстрацію?"),
        .init(id: "keys.certificates", group: .documents,
              en: "Where are the birth and marriage certificates?",
              uk: "Де свідоцтва про народження й шлюб?"),
        .init(id: "keys.property", group: .documents,
              en: "Where are the original property and land documents?",
              uk: "Де оригінали документів на нерухомість і землю?"),
        .init(id: "keys.car", group: .documents,
              en: "Where are the car documents?",
              uk: "Де документи на авто?"),
        .init(id: "keys.military-work", group: .documents,
              en: "Where are the military registration documents and employment record book?",
              uk: "Де військово-облікові документи, трудова книжка?"),
        .init(id: "keys.crypto-wallet", group: .money,
              en: "Where are the crypto wallet recovery instructions?",
              uk: "Де інструкція відновлення криптогаманця?"),
        .init(id: "keys.banks", group: .money,
              en: "Where is the list of banks, accounts and safe deposit boxes?",
              uk: "Де перелік банків, рахунків і скриньок?"),
        .init(id: "keys.card-blocking", group: .money,
              en: "Where is the card-blocking note?",
              uk: "Де пам'ятка блокування карток?"),
        .init(id: "keys.insurance", group: .money,
              en: "Where are the insurance policies?",
              uk: "Де страхові поліси?"),
        .init(id: "keys.payments", group: .money,
              en: "Where is the list of loans, subscriptions and regular payments (including domains)?",
              uk: "Де перелік кредитів, підписок і регулярних платежів (зокрема доменів)?"),
        .init(id: "keys.medical-folder", group: .health,
              en: "Where is the folder with medical documents?",
              uk: "Де тека з медичними документами?"),
        .init(id: "keys.apple-recovery", group: .accounts,
              en: "Where is the Apple Account recovery key?",
              uk: "Де ключ відновлення облікового запису Apple?"),
        .init(id: "keys.apple-legacy", group: .accounts,
              en: "Where is the access key for your Apple Legacy Contact?",
              uk: "Де ключ доступу для контакту спадщини Apple?"),
        .init(id: "keys.main-email", group: .accounts,
              en: "Where is the main email recovery (and the Google Inactive Account Manager plan)?",
              uk: "Де відновлення основної пошти (і план у Менеджері неактивних акаунтів Google)?"),
        .init(id: "keys.password-manager", group: .accounts,
              en: "Where is the password manager emergency kit?",
              uk: "Де аварійний набір менеджера паролів?"),
        .init(id: "keys.backup-codes", group: .accounts,
              en: "Where are the backup codes and hardware sign-in keys?",
              uk: "Де резервні коди та апаратні ключі входу?"),
        .init(id: "keys.qes", group: .accounts,
              en: "Where is the qualified e-signature (KEP / Diia.Signature)?",
              uk: "Де КЕП / Дія.Підпис?"),
        .init(id: "keys.filevault", group: .devices,
              en: "Where is the FileVault recovery key?",
              uk: "Де ключ відновлення FileVault?"),
        .init(id: "keys.data-backup", group: .devices,
              en: "Where is the data backup?",
              uk: "Де резервна копія даних?"),
        .init(id: "keys.phone-number", group: .devices,
              en: "Where are the SIM card, PUK and contract for the banking phone number?",
              uk: "Де SIM-картка, PUK і договір для фінансового номера?"),
        .init(id: "keys.vault-instructions", group: .devices,
              en: "Where are the instructions for opening the encrypted vault?",
              uk: "Де інструкція відкриття зашифрованого сейфа?"),
    ]
    static let ids = Set(items.map(\.id))
}

/// Строка карты. Только место хранения и флажки — ни секретов, ни держателей долей, ни контактов (Codex №2).
struct KeyEntry: Codable, Equatable, Identifiable {
    /// `keys.<шаблон>` или `keys.own.<UUID>`.
    var id: String
    /// Свой вопрос и группа — только у своих позиций; у шаблонных берутся из шаблона.
    var question: String? = nil
    var group: KeysGroup? = nil
    /// Ответ «де»: короткий текст, разбор не делаем.
    var location = ""
    var inVault = false
    var split = false
    /// «Є» — не отдельная галочка, а заполненное «де» (Pack 2.3). Старое поле `have` в Keychain при чтении пропускается.
    var have: Bool { !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// «Сейф відкривається без мережі» — только при `inVault`. Ставится лишь `KeysMap.confirm`.
    fileprivate(set) var vaultChecked = false
    /// «Відновлення перевірено на навчальних частках» — только при `split`. Ставится лишь `KeysMap.confirm`.
    fileprivate(set) var drillChecked = false

    /// Нормальная форма: длина в пределе, отметки без своего флажка не держатся. Обрезка «де» меняет место —
    /// проверка относилась к другому тексту, обе отметки сбрасываются.
    fileprivate func normalized() -> KeyEntry {
        var e = self
        e.location = String(e.location.prefix(KeysMap.maxLength))
        if e.location != location { e.vaultChecked = false; e.drillChecked = false }
        if let q = e.question { e.question = String(q.prefix(KeysMap.maxLength)) }
        if !e.inVault { e.vaultChecked = false }
        if !e.split { e.drillChecked = false }
        return e
    }
}

struct KeysMap: Codable, Equatable {
    /// Заполненные шаблонные и свои позиции; незаполненная шаблонная здесь отсутствует. Меняются только методами ниже.
    private(set) var entries: [KeyEntry] = []
    /// Скрытые позиции: запись остаётся, «Видалити запис» — отдельно.
    private(set) var hidden: Set<String> = []

    static let maxLength = 300, maxOwn = 200

    enum Check { case vault, drill }

    init() {}

    /// Из Keychain — тоже через нормальную форму: отметка без флажка отбрасывается.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = try c.decode([KeyEntry].self, forKey: .entries).map { $0.normalized() }
        hidden = try c.decode(Set<String>.self, forKey: .hidden)
    }
    private enum CodingKeys: String, CodingKey { case entries, hidden }

    /// Позиция по id: сохранённая или пустая шаблонная; nil — такой нет.
    func entry(_ id: String) -> KeyEntry? {
        entries.first { $0.id == id } ?? (KeysTemplate.ids.contains(id) ? KeyEntry(id: id) : nil)
    }

    /// Правка позиции; шаблонная создаётся при первой правке. Отметки проверки правкой не задаются: «де» и флажки
    /// по итогу те же — отметки берутся из текущей записи (устаревший черновик не вернёт снятое подтверждение),
    /// изменились — обе сбрасываются: проверка относилась к прежнему состоянию. Ставит отметки только `confirm`.
    mutating func update(_ id: String, _ change: (inout KeyEntry) -> Void) {
        guard let old = entry(id) else { return }
        var e = old
        change(&e)
        e.id = old.id
        e = e.normalized()
        let same = e.location == old.location && e.inVault == old.inVault && e.split == old.split
        e.vaultChecked = same && old.vaultChecked
        e.drillChecked = same && old.drillChecked
        store(e)
    }

    /// Подтвердить или снять проверку; подтвердить можно только при своём флажке.
    mutating func confirm(_ id: String, _ check: Check, _ on: Bool = true) {
        guard var e = entry(id) else { return }
        switch check {
        case .vault: guard e.inVault || !on else { return }; e.vaultChecked = on
        case .drill: guard e.split || !on else { return }; e.drillChecked = on
        }
        store(e)
    }

    private mutating func store(_ e: KeyEntry) {
        if let i = entries.firstIndex(where: { $0.id == e.id }) { entries[i] = e } else { entries.append(e) }
    }

    /// Своя позиция; nil — пустой вопрос или предел.
    @discardableResult
    mutating func addOwn(question: String, group: KeysGroup) -> String? {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, entries.filter({ $0.question != nil }).count < Self.maxOwn else { return nil }
        let e = KeyEntry(id: "keys.own." + UUID().uuidString, question: String(q.prefix(Self.maxLength)), group: group)
        entries.append(e)
        return e.id
    }

    /// «Видалити запис»: своя исчезает, шаблонная возвращается к пустой. Напечатанные копии это не отзывает.
    mutating func delete(_ id: String) {
        entries.removeAll { $0.id == id }
        if !KeysTemplate.ids.contains(id) { hidden.remove(id) }
    }

    mutating func setHidden(_ id: String, _ on: Bool) {
        guard entry(id) != nil else { return }
        if on { hidden.insert(id) } else { hidden.remove(id) }
    }
}

/// Keychain этого Mac: data protection keychain, WhenUnlockedThisDeviceOnly, без синхронизации (Codex №1).
/// На новый Mac и в резервные копии с переносом карта не переезжает — для этого бумага.
/// Приложение — `KeysVault.app`; тесты — тот же код со своей записью, настоящую карту не трогают.
struct KeysVault {
    /// Рабочая служба Keychain. Тестовые записи — только в `testService`: с рабочей они физически не пересекаются.
    static let service = "com.dikairos.offlinekit.keys"
    static let testService = "com.dikairos.offlinekit.keys.tests"
    /// Процесс — тестовый хост: XCTest загружен или xcodebuild передал конфигурацию теста.
    static let isTestHost = NSClassFromString("XCTestCase") != nil
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    /// Запись приложения; в тестовом хосте — запись процесса в `testService`, рабочая карта недостижима.
    static let app = isTestHost ? KeysVault(service: testService, account: "host-" + UUID().uuidString)
                                : KeysVault(service: service, account: "map")
    let service: String
    let account: String

    struct Failure: Error, Equatable { var status: OSStatus }

    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrSynchronizable as String: false]
    }

    /// Карта из Keychain; записи нет — пустая карта. Нечитаемые данные — ошибка, не тихая подмена пустой.
    func load() throws(Failure) -> KeysMap {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return KeysMap() }
        guard status == errSecSuccess, let data = out as? Data else { throw Failure(status: status) }
        do { return try JSONDecoder().decode(KeysMap.self, from: data) } catch { throw Failure(status: errSecDecode) }
    }

    func save(_ map: KeysMap) throws(Failure) {
        guard let data = try? JSONEncoder().encode(map) else { throw Failure(status: errSecParam) }
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(base.merging(attrs) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    /// Стереть запись; её и так нет — тоже успех. Любой другой ответ Keychain — ошибка.
    func erase() throws(Failure) {
        let status = SecItemDelete(base as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
