import SwiftUI

/// 스켈레톤 강의 블록 자리 (요일 0=월 · 5분 슬롯 시작/끝). 격자 위에 흩어져 있어야 시간표처럼 보인다.
struct EverytimeSkeletonSlot: Hashable {
    /// 요일 (0=월 ~ 4=금).
    let day: Int
    /// 시작 슬롯 (108 = 09:00).
    let startSlot: Int
    /// 끝 슬롯.
    let endSlot: Int

    /// Kotlin `SkeletonSlots` 와 같은 배치.
    static let defaults: [EverytimeSkeletonSlot] = [
        .init(day: 0, startSlot: 120, endSlot: 138),
        .init(day: 2, startSlot: 120, endSlot: 138),
        .init(day: 1, startSlot: 144, endSlot: 162),
        .init(day: 3, startSlot: 144, endSlot: 162),
        .init(day: 4, startSlot: 132, endSlot: 156),
        .init(day: 0, startSlot: 180, endSlot: 198),
        .init(day: 2, startSlot: 174, endSlot: 198),
    ]
}

/// 요일 (월~금) × 시간 (09~19) 격자 위에 강의 블록을 절대 좌표로 배치한다 (Kotlin `TimetableCard`).
/// 폭은 부모 폭에서 계산하고 높이는 슬롯 × ``rowHeight`` 로 고정. 범위 밖 강의는 잘린다.
struct EverytimeTimetableGrid: View {
    /// 표시할 강의.
    var lectures: [EverytimeLecture] = []
    /// 로딩 스켈레톤 블록 자리. 강의와 같은 좌표 계산으로 그린다.
    var skeletonSlots: [EverytimeSkeletonSlot] = []

    private let slotStart = 108   // 09:00
    private let slotEnd = 228     // 19:00
    private let slotsPerHour = 12
    private let rowHeight: CGFloat = 42
    private let headerHeight: CGFloat = 32
    private let gutter: CGFloat = 30
    private let days = ["월", "화", "수", "목", "금"]

    private var cardHeight: CGFloat {
        headerHeight + rowHeight * CGFloat((slotEnd - slotStart) / slotsPerHour) + 8
    }

    var body: some View {
        GeometryReader { proxy in
            let colWidth = (proxy.size.width - gutter) / CGFloat(days.count)
            ZStack(alignment: .topLeading) {
                // 요일 헤더
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        Text(day)
                            .font(.pretendard(12))
                            .foregroundStyle(LinkerColor.textSecondary)
                            .frame(width: colWidth, height: headerHeight)
                    }
                }
                .offset(x: gutter)

                // 시간 축 (좌측 숫자) + 매 시간 가로선
                ForEach(slotStart / slotsPerHour...slotEnd / slotsPerHour, id: \.self) { hour in
                    let y = headerHeight + rowHeight * CGFloat(hour - slotStart / slotsPerHour)
                    Text(String(format: "%02d", hour))
                        .font(.pretendard(10))
                        .foregroundStyle(LinkerColor.textSecondary.opacity(0.7))
                        .frame(width: gutter - 8, alignment: .leading)
                        .offset(x: 6, y: y - 8)
                    if hour > slotStart / slotsPerHour {
                        Rectangle()
                            .fill(LinkerColor.surfaceGray)
                            .frame(width: colWidth * CGFloat(days.count), height: 1)
                            .offset(x: gutter, y: y)
                    }
                }

                // 세로 컬럼 구분선
                ForEach(1..<days.count, id: \.self) { i in
                    Rectangle()
                        .fill(LinkerColor.surfaceGray)
                        .frame(width: 1, height: cardHeight - headerHeight - 8)
                        .offset(x: gutter + colWidth * CGFloat(i), y: headerHeight)
                }

                // 스켈레톤 블록
                ForEach(skeletonSlots, id: \.self) { slot in
                    let frame = blockFrame(day: slot.day, start: slot.startSlot - slotStart, end: slot.endSlot - slotStart, colWidth: colWidth)
                    SkeletonBox(.rect(cornerRadius: 6))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }

                // 강의 블록
                ForEach(lectures) { lecture in
                    let palette = EverytimePalette.colors(for: lecture.id)
                    ForEach(Array(lecture.slots.enumerated()), id: \.offset) { _, slot in
                        if (0...4).contains(slot.day) {
                            let relStart = max(slot.startSlot - slotStart, 0)
                            let relEnd = min(slot.endSlot - slotStart, slotEnd - slotStart)
                            if relEnd > relStart {
                                let frame = blockFrame(day: slot.day, start: relStart, end: relEnd, colWidth: colWidth)
                                LectureBlock(
                                    name: lecture.name,
                                    place: slot.place.isEmpty ? lecture.defaultPlace : slot.place,
                                    showsPlace: frame.height > 44,
                                    palette: palette
                                )
                                .frame(width: frame.width, height: frame.height)
                                .offset(x: frame.minX, y: frame.minY)
                            }
                        }
                    }
                }
            }
        }
        .frame(height: cardHeight)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
        .clipShape(.rect(cornerRadius: 18))
    }

    /// 요일 · 상대 슬롯 구간 → 블록 사각형 (안쪽 2pt 여백).
    private func blockFrame(day: Int, start: Int, end: Int, colWidth: CGFloat) -> CGRect {
        CGRect(
            x: gutter + colWidth * CGFloat(day) + 2,
            y: headerHeight + rowHeight * CGFloat(start) / CGFloat(slotsPerHour) + 2,
            width: colWidth - 4,
            height: rowHeight * CGFloat(end - start) / CGFloat(slotsPerHour) - 4
        )
    }
}

/// 강의 블록 한 칸 — 파스텔 배경 + 진한 강의명 (최대 2줄) + 강의실 (높이가 충분할 때).
private struct LectureBlock: View {
    let name: String
    let place: String
    let showsPlace: Bool
    let palette: EverytimePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.pretendard(10, weight: .semibold))
                .foregroundStyle(palette.foreground)
                .lineLimit(2)
            if showsPlace && !place.isEmpty {
                Text(place)
                    .font(.pretendard(9))
                    .foregroundStyle(palette.foreground.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.background, in: .rect(cornerRadius: 6))
        .clipShape(.rect(cornerRadius: 6))
    }
}

/// 강의 블록 색 (Kotlin `paletteFor`). 강의 id 해시로 고정 배정해 같은 강의는 항상 같은 색.
///
/// 디자인 시스템 (`LinkerColor`) 에 시간표 팔레트가 없어 이 기능 안에서만 정의한다 — 다른 화면에서 쓰게 되면 `LinkerColor` 로 옮긴다.
struct EverytimePalette {
    /// 블록 배경 (파스텔).
    let background: Color
    /// 강의명 · 강의실 글자 (진한 톤).
    let foreground: Color

    /// blue · orange · green · pink · purple · yellow.
    private static let palette: [EverytimePalette] = [
        .init(background: hex("#D6E8FF"), foreground: hex("#005AB4")),
        .init(background: hex("#FFE1C8"), foreground: hex("#B45A00")),
        .init(background: hex("#D3F0DC"), foreground: hex("#147837")),
        .init(background: hex("#FFD7E1"), foreground: hex("#B41937")),
        .init(background: hex("#E8D6F7"), foreground: hex("#692DAF")),
        .init(background: hex("#FFF0BE"), foreground: hex("#8C6E00")),
    ]

    /// 강의 id → 색. Kotlin 과 같은 해시 (`acc * 31 + code` 를 31비트로 자름) 라 두 앱의 색이 같다.
    ///
    /// - Parameter lectureID: 강의 id.
    /// - Returns: 배정된 색.
    static func colors(for lectureID: String) -> EverytimePalette {
        var hash = 0
        for unit in lectureID.utf16 {
            hash = (hash &* 31 &+ Int(unit)) & 0x7FFF_FFFF
        }
        return palette[hash % palette.count]
    }

    private static func hex(_ value: String) -> Color {
        Color(hexString: value) ?? .gray
    }
}
