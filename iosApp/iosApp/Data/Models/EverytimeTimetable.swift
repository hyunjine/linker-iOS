import Foundation

/// 에브리타임 시간표 조회 응답을 앱 모델로 정규화한 결과 (#306). Kotlin `EverytimeModels.kt` 이식.
///
/// 시간 축 규약:
/// - `startSlot` / `endSlot` 은 하루를 5분 단위로 나눈 슬롯 인덱스 (`0..287`). `108` → 09:00, `180` → 15:00.
/// - `day` 는 `0=월` … `6=일`. 에브리타임 응답 값을 그대로 쓴다.
struct EverytimeTimetable: Hashable, Sendable {
    /// 시간표 주인 이름 (`<user name>`).
    let ownerName: String
    /// 학년도.
    let year: Int?
    /// 학기 (1 · 2 …).
    let semester: Int?
    /// 이 시간표의 identifier (학기마다 다르다).
    let identifier: String
    /// 강의 목록.
    let lectures: [EverytimeLecture]
    /// 학기 스위처에 노출할 학기 목록 (`primaryTables`).
    let availableSemesters: [EverytimeSemester]
}

/// 강의 한 개.
struct EverytimeLecture: Hashable, Sendable, Identifiable {
    /// 에브리타임 subject id. 색 배정 키.
    let id: String
    /// 강의명.
    let name: String
    /// 교수명.
    let professor: String
    /// 학점.
    let credit: Int
    /// 기본 강의실 (슬롯별 강의실이 비었을 때 사용).
    let defaultPlace: String
    /// 요일 · 시간 슬롯.
    let slots: [EverytimeTimeSlot]
}

/// 강의 한 칸 (요일 + 5분 슬롯 구간).
struct EverytimeTimeSlot: Hashable, Sendable {
    /// 요일 (`0=월` … `6=일`).
    let day: Int
    /// 시작 슬롯.
    let startSlot: Int
    /// 끝 슬롯.
    let endSlot: Int
    /// 이 칸의 강의실.
    let place: String
}

/// `primaryTables` 아래 학기 한 개.
struct EverytimeSemester: Hashable, Sendable {
    /// 학년도.
    let year: Int
    /// 학기.
    let semester: Int
    /// 그 학기 시간표 identifier.
    let identifier: String
}
