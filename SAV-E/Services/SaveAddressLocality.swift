import Foundation

/// One structural parse for Home locality labels and stable city IDs.
///
/// Rules:
/// 1. Identifiers always fold with `en_US_POSIX` — never `.current`.
/// 2. Country-aware admin handling is explicit for US / CA / AU, including
///    full state and province names. Bare two-letter tokens qualify only
///    when they are known codes for that country.
/// 3. CJK municipalities stop at prefecture / province suffixes (`県` `道`
///    `都` `省`, and `府` only in 大阪府 / 京都府). The label stays the
///    municipality; the stable ID keeps the prefecture so 府中市 in Tokyo
///    and Hiroshima stay apart.
/// 4. Metro aliases apply only when the parsed locality matches and the
///    recognized region or country does not contradict the alias.
struct SaveAddressLocality: Equatable {
    let label: String
    let cityID: String
    let metroKey: String?
    let region: String?
    let country: String?

    static let locale = Locale(identifier: "en_US_POSIX")

    struct Parsed: Equatable {
        let address: String
        let label: String
        let stableLocality: String
        let region: String?
        let country: String?
        let isCJK: Bool
    }

    private struct ResolveCacheKey: Hashable {
        let address: String
        let prefersTraditional: Bool
    }

    private static let resolveCacheLock = NSLock()
    private static let resolveCacheMaxEntries = 4_096
    private static var resolveCache: [ResolveCacheKey: SaveAddressLocality?] = [:]

    static func resolve(_ address: String) -> SaveAddressLocality? {
        let prefersTraditional = SavePlaceScriptNormalizer.prefersTraditionalChinese()
        let cacheKey = ResolveCacheKey(address: address, prefersTraditional: prefersTraditional)
        resolveCacheLock.lock()
        if let cached = resolveCache[cacheKey] {
            resolveCacheLock.unlock()
            return cached
        }
        resolveCacheLock.unlock()

        let computed: SaveAddressLocality?
        if let parsed = parse(address) {
            let metro = SaveHomeSearch.metroAlias(for: parsed)
            let cityID: String
            if let metro {
                cityID = metro
            } else if let qualifier = parsed.region ?? (parsed.isCJK ? nil : parsed.country) {
                cityID = "\(parsed.stableLocality),\(qualifier)"
            } else {
                cityID = parsed.stableLocality
            }
            let displayLabel: String
            if parsed.isCJK, prefersTraditional, parsed.country != "japan",
               !SavePlaceScriptNormalizer.looksJapanese(address) {
                displayLabel = SavePlaceScriptNormalizer.normalizeDisplayLocality(
                    parsed.label,
                    prefersTraditional: true
                )
            } else {
                displayLabel = parsed.label
            }
            computed = SaveAddressLocality(
                label: displayLabel,
                cityID: cityID,
                metroKey: metro,
                region: parsed.region,
                country: parsed.country
            )
        } else {
            computed = nil
        }

        resolveCacheLock.lock()
        if resolveCache.count >= resolveCacheMaxEntries {
            resolveCache.removeAll(keepingCapacity: true)
        }
        resolveCache[cacheKey] = computed
        resolveCacheLock.unlock()
        return computed
    }

    /// Normalizes a display locality/district subtitle (e.g. `"台北市 · 士林区"` -> `"台北市 · 士林區"`)
    /// when Traditional Chinese is active, leaving English & Japanese strings untouched.
    static func normalizedDisplayLabel(
        _ raw: String,
        prefersTraditional: Bool? = nil
    ) -> String {
        SavePlaceScriptNormalizer.normalizeDisplayLocality(
            raw,
            prefersTraditional: prefersTraditional
        )
    }

    static func parse(_ address: String) -> Parsed? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var parts = commaParts(trimmed)
        let country = parts.last.flatMap { Self.country(in: $0) }
        if country != nil { parts.removeLast() }

        if let cjk = cjkMunicipalityToken(in: trimmed) {
            return Parsed(
                address: trimmed,
                label: cjk,
                stableLocality: normalizeIdentifier(cjk),
                region: cjkAdminQualifier(in: trimmed, municipality: cjk),
                country: country,
                isCJK: true
            )
        }

        if let taiwan = taiwanSubdivisionMatch(in: parts, rawAddress: trimmed, country: country) {
            return Parsed(
                address: taiwan.normalizedAddress,
                label: taiwan.municipality,
                stableLocality: normalizeIdentifier(taiwan.municipality),
                region: nil,
                country: country ?? "taiwan",
                isCJK: true
            )
        }

        while let last = parts.last, isStandalonePostcodeToken(last) {
            parts.removeLast()
        }

        var region: String?
        if let last = parts.last, isTrailingAdmin(last, country: country) {
            region = qualifyingRegion(in: last, country: country)
            parts.removeLast()
        }

        while let last = parts.last, isStandalonePostcodeToken(last) {
            parts.removeLast()
        }

        guard let rawCity = parts.last, !rawCity.isEmpty else { return nil }
        let label = strippingPostalCode(from: rawCity)
        guard !label.isEmpty, !isStandalonePostcodeToken(label) else { return nil }
        return Parsed(
            address: trimmed,
            label: label,
            stableLocality: normalizeIdentifier(label),
            region: region,
            country: country,
            isCJK: false
        )
    }

    static func country(in value: String) -> String? {
        let last = commaParts(value).last ?? value
        let token = normalizeToken(last)
        guard !token.isEmpty else { return nil }
        if let aliased = countryAliases[token] { return aliased }
        if explicitCountries.contains(token) { return countryAliases[token] ?? token }
        return localizedCountries[token]
    }

    static func canonicalCityID(_ id: String) -> String {
        guard let separator = id.lastIndex(of: ","),
              let country = Self.country(in: String(id[id.index(after: separator)...]))
        else { return id }
        return String(id[...separator]) + country
    }

    static func normalizeIdentifier(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            .lowercased(with: locale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let nonAlphaNumericRegex = try! NSRegularExpression(pattern: #"[^\p{L}\p{N}]+"#)
    private static let leadingPostalRegex = try! NSRegularExpression(pattern: #"^\d{4,6}\s+"#)
    private static let trailingPostalRegex = try! NSRegularExpression(
        pattern: #"\s+(?:\d{3,6}|[A-Za-z]{1,2}\d[A-Za-z\d]?\s*\d[A-Za-z]{2}|[A-Za-z]\d[A-Za-z]\s*\d[A-Za-z]\d)$"#
    )

    static func normalizeToken(_ value: String) -> String {
        let normalized = normalizeIdentifier(value)
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        return nonAlphaNumericRegex
            .stringByReplacingMatches(in: normalized, range: range, withTemplate: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func strippingPostalCode(from token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        var name = leadingPostalRegex.stringByReplacingMatches(in: trimmed, range: leadRange, withTemplate: "")
        let trailRange = NSRange(name.startIndex..<name.endIndex, in: name)
        name = trailingPostalRegex
            .stringByReplacingMatches(in: name, range: trailRange, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? trimmed : name
    }

    static func countryForAdminRegion(_ code: String) -> String? {
        if usStateCodes.contains(code) { return "united states" }
        if canadianProvinceCodes.contains(code) { return "canada" }
        if australianStateCodes.contains(code) { return "australia" }
        return nil
    }

    static func signalsUnitedStates(_ parsed: Parsed) -> Bool {
        parsed.country == "united states" || (parsed.region != nil && usStateCodes.contains(parsed.region ?? ""))
    }

    /// Maps all 22 ISO 3166-2:TW 3-letter subdivision codes (returned by Apple
    /// MapKit `MKPlacemark.administrativeArea`, e.g. `TPE`, `NWT`) to canonical
    /// Traditional Chinese municipality / county names.
    static func taiwanMunicipality(forSubdivisionCode raw: String) -> String? {
        let code = normalizeIdentifier(raw)
        return taiwanSubdivisionCodes[code]
    }

    static func isStandalonePostcodeToken(_ value: String) -> Bool {
        isStandalonePostcode(value) || isBareNumericToken(value)
    }
}

private extension SaveAddressLocality {
    static func commaParts(_ value: String) -> [String] {
        value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func isTrailingAdmin(_ value: String, country: String?) -> Bool {
        qualifyingRegion(in: value, country: country) != nil
            || isStandalonePostcode(value)
            || isKnownNonQualifyingAdmin(value, country: country)
    }

    private static let twoLetterRegex = try! NSRegularExpression(pattern: #"^[A-Za-z]{2}$"#)
    private static let twoLetterPrefixRegex = try! NSRegularExpression(pattern: #"^[A-Za-z]{2}(?=\s)"#)
    private static let australianPostcodeRegex = try! NSRegularExpression(pattern: #"^(nsw|vic|qld|tas|act|sa|wa|nt)\s+\d{4}$"#)
    private static let standalonePostcodeRegexes: [NSRegularExpression] = [
        try! NSRegularExpression(pattern: #"^\d{3}(?:-\d{2,3})?$"#),
        try! NSRegularExpression(pattern: #"^〒?\d{3}-?\d{4}$"#),
        try! NSRegularExpression(pattern: #"^\d{4}$"#),
        try! NSRegularExpression(pattern: #"^\d{5}(?:-\d{4})?$"#),
        try! NSRegularExpression(pattern: #"^\d{6}$"#),
        try! NSRegularExpression(pattern: #"^[A-Za-z]\d[A-Za-z]\s*\d[A-Za-z]\d$"#),
        try! NSRegularExpression(pattern: #"^[A-Za-z]{1,2}\d[A-Za-z\d]?\s*\d[A-Za-z]{2}$"#),
    ]

    static func qualifyingRegion(in value: String, country: String?) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if twoLetterRegex.firstMatch(in: trimmed, range: fullRange) != nil {
            return knownAdminCode(trimmed.lowercased(with: locale), country: country)
        }
        if let match = twoLetterPrefixRegex.firstMatch(in: trimmed, range: fullRange),
           let swiftRange = Range(match.range, in: trimmed) {
            return knownAdminCode(String(trimmed[swiftRange]).lowercased(with: locale), country: country)
        }
        if let code = australianStatePostcodeCode(in: trimmed) {
            return code
        }
        // Strip a recognized trailing postcode before full region names
        // so `Ontario M5V 3A8` and `Illinois 62703` still qualify.
        let folded = normalizeIdentifier(strippingPostalCode(from: trimmed))
        if australianStateCodes.contains(folded) { return folded }
        if let code = usStateNames[folded] { return code }
        if let code = canadianProvinceNames[folded] { return code }
        if country == "australia", let code = australianStateNames[folded] {
            return code
        }
        if country == "india", let code = indianStateNames[folded] {
            return code
        }
        return nil
    }

    static func knownAdminCode(_ code: String, country: String?) -> String? {
        let us = usStateCodes.contains(code)
        let canadian = canadianProvinceCodes.contains(code)
        let australian = australianStateCodes.contains(code)
        switch country {
        case "united states":
            return us ? code : nil
        case "canada":
            return canadian ? code : nil
        case "australia":
            return australian ? code : nil
        case "india":
            return indianStateCodes.contains(code) ? code : nil
        case nil:
            return (us || canadian || australian) ? code : nil
        default:
            return nil
        }
    }

    /// `NSW 2000` / `VIC 3000` only — not `Los Ángeles` or `New South Wales`.
    static func australianStatePostcodeCode(in value: String) -> String? {
        let folded = normalizeIdentifier(value)
        let range = NSRange(folded.startIndex..<folded.endIndex, in: folded)
        guard let match = australianPostcodeRegex.firstMatch(in: folded, range: range),
              let swiftRange = Range(match.range, in: folded) else { return nil }
        return String(folded[swiftRange]).split(separator: " ").first.map(String.init)
    }

    static func isStandalonePostcode(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return standalonePostcodeRegexes.contains { $0.firstMatch(in: trimmed, range: range) != nil }
    }

    static func isBareNumericToken(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var hasDigit = false
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.decimalDigits.contains(scalar) {
                hasDigit = true
            } else if scalar == "-" || CharacterSet.whitespaces.contains(scalar) {
                continue
            } else {
                return false
            }
        }
        return hasDigit
    }

    static func taiwanSubdivisionMatch(
        in parts: [String],
        rawAddress: String,
        country: String?
    ) -> (municipality: String, normalizedAddress: String)? {
        let allowsTaiwanCode: Bool
        if country == "taiwan" {
            allowsTaiwanCode = true
        } else if country == nil {
            // Handle country-omitted MapKit Taiwan subtitles such as
            // "4號 安和路一段102巷, 大安區, TPE" without colliding with non-Taiwan abbreviations.
            let hasTaiwanCJKCue = rawAddress.contains(where: { "區鄉鎮里路街巷段號".contains($0) })
            let hasOtherCJKRegion = ["日本", "東京都", "省", "中国", "中國"].contains { rawAddress.contains($0) }
            allowsTaiwanCode = hasTaiwanCJKCue && !hasOtherCJKRegion
        } else {
            allowsTaiwanCode = false
        }
        guard allowsTaiwanCode else { return nil }

        for (index, part) in parts.enumerated().reversed() {
            let candidate = strippingPostalCode(from: part)
            guard let municipality = taiwanSubdivisionCodes[normalizeIdentifier(candidate)] else { continue }
            var replacedParts = commaParts(rawAddress)
            if index < replacedParts.count {
                replacedParts[index] = municipality
            }
            return (municipality, replacedParts.joined(separator: ", "))
        }
        return nil
    }

    static let taiwanSubdivisionCodes: [String: String] = [
        "tpe": "台北市",
        "nwt": "新北市",
        "kee": "基隆市",
        "tao": "桃園市",
        "hsz": "新竹市",
        "hsq": "新竹縣",
        "mia": "苗栗縣",
        "txg": "台中市",
        "cha": "彰化縣",
        "nan": "南投縣",
        "yun": "雲林縣",
        "cyi": "嘉義市",
        "cyq": "嘉義縣",
        "tnn": "台南市",
        "khh": "高雄市",
        "pif": "屏東縣",
        "ila": "宜蘭縣",
        "hua": "花蓮縣",
        "ttt": "台東縣",
        "pen": "澎湖縣",
        "kin": "金門縣",
        "lie": "連江縣",
    ]

    static func isKnownNonQualifyingAdmin(_ value: String, country: String?) -> Bool {
        let regions: [String: Set<String>] = [
            "chile": ["biobio", "bio bio", "region del biobio"],
            "colombia": ["santander"],
        ]
        guard let country else { return false }
        return regions[country]?.contains(normalizeIdentifier(value)) == true
    }

    static let cjkCountryPrefixes = ["台灣", "臺灣", "台湾", "日本", "中國", "中国"]

    /// Last `市`/`縣`/`县` municipality only. A leading prefecture/province
    /// is stripped first so `神奈川県横浜市` stays `横浜市` and `東京都府中市`
    /// stays `府中市` instead of colliding with `京都府`.
    static func cjkMunicipalityToken(in token: String) -> String? {
        guard token.contains(where: {
            $0.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }) else { return nil }
        let parts = commaParts(token)
        if let city = parts.reversed().compactMap({ cjkMunicipality(in: $0) }).first {
            return city
        }
        return cjkMunicipality(in: token)
    }

    static func cjkMunicipality(in token: String) -> String? {
        var text = token
        for country in cjkCountryPrefixes {
            text = text.replacingOccurrences(of: country, with: "")
        }
        // 京都市 is the only Japanese city whose name is 都+市. A suffix
        // scan can leave `都市`; the named form must win over that split.
        if let named = namedCJKMunicipalities.first(where: { text.contains($0) }) {
            return named
        }
        if let leading = leadingCJKAdmin(in: token),
           let city = cjkMunicipalityScan(in: leading.rest) {
            return city
        }
        return cjkMunicipalityScan(in: token)
    }

    static func cjkMunicipalityScan(in token: String) -> String? {
        var text = token
        for country in cjkCountryPrefixes {
            text = text.replacingOccurrences(of: country, with: "")
        }
        text = String(text.drop { $0.isNumber || $0.isWhitespace || $0 == "," || $0 == "，" })
        guard let marker = text.rangeOfCharacter(
            from: CharacterSet(charactersIn: "市縣县"),
            options: .backwards
        ) else { return nil }
        let head = text[..<marker.upperBound]
        // `府` and `都` belong to city names (府中市, 京都市). Prefectures
        // are removed by `leadingCJKAdmin` before this scan.
        let boundaries = CharacterSet(charactersIn: "省區区鄉乡鎮镇國国県道,，")
        var start = marker.lowerBound
        var taken = 0
        while start > head.startIndex {
            let previous = head.index(before: start)
            let character = head[previous]
            if character.unicodeScalars.contains(where: { boundaries.contains($0) })
                || character.isNumber
                || character.isWhitespace
                || character.isASCII {
                break
            }
            start = previous
            taken += 1
            if taken >= 4 { break }
        }
        let city = String(head[start...])
        if city == "都市", start > head.startIndex, head[head.index(before: start)] == "京" {
            return "京都市"
        }
        return city.count >= 2 ? city : nil
    }

    /// Prefecture / province immediately before the municipality.
    /// `東京都府中市` and `広島県府中市` stay distinct; the label stays `府中市`.
    static func cjkAdminQualifier(in address: String, municipality: String) -> String? {
        let parts = commaParts(address)
        if let index = parts.lastIndex(where: { $0.contains(municipality) }) {
            let neighbors = Array(parts[..<index].reversed()) + Array(parts.dropFirst(index + 1))
            for part in neighbors {
                if Self.country(in: part) != nil { continue }
                if let admin = cjkAdminToken(in: part) { return admin }
            }
        }
        if let leading = leadingCJKAdmin(in: address) {
            return leading.admin
        }
        guard let range = address.range(of: municipality) else { return nil }
        var prefix = String(address[..<range.lowerBound])
        for name in cjkCountryPrefixes where prefix.hasPrefix(name) {
            prefix.removeFirst(name.count)
        }
        prefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",，"))
        return cjkAdminToken(in: prefix) ?? trailingCJKAdmin(in: prefix)
    }

    /// Compact Japanese/Chinese addresses put the prefecture or province
    /// first. Named 都/道/府 units must be exact prefixes so `東京都府中市`
    /// does not match `京都府`.
    static func leadingCJKAdmin(in token: String) -> (admin: String, rest: String)? {
        var text = token
        for country in cjkCountryPrefixes where text.hasPrefix(country) {
            text.removeFirst(country.count)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",，"))
        for name in namedJapanesePrefectures where text.hasPrefix(name) {
            return (name, String(text.dropFirst(name.count)))
        }
        if let index = text.firstIndex(where: { $0 == "県" || $0 == "省" }) {
            let admin = String(text[...index])
            if (2...5).contains(admin.count) {
                return (admin, String(text[text.index(after: index)...]))
            }
        }
        return nil
    }

    static let namedJapanesePrefectures = ["東京都", "北海道", "大阪府", "京都府"]
    static let namedCJKMunicipalities = ["京都市"]

    static func cjkAdminToken(in token: String) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, "都府道県省".contains(last) else { return nil }
        if (2...5).contains(trimmed.count) { return trimmed }
        return trailingCJKAdmin(in: trimmed)
    }

    static func trailingCJKAdmin(in text: String) -> String? {
        guard let last = text.last, "都府道県省".contains(last), !text.isEmpty else { return nil }
        var start = text.index(before: text.endIndex)
        var taken = 0
        while start > text.startIndex {
            let previous = text.index(before: start)
            let character = text[previous]
            if "省區区鄉乡鎮镇國国県府道都市縣县,，".contains(character)
                || character.isNumber
                || character.isWhitespace
                || character.isASCII {
                break
            }
            start = previous
            taken += 1
            if taken >= 4 { break }
        }
        let admin = String(text[start...])
        return admin.count >= 2 && "都府道県省".contains(admin.last!) ? admin : nil
    }

    static let countryAliases: [String: String] = [
        "uk": "united kingdom", "u k": "united kingdom", "u.k.": "united kingdom",
        "england": "united kingdom", "britain": "united kingdom",
        "usa": "united states", "us": "united states",
        "u s": "united states", "u s a": "united states",
        "united states of america": "united states",
        "korea": "south korea",
        "schweiz": "switzerland", "suisse": "switzerland", "svizzera": "switzerland",
        "österreich": "austria", "osterreich": "austria",
        "nederland": "netherlands", "holland": "netherlands",
        "belgie": "belgium", "belgië": "belgium", "belgique": "belgium",
        "turkiye": "turkey", "türkiye": "turkey",
    ]

    static let explicitCountries: Set<String> = [
        "usa", "us", "united states", "united states of america",
        "uk", "u.k.", "united kingdom", "england", "britain",
        "taiwan", "japan", "china", "canada", "australia", "france",
        "germany", "italy", "spain", "korea", "south korea", "thailand",
        "singapore", "hong kong",
        "turkey", "turkiye", "türkiye",
        "switzerland", "austria", "netherlands", "belgium",
        "india", "chile", "colombia", "mexico", "brazil",
    ]

    static let localizedCountries: [String: String] = {
        let english = locale
        let locales = [english, Locale(identifier: "zh_Hant"), Locale(identifier: "zh_Hans")]
        var tokens: [String: String] = [:]
        for region in Locale.Region.isoRegions {
            guard let name = english.localizedString(forRegionCode: region.identifier) else { continue }
            let canonical = region.identifier == "HK" ? "hong kong" : normalizeToken(name)
            for named in locales {
                if let localized = named.localizedString(forRegionCode: region.identifier) {
                    tokens[normalizeToken(localized)] = canonical
                }
            }
        }
        return tokens
    }()

    static let usStateCodes: Set<String> = [
        "al", "ak", "az", "ar", "ca", "co", "ct", "de", "fl", "ga", "hi",
        "id", "il", "in", "ia", "ks", "ky", "la", "me", "md", "ma", "mi",
        "mn", "ms", "mo", "mt", "ne", "nv", "nh", "nj", "nm", "ny", "nc",
        "nd", "oh", "ok", "or", "pa", "ri", "sc", "sd", "tn", "tx", "ut",
        "vt", "va", "wa", "wv", "wi", "wy", "dc",
    ]

    static let usStateNames: [String: String] = [
        "alabama": "al", "alaska": "ak", "arizona": "az", "arkansas": "ar",
        "california": "ca", "colorado": "co", "connecticut": "ct",
        "delaware": "de", "florida": "fl", "georgia": "ga", "hawaii": "hi",
        "idaho": "id", "illinois": "il", "indiana": "in", "iowa": "ia",
        "kansas": "ks", "kentucky": "ky", "louisiana": "la", "maine": "me",
        "maryland": "md", "massachusetts": "ma", "michigan": "mi",
        "minnesota": "mn", "mississippi": "ms", "missouri": "mo",
        "montana": "mt", "nebraska": "ne", "nevada": "nv",
        "new hampshire": "nh", "new jersey": "nj", "new mexico": "nm",
        "new york": "ny", "north carolina": "nc", "north dakota": "nd",
        "ohio": "oh", "oklahoma": "ok", "oregon": "or", "pennsylvania": "pa",
        "rhode island": "ri", "south carolina": "sc", "south dakota": "sd",
        "tennessee": "tn", "texas": "tx", "utah": "ut", "vermont": "vt",
        "virginia": "va", "washington": "wa", "west virginia": "wv",
        "wisconsin": "wi", "wyoming": "wy", "district of columbia": "dc",
    ]

    static let canadianProvinceCodes: Set<String> = [
        "ab", "bc", "mb", "nb", "nl", "ns", "nt", "nu", "on", "pe", "qc", "sk", "yt",
    ]

    static let canadianProvinceNames: [String: String] = [
        "alberta": "ab", "british columbia": "bc", "manitoba": "mb",
        "new brunswick": "nb", "newfoundland": "nl",
        "newfoundland and labrador": "nl", "nova scotia": "ns",
        "northwest territories": "nt", "nunavut": "nu", "ontario": "on",
        "prince edward island": "pe", "quebec": "qc", "saskatchewan": "sk",
        "yukon": "yt",
    ]

    static let australianStateCodes: Set<String> = [
        "nsw", "vic", "qld", "sa", "wa", "tas", "act", "nt",
    ]

    static let australianStateNames: [String: String] = [
        "new south wales": "nsw",
        "victoria": "vic",
        "queensland": "qld",
        "south australia": "sa",
        "western australia": "wa",
        "tasmania": "tas",
        "australian capital territory": "act",
        "northern territory": "nt",
    ]

    /// Official names only. Delhi stays a locality (`Connaught Place, Delhi,
    /// India`) so it is omitted; Chandigarh and Puducherry are omitted for
    /// the same city-UT reason.
    static let indianStateCodes: Set<String> = [
        "ap", "ar", "as", "br", "cg", "ga", "gj", "hr", "hp", "jh",
        "ka", "kl", "mp", "mh", "mn", "ml", "mz", "nl", "od", "pb",
        "rj", "sk", "tn", "ts", "tr", "up", "ut", "wb",
        "an", "dh", "jk", "la", "ld",
    ]

    static let indianStateNames: [String: String] = [
        "andhra pradesh": "ap", "arunachal pradesh": "ar", "assam": "as",
        "bihar": "br", "chhattisgarh": "cg", "goa": "ga", "gujarat": "gj",
        "haryana": "hr", "himachal pradesh": "hp", "jharkhand": "jh",
        "karnataka": "ka", "kerala": "kl", "madhya pradesh": "mp",
        "maharashtra": "mh", "manipur": "mn", "meghalaya": "ml",
        "mizoram": "mz", "nagaland": "nl", "odisha": "od", "punjab": "pb",
        "rajasthan": "rj", "sikkim": "sk", "tamil nadu": "tn",
        "telangana": "ts", "tripura": "tr", "uttar pradesh": "up",
        "uttarakhand": "ut", "west bengal": "wb",
        "andaman and nicobar islands": "an",
        "dadra and nagar haveli and daman and diu": "dh",
        "jammu and kashmir": "jk", "ladakh": "la", "lakshadweep": "ld",
    ]
}

// MARK: - Build 247 Traditional Chinese Place & AutoNavi Address Normalization

/// Offline Traditional Chinese normalization for Apple Maps / Beijing AutoNavi
/// place names, addresses, and display locality subtitles.
///
/// Design rules:
/// - Respects Savvy's active app language (`save.appLanguage` -> `.traditionalChinese`,
///   or `.system` resolving to `zh-Hant`/`zh-TW`/`zh-HK`/`zh-MO`).
/// - Leaves strings untouched when active app language is `.english`, and never
///   rewrites Japanese addresses/names containing kana or Japanese prefecture markers.
/// - Cleans China/AutoNavi address artifacts: collapses duplicate `"號號"` / `"号号"` -> `"號"`,
///   strips synthetic trailing `", 臺灣省, 中國"` / `", 台灣省, 中國"` / `", 台湾省, 中国"`
///   (and trailing `", 中國"`) on Taiwan addresses, and removes trailing comma segments
///   already verbatim-present inside the primary address segment.
nonisolated enum SavePlaceScriptNormalizer {
    private static let appLanguageStorageKey = "save.appLanguage"
    private static let hansToHantTransform = StringTransform(rawValue: "Hans-Hant")

    private static let duplicateNumberRegex = try! NSRegularExpression(pattern: #"(?:號|号){2,}"#)
    private static let multiSpaceRegex = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)

    private static let japaneseMarkers = [
        "日本", "東京都", "大阪府", "京都府", "北海道", "神奈川県", "埼玉県", "千葉県",
        "愛知県", "福岡県", "兵庫県", "沖縄県", "県"
    ]

    private static let taiwanIndicators = [
        "台灣", "臺灣", "台北市", "臺北市", "新北市", "基隆市", "桃園市",
        "新竹市", "新竹縣", "苗栗縣", "台中市", "臺中市", "彰化縣", "南投縣",
        "雲林縣", "嘉義市", "嘉義縣", "台南市", "臺南市", "高雄市", "屏東縣",
        "宜蘭縣", "花蓮縣", "台東縣", "臺東縣", "澎湖縣", "金門縣", "連江縣"
    ]

    private static let syntheticTaiwanTrailingSegments: Set<String> = [
        "台灣省", "臺灣省", "台湾省", "中國", "中国", "中華人民共和國", "中华人民共和国"
    ]

    /// Safe Taiwan Traditional Chinese post-fixes where Foundation ICU `Hans-Hant`
    /// outputs a mainland/variant glyph instead of standard Taiwanese usage.
    private static let taiwanCanonicalReplacements: [(String, String)] = [
        ("稱贊", "稱讚"),
        ("按贊", "按讚"),
        ("點贊", "點讚"),
        ("面線", "麵線"),
        ("牛肉面", "牛肉麵"),
        ("陽春面", "陽春麵"),
        ("乾面", "乾麵"),
        ("湯面", "湯麵"),
        ("炒面", "炒麵"),
        ("拌面", "拌麵"),
        ("烏龍面", "烏龍麵"),
        ("義大利面", "義大利麵"),
        ("意大利面", "義大利麵"),
        ("涼面", "涼麵"),
        ("擔仔面", "擔仔麵"),
        ("切仔面", "切仔麵"),
        ("意面", "意麵"),
        ("面店", "麵店"),
        ("面館", "麵館"),
        ("面攤", "麵攤"),
        ("姜母鴨", "薑母鴨"),
        ("鹵肉", "滷肉"),
        ("鹵味", "滷味")
    ]

    /// Compounds where `贊` (rather than `讚`) is canonical in Traditional Chinese.
    private static let zanPreservedCompounds = [
        "贊助", "贊成", "贊同", "贊許", "參贊", "協贊", "襄贊", "附贊"
    ]

    static func prefersTraditionalChinese(
        userDefaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> Bool {
        switch userDefaults.string(forKey: appLanguageStorageKey) {
        case "zh-Hant":
            return true
        case "en", "zh-Hans", "ja", "ko":
            return false
        default:
            let supported = ["en", "zh-Hant", "zh-Hans", "ja", "ko"]
            let resolved = Bundle.preferredLocalizations(
                from: supported,
                forPreferences: preferredLanguages
            ).first
            switch resolved {
            case "zh-Hant":
                return true
            default:
                return false
            }
        }
    }

    static func containsHanIdeograph(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
        }
    }

    static func looksJapanese(_ text: String) -> Bool {
        if text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) {
            return true
        }
        return japaneseMarkers.contains(where: { text.contains($0) })
    }

    /// Deterministic Simplified -> Taiwan Traditional Chinese conversion (used both
    /// for display normalization and script-invariant Apple Maps POI matching).
    static func convertSimplifiedToTraditional(_ text: String) -> String {
        guard !text.isEmpty, containsHanIdeograph(text), !looksJapanese(text) else {
            return text
        }
        var result = text.applyingTransform(hansToHantTransform, reverse: false) ?? text

        for (source, target) in taiwanCanonicalReplacements {
            if result.contains(source) {
                result = result.replacingOccurrences(of: source, with: target)
            }
        }

        if result.contains("贊") {
            result = normalizeZanToPraise(result)
        }

        return result
    }

    /// Normalizes a venue name returned from Apple Maps / AutoNavi.
    static func normalizePlaceName(
        _ name: String,
        prefersTraditional: Bool? = nil
    ) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let useTraditional = prefersTraditional ?? prefersTraditionalChinese()
        guard useTraditional else { return trimmed }
        return collapseWhitespace(convertSimplifiedToTraditional(trimmed))
    }

    /// Normalizes an address returned from Apple Maps / AutoNavi:
    /// converts Simplified -> Traditional, collapses duplicate `"號號"` -> `"號"`,
    /// strips synthetic trailing `", 台灣省, 中國"` / `", 臺灣省, 中國"` on Taiwan
    /// addresses, and drops redundant trailing comma segments already present in the
    /// primary street segment.
    static func normalizePlaceAddress(
        _ address: String,
        prefersTraditional: Bool? = nil
    ) -> String {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let useTraditional = prefersTraditional ?? prefersTraditionalChinese()
        guard useTraditional else { return trimmed }

        var converted = convertSimplifiedToTraditional(trimmed)
        let fullRange = NSRange(converted.startIndex..<converted.endIndex, in: converted)
        converted = duplicateNumberRegex.stringByReplacingMatches(
            in: converted,
            range: fullRange,
            withTemplate: "號"
        )

        var segments = converted
            .split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { collapseWhitespace(String($0)) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else { return "" }

        let isTaiwanAddress = taiwanIndicators.contains(where: { converted.contains($0) })
        if isTaiwanAddress {
            while segments.count > 1, let last = segments.last,
                  syntheticTaiwanTrailingSegments.contains(last) {
                segments.removeLast()
            }
        }

        // Drop redundant trailing admin segments already verbatim-contained in the leading street segment
        // (e.g. `111台灣台北市士林區承德路四段 192-1號 B1, 士林區, 台北市` -> `111台灣台北市士林區承德路四段 192-1號 B1`).
        if segments.count > 1 {
            let primaryFolded = segments[0].replacingOccurrences(of: "臺", with: "台")
            var deduped: [String] = [segments[0]]
            var seen: Set<String> = [primaryFolded]
            for segment in segments.dropFirst() {
                let folded = segment.replacingOccurrences(of: "臺", with: "台")
                if seen.contains(folded) { continue }
                if primaryFolded.contains(folded) { continue }
                seen.insert(folded)
                deduped.append(segment)
            }
            segments = deduped
        }

        return segments.joined(separator: ", ")
    }

    /// Normalizes display locality / district subtitles (e.g. `"台北市 · 士林区"` -> `"台北市 · 士林區"`).
    static func normalizeDisplayLocality(
        _ locality: String,
        prefersTraditional: Bool? = nil
    ) -> String {
        let trimmed = locality.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let useTraditional = prefersTraditional ?? prefersTraditionalChinese()
        guard useTraditional else { return trimmed }
        return collapseWhitespace(convertSimplifiedToTraditional(trimmed))
    }

    private static func collapseWhitespace(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return multiSpaceRegex.stringByReplacingMatches(in: trimmed, range: range, withTemplate: " ")
    }

    private static func normalizeZanToPraise(_ text: String) -> String {
        var masked = text
        var placeholders: [(String, String)] = []
        for (index, compound) in zanPreservedCompounds.enumerated() where masked.contains(compound) {
            let token = "\u{E000}ZAN\(index)\u{E001}"
            placeholders.append((token, compound))
            masked = masked.replacingOccurrences(of: compound, with: token)
        }
        masked = masked.replacingOccurrences(of: "贊", with: "讚")
        for (token, original) in placeholders {
            masked = masked.replacingOccurrences(of: token, with: original)
        }
        return masked
    }
}
