import SwiftUI

/// 메인 좌측 드로어 내용. Kotlin `MainDrawer.kt` (`MainDrawerContent`) 이식.
///
/// - 커플 헤더 (#335): 겹친 아바타 (나 · 상대방 / 미연결이면 점선 `+`) · 이름 · [내 프로필] [상대방 연결 / 커플 설정]
/// - "일정 표시" (내 · 상대방 · 공동 — 상대방 · 공동은 파트너가 있을 때만) · "달력 정보 표시" (공휴일 · 절기) 토글
/// - 할 일 목록 · 사진첩 카드
/// - 하단 고정 액션바: 디데이 · 에브리타임 · 더보기
struct MainDrawerView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var model

    var body: some View {
        let display = model.drawerDisplay
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    CoupleProfileHeader(
                        myName: model.myProfile?.nickname ?? "",
                        myImageURL: model.myProfile?.profileImageUrl,
                        partnerName: model.hasPartner ? partnerName : nil,
                        partnerImageURL: model.partnerProfile?.profileImageUrl,
                        onMyProfile: { router.push(.profileEdit) },
                        onCouple: { router.push(.coupleLink) }
                    )
                    .padding(.top, 16)
                    .padding(.bottom, 12)

                    DrawerSectionLabel(text: "일정 표시")
                    ToggleRow(text: "내 캘린더", isOn: display.showMyCalendar) { update { $0.showMyCalendar.toggle() } }
                    if model.hasPartner {
                        // 상대방 · 공동 개념은 파트너가 있을 때만 의미.
                        ToggleRow(text: "상대방 캘린더", isOn: display.showPartnerCalendar) { update { $0.showPartnerCalendar.toggle() } }
                        ToggleRow(text: "공동 캘린더", isOn: display.showSharedCalendar) { update { $0.showSharedCalendar.toggle() } }
                    }
                    DrawerSectionLabel(text: "달력 정보 표시")
                    ToggleRow(text: "공휴일", isOn: display.showHolidays) { update { $0.showHolidays.toggle() } }
                    ToggleRow(text: "절기", isOn: display.showSolarTerms) { update { $0.showSolarTerms.toggle() } }

                    VStack(spacing: 8) {
                        DrawerCard(title: "할 일 목록", systemImage: "checklist") { router.push(.tasks) }
                        DrawerCard(title: "사진첩", systemImage: "photo.on.rectangle") { router.push(.photos) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 16)
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            Rectangle()
                .fill(LinkerColor.drawerBottomNavBorder)
                .frame(height: 1)
            HStack(spacing: 0) {
                BottomNavItem(label: "디데이", systemImage: "calendar.badge.clock") { router.push(.dday) }
                BottomNavItem(label: "에브리타임", systemImage: "graduationcap") { router.push(.everytimeTimetable) }
                BottomNavItem(label: "더보기", systemImage: "ellipsis.circle") { router.push(.more) }
            }
            .padding(.vertical, 12)
        }
    }

    private var partnerName: String {
        let name = model.partnerProfile?.nickname?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? "상대방" : name
    }

    private func update(_ change: (inout DrawerDisplayState) -> Void) {
        var next = model.drawerDisplay
        change(&next)
        model.updateDrawerDisplay(next)
    }
}

// MARK: - 커플 헤더

/// 아바타 지름 (#335 · Figma 72).
private let avatarSize: CGFloat = 72
/// 겹친 아바타 사이 흰 테두리 두께.
private let avatarRing: CGFloat = 3
/// 두 아바타가 겹치는 폭.
private let avatarOverlap: CGFloat = 17

private struct CoupleProfileHeader: View {
    let myName: String
    let myImageURL: String?
    /// nil 이면 미연결 상태로 그린다.
    let partnerName: String?
    let partnerImageURL: String?
    let onMyProfile: () -> Void
    let onCouple: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 오른쪽 (상대방 · `+`) 이 위로 겹친다.
            HStack(spacing: -(avatarOverlap + avatarRing * 2)) {
                CoupleAvatar(name: myName, imageURL: myImageURL, description: "내 프로필 사진")
                if let partnerName {
                    CoupleAvatar(name: partnerName, imageURL: partnerImageURL, description: "상대방 프로필 사진")
                } else {
                    AddPartnerAvatar()
                }
            }
            HStack(spacing: 2) {
                Text(myName)
                if let partnerName {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(LinkerColor.calendarPink)
                    Text(partnerName)
                }
            }
            .font(.pretendard(17, weight: .bold))
            .foregroundStyle(LinkerColor.textPrimary)
            .padding(.top, 14)

            if partnerName == nil {
                Text("상대방과 연결하고 일정을 공유해요")
                    .font(.pretendard(13, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
                    .padding(.top, 4)
            }

            HStack(spacing: 8) {
                HeaderActionButton(title: "내 프로필", systemImage: "gearshape", action: onMyProfile)
                HeaderActionButton(title: partnerName != nil ? "커플 설정" : "상대방 연결", systemImage: "link", action: onCouple)
            }
            .padding(.top, partnerName == nil ? 16 : 20)
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 4)
    }
}

/// 흰 테두리를 두른 원형 아바타. 사진이 없으면 이름 첫 글자.
private struct CoupleAvatar: View {
    let name: String
    let imageURL: String?
    let description: String

    var body: some View {
        ZStack {
            Circle().fill(LinkerColor.avatarPlaceholderBg)
            if let url = secureURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        initial
                    }
                }
            } else {
                initial
            }
        }
        .frame(width: avatarSize, height: avatarSize)
        .clipShape(.circle)
        .padding(avatarRing)
        .background(LinkerColor.surfaceCard, in: .circle)
        .accessibilityLabel(description)
    }

    private var initial: some View {
        Text(String(name.prefix(1)))
            .font(.pretendard(26, weight: .semibold))
            .foregroundStyle(LinkerColor.avatarPlaceholderFg)
    }

    /// Kakao CDN 이 http 로 주는 URL 을 ATS 통과용 https 로 바꾼다.
    private var secureURL: URL? {
        guard let imageURL, !imageURL.isEmpty else { return nil }
        let fixed = imageURL.hasPrefix("http://") ? "https://" + imageURL.dropFirst("http://".count) : imageURL
        return URL(string: fixed)
    }
}

/// 미연결 상태의 상대방 자리 — 회색 원 + 점선 테두리 + `+`.
private struct AddPartnerAvatar: View {
    var body: some View {
        ZStack {
            Circle().fill(LinkerColor.drawerButtonBg)
            Circle()
                .inset(by: 0.75)
                .stroke(LinkerColor.drawerAddPartnerDash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
        }
        .frame(width: avatarSize, height: avatarSize)
        .padding(avatarRing)
        .accessibilityLabel("상대방 연결")
    }
}

/// 헤더 하단 반반 버튼 — 회색 라운드 + 아이콘 + SemiBold 14.
private struct HeaderActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(.system(size: 14, weight: .medium))
                Text(title).font(.pretendard(14, weight: .semibold))
            }
            .foregroundStyle(LinkerColor.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(LinkerColor.drawerButtonBg, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 표시 옵션

private struct DrawerSectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.pretendard(12, weight: .semibold))
            .foregroundStyle(LinkerColor.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 8)
    }
}

/// 표시 옵션 행. 좌측 22pt 사각 체크박스 + 15pt 라벨, 행 전체가 탭 타겟.
private struct ToggleRow: View {
    let text: String
    let isOn: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                ZStack {
                    if isOn {
                        RoundedRectangle(cornerRadius: 5).fill(LinkerColor.drawerCheckBlue)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(LinkerColor.drawerCheckBlue, lineWidth: 2)
                    }
                }
                .frame(width: 22, height: 22)
                Text(text)
                    .font(.pretendard(15, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// 할 일 목록 · 사진첩 진입 카드 (#385).
private struct DrawerCard: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(width: 20)
                Text(title)
                    .font(.pretendard(15, weight: .medium))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LinkerColor.chevron)
            }
            .padding(12)
            .background(LinkerColor.drawerButtonBg, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

/// 하단 액션바 한 탭 (아이콘 위 · 라벨 아래).
private struct BottomNavItem: View {
    let label: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: systemImage).font(.system(size: 20))
                Text(label).font(.pretendard(12, weight: .semibold))
            }
            .foregroundStyle(LinkerColor.textPrimary)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
