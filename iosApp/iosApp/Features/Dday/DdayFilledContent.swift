import SwiftUI

/// 디데이 설정된 상태 (Kotlin `DdayFilledScreen`, #329 · Figma 4176:79095).
///
/// 1. 두 프로필 사진 (좌: 나, 우: 파트너 — 사진 없으면 이니셜)
/// 2. 큰 "N일" 카운터 + `YYYY. MM. DD 부터` + 연필 (탭 → 날짜 피커)
/// 3. 다음 milestone 카드
/// 4. 세그먼트 (다가오는 기념일 · 지나온 기념일)
/// 5. milestone 목록
struct DdayFilledContent: View {
    /// 화면 데이터.
    let filled: DdayModel.Filled
    /// 피커에서 새 anchor 를 확정했을 때.
    let onEditAnchor: (CalendarDate) -> Void

    @State private var pickerShown = false
    @State private var tab: Tab = .upcoming

    var body: some View {
        let milestones = DdayMilestones.compute(anchor: filled.anchor, today: filled.today)
        let upcoming = DdayMilestones.upcoming(milestones)
        let past = DdayMilestones.past(milestones)
        let visible = tab == .upcoming ? upcoming : past

        ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ProfilePhotoTile(imageURL: filled.myImageURL, name: filled.myName)
                    ProfilePhotoTile(imageURL: filled.partnerImageURL, name: filled.partnerName)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                DayCounter(
                    days: DdayMilestones.daysSinceAnchor(anchor: filled.anchor, today: filled.today),
                    anchor: filled.anchor,
                    onEdit: { pickerShown = true }
                )
                .padding(.top, 20)

                VStack(spacing: 0) {
                    if let next = upcoming.first {
                        NextMilestoneCard(milestone: next)
                            .padding(.bottom, 16)
                    }
                    AppSegmentedControl(Tab.allCases, selection: $tab) { $0.label }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    if visible.isEmpty {
                        Text(tab.emptyLabel)
                            .font(.pretendard(13))
                            .foregroundStyle(LinkerColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(visible, id: \.label) { MilestoneRow(milestone: $0) }
                    }
                }
                .padding(.vertical, 16)
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
        }
        .scrollsToTopOnTitleTap()
        .calendarPickerSheet(
            isPresented: $pickerShown,
            date: filled.anchor.date,
            in: ddayPickerRange(today: filled.today),
            onConfirm: { onEditAnchor(CalendarDate($0)) }
        )
    }

    /// milestone 목록 탭.
    private enum Tab: CaseIterable, Hashable {
        case upcoming
        case past

        var label: String {
            switch self {
            case .upcoming: "다가오는 기념일"
            case .past: "지나온 기념일"
            }
        }

        var emptyLabel: String {
            switch self {
            case .upcoming: "아직 다가오는 기념일이 없어요."
            case .past: "아직 지나온 기념일이 없어요."
            }
        }
    }
}

/// 정사각 프로필 사진 (모서리 12). 사진이 없으면 닉네임 첫 글자.
private struct ProfilePhotoTile: View {
    let imageURL: String?
    let name: String

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(LinkerColor.avatarPlaceholderBg)
            .overlay {
                if let imageURL, !imageURL.isEmpty, let url = URL(string: imageURL) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        initial
                    }
                } else {
                    initial
                }
            }
            .clipShape(.rect(cornerRadius: 12))
    }

    private var initial: some View {
        Text(String(name.prefix(1)))
            .font(.pretendard(48, weight: .bold))
            .foregroundStyle(LinkerColor.avatarPlaceholderFg)
    }
}

/// 큰 "N일" 카운터 + `YYYY. MM. DD 부터` + 연필. 서브라인 전체가 편집 탭 영역.
private struct DayCounter: View {
    let days: Int
    let anchor: CalendarDate
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(days)").font(.pretendard(72, weight: .bold))
                Text("일").font(.pretendard(32, weight: .bold))
            }
            // Kotlin CounterBlue (#599CFF) 와 같은 팔레트 색.
            .foregroundStyle(LinkerColor.drawerCheckBlue)

            Button(action: onEdit) {
                HStack(spacing: 6) {
                    Text("\(anchor.dottedSpaced) 부터")
                        .font(.pretendard(15, weight: .medium))
                        .foregroundStyle(LinkerColor.textSecondary)
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(.rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("디데이 편집, \(anchor.dottedSpaced) 부터")
        }
        .frame(maxWidth: .infinity)
    }
}

/// 다음 도래 milestone 카드 (Figma 4176:79111). 좌: D-badge 64x64, 우: 3줄.
private struct NextMilestoneCard: View {
    let milestone: DdayMilestone

    var body: some View {
        HStack(spacing: 14) {
            Text(milestone.badgeLabel)
                .font(.pretendard(18, weight: .bold))
                .foregroundStyle(LinkerColor.primaryBlue)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(width: 64, height: 64)
                .background(LinkerColor.notiReminderBg, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text("🎉 다음 기념일")
                    .font(.pretendard(12, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
                Text(milestone.label)
                    .font(.pretendard(18, weight: .bold))
                    .foregroundStyle(LinkerColor.textPrimary)
                Text(milestone.date.dottedSpaced)
                    .font(.pretendard(13, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }
}

/// milestone 행 — 좌: 이름 · 날짜, 우: D-badge pill.
private struct MilestoneRow: View {
    let milestone: DdayMilestone

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(milestone.label)
                    .font(.pretendard(15, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                Text(milestone.date.dottedCompact)
                    .font(.pretendard(13, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            Spacer()
            Text(milestone.badgeLabel)
                .font(.pretendard(12, weight: .bold))
                .foregroundStyle(LinkerColor.primaryBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(LinkerColor.notiReminderBg, in: .rect(cornerRadius: 8))
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
