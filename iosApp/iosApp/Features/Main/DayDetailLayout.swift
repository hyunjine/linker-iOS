import Foundation

/// 날짜 상세 시트 상단 추가 chip 종류 (#518). 표시 순서는 case 순서 — 할 일 · 일정 · 사진.
enum DayAddAction: CaseIterable, Hashable, Sendable {
    /// 할 일 추가 → 일정 추가 화면 (할 일 탭).
    case task
    /// 일정 추가 → 일정 추가 화면 (일정 탭).
    case schedule
    /// 사진 추가 → 사진 선택 → 날짜 확인 시트 → 업로드 (#509 흐름).
    case photo

    /// chip 라벨.
    var label: String {
        switch self {
        case .task: "할 일"
        case .schedule: "일정"
        case .photo: "사진"
        }
    }

    /// chip 아이콘 (SF Symbol).
    var systemImage: String {
        switch self {
        case .task: "checklist"
        case .schedule: "calendar"
        case .photo: "photo"
        }
    }

    /// 지금 보여줄 chip 목록. 사진은 커플 사진이라 커플이 연결돼 있을 때만 올릴 수 있다 (기존 "사진 추가" 타일과 같은 조건).
    ///
    /// - Parameter hasPartner: 커플 연결 여부.
    /// - Returns: 표시 순서대로의 chip.
    static func available(hasPartner: Bool) -> [DayAddAction] {
        allCases.filter { $0 != .photo || hasPartner }
    }
}

/// 날짜 상세 시트 표시 규칙 (#518). 뷰에서 분기만 떼어 단위 테스트한다.
enum DayDetailLayout {

    /// 사진 섹션 노출 여부.
    ///
    /// 커플이 연결돼 있으면 사진이 없어도 빈 박스로 보여 다른 섹션과 모양을 맞춘다. 미연결이면 올릴 수 없으니
    /// 남아 있는 사진이 있을 때만 보여준다 (1.x `coupleLinked || photos.isNotEmpty`). 업로드 중이면 진행 표시를 위해 항상 보인다.
    ///
    /// - Parameters:
    ///   - hasPartner: 커플 연결 여부.
    ///   - photoCount: 그날 사진 수.
    ///   - busy: 사진 인코딩 · 업로드 진행 중.
    /// - Returns: 섹션을 그리면 `true`.
    static func showsPhotoSection(hasPartner: Bool, photoCount: Int, busy: Bool) -> Bool {
        hasPartner || photoCount > 0 || busy
    }
}
