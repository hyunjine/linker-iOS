import Foundation

/// Outlook 재택 일정 제목 규칙 (#242). 회사 캘린더에 `재택(이름) HH:MM-HH:MM` 형식으로 올라오는
/// 일정만 Linker 로 미러링하고, 미러 쪽 제목은 `재택`, 시각은 제목 안의 시각으로 정규화한다.
///
/// 앱에서 미러를 수정하면 원본 Outlook 제목도 같은 형식으로 다시 써야 다음 동기화 때 계속 매칭되므로
/// 파싱 · 생성을 한곳에 둔다. Kotlin `RemoteWorkSubject.kt` 이식.
enum RemoteWorkSubject {

    /// 미러 일정 제목.
    static let mirrorTitle = "재택"

    /// 파싱 결과.
    struct Parsed: Equatable, Sendable {
        /// 괄호 안 이름 (`현진`).
        let name: String
        /// 시작 `HH:mm`.
        let startTime: String
        /// 종료 `HH:mm`.
        let endTime: String
    }

    // 예: "재택(현진) 9:00-18:00", "재택 (현진) 09:30 ~ 18:30". 구분자는 - · ~ · – 허용.
    // Kotlin (Java regex) 의 `\d` 는 ASCII 숫자만 잡으므로 `[0-9]` 로 맞춘다.
    private static let pattern = try! NSRegularExpression(
        pattern: #"^\s*재택\s*\(([^)]*)\)\s*([0-9]{1,2}):([0-9]{2})\s*[-~–]\s*([0-9]{1,2}):([0-9]{2})"#
    )

    // 재택(이름) 뒤 첫 시각 범위. 구분자 (` ~ ` · `-` 등) 는 그룹으로 잡아 그대로 되돌려 쓴다.
    private static let timeRange = try! NSRegularExpression(
        pattern: #"(\)\s*)([0-9]{1,2}:[0-9]{2})(\s*[-~–]\s*)([0-9]{1,2}:[0-9]{2})"#
    )

    /// 재택 형식이면 이름 · 시각을 돌려준다. 형식이 아니거나 시각이 범위를 벗어나면 nil.
    ///
    /// - Parameter subject: Outlook 일정 제목.
    /// - Returns: 파싱 결과. 재택 형식이 아니면 nil.
    static func parse(_ subject: String?) -> Parsed? {
        guard let subject,
              let match = pattern.firstMatch(in: subject, range: NSRange(subject.startIndex..., in: subject))
        else { return nil }
        let groups = (1...5).map { group(match, $0, in: subject) }
        guard let start = hhmm(groups[1], groups[2]),
              let end = hhmm(groups[3], groups[4])
        else { return nil }
        return Parsed(name: groups[0].trimmingCharacters(in: .whitespacesAndNewlines), startTime: start, endTime: end)
    }

    /// 제목 속 이름과 내 이름이 같은지. 공백 차이 (`양 현진`) 는 무시한다.
    ///
    /// - Parameters:
    ///   - subjectName: ``Parsed/name``.
    ///   - myName: 설정한 내 이름.
    /// - Returns: 같은 이름인지.
    static func sameName(_ subjectName: String, _ myName: String) -> Bool {
        subjectName.filter { !$0.isWhitespace } == myName.filter { !$0.isWhitespace }
    }

    /// Outlook 원본 제목의 시각만 바꾼 새 제목. 이름 · 구분자 · 띄어쓰기 · 뒤에 붙은 메모 등 나머지는
    /// 원본 그대로 둔다 (`재택(양현진) 08:30 ~ 17:30` → `재택(양현진) 09:00 ~ 18:00`).
    ///
    /// - Parameters:
    ///   - subject: 원본 제목. 재택 형식이 아니면 그대로 반환.
    ///   - startTime: 새 시작 `HH:mm`.
    ///   - endTime: 새 종료 `HH:mm`.
    /// - Returns: 시각만 바뀐 제목.
    static func withTimes(_ subject: String, startTime: String, endTime: String) -> String {
        guard parse(subject) != nil,
              let match = timeRange.firstMatch(in: subject, range: NSRange(subject.startIndex..., in: subject)),
              let range = Range(match.range, in: subject)
        else { return subject }
        let replaced = group(match, 1, in: subject) + startTime + group(match, 3, in: subject) + endTime
        return subject.replacingCharacters(in: range, with: replaced)
    }

    // MARK: - 내부

    /// 정규식 그룹 문자열. 매칭 안 된 그룹이면 빈 문자열.
    ///
    /// - Parameters:
    ///   - match: 매칭 결과.
    ///   - index: 그룹 번호.
    ///   - string: 원본 문자열.
    /// - Returns: 그룹 문자열.
    private static func group(_ match: NSTextCheckingResult, _ index: Int, in string: String) -> String {
        guard let range = Range(match.range(at: index), in: string) else { return "" }
        return String(string[range])
    }

    /// `H` · `MM` 을 `HH:MM` 으로. 시 0–24 (24 는 `24:00` 만) · 분 0–59 밖이면 nil.
    ///
    /// - Parameters:
    ///   - h: 시 문자열 (1–2자리).
    ///   - m: 분 문자열 (2자리).
    /// - Returns: `HH:mm`. 범위 밖이면 nil.
    private static func hhmm(_ h: String, _ m: String) -> String? {
        guard let hour = Int(h), let minute = Int(m) else { return nil }
        guard (0...24).contains(hour), (0...59).contains(minute), !(hour == 24 && minute != 0) else { return nil }
        return (hour < 10 ? "0\(hour)" : "\(hour)") + ":" + m
    }
}
