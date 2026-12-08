import Foundation

/// Local, deterministic matching for confirmed saved places shown on Home.
///
/// This intentionally works only with the `Place` values already in memory. It
/// does not ask a provider to complete a query or turn a clue into a place.
struct SaveHomeSearch {
    var filters: [String] = []
    var draft: String = ""

    var isActive: Bool {
        !filters.isEmpty || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func commitDraft() {
        let chunks = Self.chips(from: draft)
        defer { draft = "" }

        for chunk in chunks where !filters.contains(where: { Self.equivalent($0, chunk) }) {
            filters.append(chunk)
        }
    }

    mutating func removeFilter(_ filter: String) {
        guard let index = filters.firstIndex(where: { Self.equivalent($0, filter) }) else { return }
        filters.remove(at: index)
    }

    mutating func clear() {
        filters = []
        draft = ""
    }

    /// Metro-level city for D2 switching. Prefers recognized aliases so
    /// "Shibuya City, Tokyo" and "Dusit, Bangkok" resolve to Tokyo / Bangkok.
    /// Shared country recognition for metro matching and fallback city grouping.
    static func countryToken(in address: String) -> String? {
        SaveAddressLocality.country(in: address)
    }

    static func metroKey(in address: String) -> String? {
        SaveAddressLocality.resolve(address)?.metroKey
    }

    /// Allowlisted metro only when a locality component matches and the
    /// parsed region does not contradict the alias (Paris TX, London ON,
    /// Los Angeles TX).
    static func metroAlias(for parsed: SaveAddressLocality.Parsed) -> String? {
        City.ordered.first { $0.accepts(parsed) }?.rawValue
    }

    static func metroName(in address: String, traditionalChinese: Bool) -> String? {
        metroName(in: address, language: traditionalChinese ? .traditionalChinese : .english)
    }

    static func metroName(in address: String, language: AppLanguage) -> String? {
        guard let key = metroKey(in: address) else { return nil }
        return cityLabel(for: key, language: language)
    }

    static func cityLabel(for value: String, traditionalChinese: Bool) -> String? {
        cityLabel(for: value, language: traditionalChinese ? .traditionalChinese : .english)
    }

    static func cityLabel(for value: String, language: AppLanguage) -> String? {
        guard let city = City(rawValue: value) else { return nil }
        switch city {
        case .taipei:
            return language.localized(english: "Taipei", traditionalChinese: "台北", simplifiedChinese: "台北", japanese: "台北", korean: "타이베이")
        case .newTaipei:
            return language.localized(english: "New Taipei", traditionalChinese: "新北", simplifiedChinese: "新北", japanese: "新北", korean: "신베이")
        case .taoyuan:
            return language.localized(english: "Taoyuan", traditionalChinese: "桃園", simplifiedChinese: "桃园", japanese: "桃園", korean: "타오위안")
        case .taichung:
            return language.localized(english: "Taichung", traditionalChinese: "台中", simplifiedChinese: "台中", japanese: "台中", korean: "타이중")
        case .tainan:
            return language.localized(english: "Tainan", traditionalChinese: "台南", simplifiedChinese: "台南", japanese: "台南", korean: "타이난")
        case .kaohsiung:
            return language.localized(english: "Kaohsiung", traditionalChinese: "高雄", simplifiedChinese: "高雄", japanese: "高雄", korean: "가오슝")
        case .keelung:
            return language.localized(english: "Keelung", traditionalChinese: "基隆", simplifiedChinese: "基隆", japanese: "基隆", korean: "지룽")
        case .hsinchu:
            return language.localized(english: "Hsinchu", traditionalChinese: "新竹", simplifiedChinese: "新竹", japanese: "新竹", korean: "신주")
        case .chiayi:
            return language.localized(english: "Chiayi", traditionalChinese: "嘉義", simplifiedChinese: "嘉义", japanese: "嘉義", korean: "자이")
        case .tokyo:
            return language.localized(english: "Tokyo", traditionalChinese: "東京", simplifiedChinese: "东京", japanese: "東京", korean: "도쿄")
        case .losAngeles:
            return language.localized(english: "Los Angeles", traditionalChinese: "洛杉磯", simplifiedChinese: "洛杉矶", japanese: "ロサンゼルス", korean: "로스앤젤레스")
        case .bangkok:
            return language.localized(english: "Bangkok", traditionalChinese: "曼谷", simplifiedChinese: "曼谷", japanese: "バンコク", korean: "방콕")
        case .kyoto:
            return language.localized(english: "Kyoto", traditionalChinese: "京都", simplifiedChinese: "京都", japanese: "京都", korean: "교토")
        case .osaka:
            return language.localized(english: "Osaka", traditionalChinese: "大阪", simplifiedChinese: "大阪", japanese: "大阪", korean: "오사카")
        case .newYork:
            return language.localized(english: "New York", traditionalChinese: "紐約", simplifiedChinese: "纽约", japanese: "ニューヨーク", korean: "뉴욕")
        case .sanFrancisco:
            return language.localized(english: "San Francisco", traditionalChinese: "舊金山", simplifiedChinese: "旧金山", japanese: "サンフランシスコ", korean: "샌프란시스코")
        case .seoul:
            return language.localized(english: "Seoul", traditionalChinese: "首爾", simplifiedChinese: "首尔", japanese: "ソウル", korean: "서울")
        case .singapore:
            return language.localized(english: "Singapore", traditionalChinese: "新加坡", simplifiedChinese: "新加坡", japanese: "シンガポール", korean: "싱가포르")
        case .hongKong:
            return language.localized(english: "Hong Kong", traditionalChinese: "香港", simplifiedChinese: "香港", japanese: "香港", korean: "홍콩")
        case .paris:
            return language.localized(english: "Paris", traditionalChinese: "巴黎", simplifiedChinese: "巴黎", japanese: "パリ", korean: "파리")
        case .london:
            return language.localized(english: "London", traditionalChinese: "倫敦", simplifiedChinese: "伦敦", japanese: "ロンドン", korean: "런던")
        case .shanghai:
            return language.localized(english: "Shanghai", traditionalChinese: "上海", simplifiedChinese: "上海", japanese: "上海", korean: "상하이")
        case .beijing:
            return language.localized(english: "Beijing", traditionalChinese: "北京", simplifiedChinese: "北京", japanese: "北京", korean: "베이징")
        case .guangzhou:
            return language.localized(english: "Guangzhou", traditionalChinese: "廣州", simplifiedChinese: "广州", japanese: "広州", korean: "광저우")
        case .shenzhen:
            return language.localized(english: "Shenzhen", traditionalChinese: "深圳", simplifiedChinese: "深圳", japanese: "深セン", korean: "선전")
        case .chengdu:
            return language.localized(english: "Chengdu", traditionalChinese: "成都", simplifiedChinese: "成都", japanese: "成都", korean: "청두")
        }
    }

    func matchingPlaces(in places: [Place]) -> [Place] {
        let activeQueries = filters + [draft]
        let constraints = activeQueries.flatMap(Self.constraints(from:))
        guard !constraints.isEmpty else { return places }

        return places.filter { place in
            constraints.allSatisfy { $0.matches(place) }
        }
    }

    /// Parity fixtures have no live `Place`. Prefer `matchingPlaces(in:)` when
    /// the row still carries the confirmed place.
    func matchesLibraryPlace(name: String, address: String, note: String = "") -> Bool {
        let constraints = (filters + [draft]).flatMap(Self.constraints(from:))
        guard !constraints.isEmpty else { return true }
        let haystack = Self.normalize([name, address, note].joined(separator: " "))
        return constraints.allSatisfy { constraint in
            switch constraint {
            case let .category(category):
                return (Self.categoryAliases[category] ?? []).contains {
                    Self.contains(alias: $0, in: haystack)
                }
            case let .city(city):
                return city.matches(address: address) || city.matches(address: haystack)
            case let .text(term):
                return haystack.contains(term)
            }
        }
    }
}

enum SaveHomeReviewQueue {
    static func isSourceClue(_ candidate: PlaceReviewCandidate) -> Bool {
        candidate.status.lowercased() == "source_only" || !candidate.hasSavableLocation
    }

    static func isHomePreview(_ candidate: PlaceReviewCandidate) -> Bool {
        let status = candidate.status.lowercased()
        if ["failed", "rejected"].contains(status) { return false }
        if isSourceClue(candidate) { return true }
        return candidate.hasSavableLocation
            && ["review", "confirmed", "needs_more_evidence"].contains(status)
    }

    /// Review Candidates stay first so a Source Clue never hides an actionable match.
    static func previewIDs(in candidates: [PlaceReviewCandidate]) -> [String] {
        candidates
            .filter(isHomePreview)
            .sorted { lhs, rhs in
                let lhsSource = isSourceClue(lhs)
                let rhsSource = isSourceClue(rhs)
                if lhsSource != rhsSource { return !lhsSource }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map(\.id.uuidString)
    }
}

/// Same distinction shown by the existing Saves queue.
struct SaveHomeReviewCounts: Equatable {
    let candidates: Int
    let sources: Int
    var total: Int { candidates + sources }

    init(_ items: [PlaceReviewCandidate]) {
        sources = items.filter(SaveHomeReviewQueue.isSourceClue).count
        candidates = items.count - sources
    }
}

private extension SaveHomeSearch {
    enum Constraint: Hashable {
        case category(PlaceCategory)
        case city(City)
        case text(String)

        func matches(_ place: Place) -> Bool {
            switch self {
            case let .category(category):
                return place.category == category
            case let .city(city):
                return city.matches(address: place.address)
            case let .text(term):
                return Self.searchableMetadata(for: place).contains(term)
            }
        }

        private static func searchableMetadata(for place: Place) -> String {
            let values = [
                place.name,
                place.address,
                place.note ?? "",
                place.category.displayName,
            ] +
                (place.vibeTags ?? []) +
                (place.placeHighlights ?? []) +
                (place.accessNotes ?? []) +
                place.savedRecommendedItems.map(\.name)

            return SaveHomeSearch.normalize(values.joined(separator: " "))
        }
    }

    enum City: String, CaseIterable, Hashable {
        case taipei
        case newTaipei
        case taoyuan
        case taichung
        case tainan
        case kaohsiung
        case keelung
        case hsinchu
        case chiayi
        case tokyo
        case losAngeles
        case bangkok
        case kyoto
        case osaka
        case newYork
        case sanFrancisco
        case seoul
        case singapore
        case hongKong
        case paris
        case london
        case shanghai
        case beijing
        case guangzhou
        case shenzhen
        case chengdu

        static let ordered = allCases.sorted {
            if $0.longestAliasLength != $1.longestAliasLength {
                return $0.longestAliasLength > $1.longestAliasLength
            }
            return $0.rawValue < $1.rawValue
        }

        private var longestAliasLength: Int {
            aliases.map { SaveHomeSearch.normalize($0).count }.max() ?? 0
        }

        var aliasesByLength: [String] {
            aliases.sorted {
                let lhsLength = SaveHomeSearch.normalize($0).count
                let rhsLength = SaveHomeSearch.normalize($1).count
                if lhsLength != rhsLength { return lhsLength > rhsLength }
                return $0 < $1
            }
        }

        var aliases: [String] {
            switch self {
            case .taipei: return ["taipei city", "taipeicity", "taipei", "台北市", "臺北市", "台北", "臺北"]
            case .newTaipei: return ["new taipei city", "new taipei", "newtaipei", "新北市", "新北"]
            case .taoyuan: return ["taoyuan", "桃園", "桃园"]
            case .taichung: return ["taichung", "台中", "臺中"]
            case .tainan: return ["tainan", "台南", "臺南"]
            case .kaohsiung: return ["kaohsiung", "高雄"]
            case .keelung: return ["keelung", "基隆"]
            case .hsinchu: return ["hsinchu", "新竹"]
            case .chiayi: return ["chiayi", "嘉義", "嘉义"]
            case .tokyo: return ["tokyo", "東京都", "东京都", "東京", "东京"]
            case .losAngeles: return ["los angeles", "losangeles", "洛杉磯", "洛杉矶"]
            case .bangkok: return ["bangkok", "曼谷"]
            case .kyoto: return ["kyoto", "京都市", "京都"]
            case .osaka: return ["osaka", "大阪"]
            case .newYork: return ["new york city", "new york", "newyork", "紐約市", "纽约市", "紐約", "纽约"]
            case .sanFrancisco: return ["san francisco", "sanfrancisco", "舊金山", "旧金山"]
            case .seoul: return ["seoul", "首爾", "首尔"]
            case .singapore: return ["singapore", "新加坡"]
            case .hongKong: return ["hong kong", "hongkong", "香港"]
            case .paris: return ["paris", "巴黎"]
            case .london: return ["london", "倫敦", "伦敦"]
            case .shanghai: return ["shanghai", "上海"]
            case .beijing: return ["beijing", "北京"]
            case .guangzhou: return ["guangzhou", "廣州", "广州"]
            case .shenzhen: return ["shenzhen", "深圳"]
            case .chengdu: return ["chengdu", "成都"]
            }
        }

        func matches(address: String) -> Bool {
            let normalizedAddress = SaveHomeSearch.normalize(address)
            let aliasHit: Bool
            switch self {
            case .taipei:
                aliasHit = aliases.contains { alias in
                    SaveHomeSearch.contains(alias: alias, in: normalizedAddress) &&
                        !SaveHomeSearch.contains(alias: "new taipei", in: normalizedAddress) &&
                        !normalizedAddress.contains("新北")
                }
            case .kyoto:
                // 東京都 contains 京都 as a substring, but is a Tokyo address.
                guard !normalizedAddress.contains("東京都"), !normalizedAddress.contains("东京都") else { return false }
                aliasHit = aliases.contains { SaveHomeSearch.contains(alias: $0, in: normalizedAddress) }
            default:
                aliasHit = aliases.contains { SaveHomeSearch.contains(alias: $0, in: normalizedAddress) }
            }
            return aliasHit && fitsAdministrativeRegion(address)
        }

        func accepts(_ parsed: SaveAddressLocality.Parsed) -> Bool {
            if parsed.isCJK, !matchesCJKLocality(parsed.label) { return false }
            return hasLocalityComponent(in: parsed.address) && fits(parsed)
        }

        /// `東京都府中市` contains the Tokyo prefecture alias but its city is 府中市.
        private func matchesCJKLocality(_ label: String) -> Bool {
            let locality = SaveAddressLocality.normalizeToken(label)
            return aliases.contains { alias in
                let normalizedAlias = SaveAddressLocality.normalizeToken(alias)
                if locality == normalizedAlias { return true }
                guard normalizedAlias.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else {
                    return false
                }
                guard locality.hasPrefix(normalizedAlias) else { return false }
                let suffix = locality.dropFirst(normalizedAlias.count)
                return normalizedAlias.last.map { "市都府縣县".contains($0) } == true
                    || suffix.first.map { "市都府縣县".contains($0) } == true
            }
        }

        /// A street named London Road is not evidence that its city is London.
        /// Keep free-text search matching separate from structured city grouping.
        func hasLocalityComponent(in address: String) -> Bool {
            let components = address.split(separator: ",").map {
                SaveAddressLocality.normalizeToken(SaveAddressLocality.strippingPostalCode(from: String($0)))
            }
            return components.contains { component in
                aliases.contains { alias in
                    let normalizedAlias = SaveAddressLocality.normalizeToken(alias)
                    if component == normalizedAlias { return true }
                    // Compact East Asian addresses begin with their municipality:
                    // 台北市大安區 / 東京都渋谷区 / 大阪府大阪市.
                    guard normalizedAlias.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else { return false }
                    var locality = component
                    for country in ["台灣", "臺灣", "台湾", "日本", "中國", "中国"] where locality.hasPrefix(country) {
                        locality.removeFirst(country.count)
                    }
                    locality = String(locality.drop(while: { $0.isNumber || $0 == "-" || $0.isWhitespace }))
                    guard locality.hasPrefix(normalizedAlias) else { return false }
                    let suffix = locality.dropFirst(normalizedAlias.count)
                    if self == .hongKong {
                        // Hong Kong has no 市 marker. Accept explicit locality
                        // prefixes, not streets such as 香港路 in another city.
                        return ["中環", "中环", "中西區", "中西区", "灣仔", "湾仔", "九龍", "九龙", "新界"].contains {
                            suffix.hasPrefix($0)
                        }
                    }
                    return normalizedAlias.last.map { "市都府縣县".contains($0) } == true
                        || suffix.first.map { "市都府縣县".contains($0) } == true
                }
            }
        }

        /// Allowlisted aliases stay canonical unless the address names a
        /// different country, US state, or non-US region (London, Ontario).
        private func fitsAdministrativeRegion(_ address: String) -> Bool {
            guard let parsed = SaveAddressLocality.parse(address) else { return true }
            return fits(parsed)
        }

        private func fits(_ parsed: SaveAddressLocality.Parsed) -> Bool {
            if SaveAddressLocality.signalsUnitedStates(parsed), !isUnitedStatesMetro {
                return false
            }
            if let region = parsed.region,
               let regionCountry = SaveAddressLocality.countryForAdminRegion(region),
               !homeCountries.contains(regionCountry) {
                return false
            }
            if isUnitedStatesMetro, let region = parsed.region {
                return homeUSStates.contains(region)
            }
            guard let country = parsed.country else { return true }
            return homeCountries.contains(country)
        }

        private var isUnitedStatesMetro: Bool {
            switch self {
            case .losAngeles, .newYork, .sanFrancisco: return true
            default: return false
            }
        }

        private var homeUSStates: Set<String> {
            switch self {
            case .losAngeles, .sanFrancisco: return ["ca"]
            case .newYork: return ["ny"]
            default: return []
            }
        }

        private var homeCountries: Set<String> {
            switch self {
            case .losAngeles, .newYork, .sanFrancisco:
                return ["united states"]
            case .taipei, .newTaipei, .taoyuan, .taichung, .tainan, .kaohsiung,
                 .keelung, .hsinchu, .chiayi:
                return ["taiwan"]
            case .tokyo, .kyoto, .osaka:
                return ["japan"]
            case .bangkok:
                return ["thailand"]
            case .seoul:
                return ["south korea"]
            case .singapore:
                return ["singapore"]
            case .hongKong:
                return ["hong kong", "china"]
            case .paris:
                return ["france"]
            case .london:
                return ["united kingdom"]
            case .shanghai, .beijing, .guangzhou, .shenzhen, .chengdu:
                return ["china"]
            }
        }
    }

    static func chips(from value: String) -> [String] {
        let constraints = constraints(from: value)
        guard !constraints.isEmpty else { return [] }

        return constraints.map { constraint in
            switch constraint {
            case let .category(category): return category.rawValue
            case let .city(city): return city.rawValue
            case let .text(term): return term
            }
        }
    }

    static func equivalent(_ lhs: String, _ rhs: String) -> Bool {
        constraints(from: lhs) == constraints(from: rhs)
    }

    static func constraints(from rawValue: String) -> [Constraint] {
        var remaining = normalize(rawValue)
        guard !remaining.isEmpty else { return [] }

        var result: [Constraint] = []
        for city in City.ordered where city.matches(address: remaining) {
            result.append(.city(city))
            city.aliasesByLength.forEach { remaining = removing(alias: $0, from: remaining) }
        }

        for category in PlaceCategory.allCases {
            let aliases = categoryAliases[category] ?? []
            guard aliases.contains(where: { contains(alias: $0, in: remaining) }) else { continue }
            result.append(.category(category))
            aliases
                .sorted { normalize($0).count > normalize($1).count }
                .forEach { remaining = removing(alias: $0, from: remaining) }
        }

        let residual = remaining
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty && (result.isEmpty || !["in", "at"].contains($0)) }
        result.append(contentsOf: residual.map(Constraint.text))
        return result
    }

    static let categoryAliases: [PlaceCategory: [String]] = [
        .food: ["food", "restaurant", "restaurants", "美食", "餐廳", "餐厅"],
        .cafe: ["coffee shops", "coffee shop", "coffee", "cafes", "café", "cafe", "咖啡店", "咖啡"],
        .bar: ["bars", "bar", "酒吧"],
        .attraction: ["attraction", "attractions", "景點", "景点"],
        .stay: ["stay", "hotel", "hotels", "住宿", "飯店", "饭店"],
        .shopping: ["shopping", "shop", "shops", "購物", "购物"],
    ]

    static func normalize(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: "臺", with: "台")
            .lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func contains(alias: String, in value: String) -> Bool {
        let normalizedAlias = normalize(alias)
        guard !normalizedAlias.isEmpty else { return false }
        if isASCIIPhrase(normalizedAlias) {
            return firstWordSequence(of: normalizedAlias, in: value) != nil
        }
        return value.contains(normalizedAlias)
    }

    static func removing(alias: String, from value: String) -> String {
        let normalizedAlias = normalize(alias)
        guard !normalizedAlias.isEmpty else { return value }
        if isASCIIPhrase(normalizedAlias) {
            var words = value.split(separator: " ").map(String.init)
            let needle = normalizedAlias.split(separator: " ").map(String.init)
            while let start = firstWordSequence(of: needle, in: words) {
                words.removeSubrange(start..<(start + needle.count))
            }
            return words.joined(separator: " ")
        }
        return value.replacingOccurrences(of: normalizedAlias, with: " ")
    }

    static func isASCIIPhrase(_ value: String) -> Bool {
        let words = value.split(separator: " ")
        return !words.isEmpty && words.allSatisfy { word in
            word.unicodeScalars.allSatisfy { scalar in
            (48...57).contains(scalar.value) ||
                (65...90).contains(scalar.value) ||
                (97...122).contains(scalar.value)
            }
        }
    }

    static func firstWordSequence(of alias: String, in value: String) -> Int? {
        firstWordSequence(
            of: alias.split(separator: " ").map(String.init),
            in: value.split(separator: " ").map(String.init)
        )
    }

    static func firstWordSequence(of needle: [String], in haystack: [String]) -> Int? {
        guard !needle.isEmpty, needle.count <= haystack.count else { return nil }
        return (0...(haystack.count - needle.count)).first { start in
            Array(haystack[start..<(start + needle.count)]) == needle
        }
    }

    /// Canadian provinces can appear without a country token.
    /// `London, Ontario` is not the UK `london` metro.
    static func nonUSAdminRegionCountry(in address: String) -> String? {
        guard let parsed = SaveAddressLocality.parse(address),
              let region = parsed.region,
              let country = SaveAddressLocality.countryForAdminRegion(region),
              country != "united states"
        else { return nil }
        return country
    }
}
