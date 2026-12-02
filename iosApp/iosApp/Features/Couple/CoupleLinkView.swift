import SwiftUI

/// 커플 연결 진입 화면. Kotlin `CoupleLinkRoute` · `CoupleLinkScreen` 이식.
///
/// - 미연결: "내 초대코드 만들기" · "상대 코드로 연결하기" 두 선택지. 코드 입력만 하러 온 유저가 자기 커플을 만들지 않도록 분리했다.
/// - 연결됨 ("커플 관리"): 파트너 프로필 카드 + 공동 캘린더 색 (프리셋 · 커스텀).
///   연결 해제 UI 는 #381 에서 빠졌다 (`CouplesRepository.unlink()` 는 남아 있다).
/// - 화면이 보일 때마다 다시 조회해 파트너가 바꾼 프로필을 반영한다.
struct CoupleLinkView: View {
    @Environment(AppRouter.self) private var router

    @State private var model: CoupleLinkModel
    @State private var customColorSheetShown = false

    /// - Parameter model: 화면 모델. 기본은 새 모델 (미리보기에서 상태를 지정한 모델을 넣는다).
    init(model: CoupleLinkModel = CoupleLinkModel()) {
        _model = State(initialValue: model)
    }

    private var title: String {
        if case .paired = model.state { return "커플 관리" }
        return "커플 연결"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch model.state {
                case .loading:
                    CoupleChoicesSkeleton()
                case .notPaired:
                    notPairedContent
                case let .paired(partner, usColorID):
                    pairedContent(partner: partner, usColorID: usColorID ?? CoupleLinkModel.defaultUsColorID)
                }
            }
        }
        .scrollsToTopOnTitleTap()
        .scrollBounceBehavior(.basedOnSize)
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: title)
        .task { await model.refresh() }
        .customColorSheet(isPresented: $customColorSheetShown, initialHex: customColorInitialHex) { hex in
            Task { await model.updateUsColor(hex) }
        }
    }

    private var customColorInitialHex: String {
        var usColorID: String?
        if case let .paired(_, id) = model.state { usColorID = id }
        return LinkerColor.calendarColor(for: usColorID ?? CoupleLinkModel.defaultUsColorID).rgbHexString()
    }

    // MARK: - 미연결

    private var notPairedContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            CoupleDescriptionText("상대에게 내 코드를 공유하거나\n상대의 코드로 연결하세요.")
            CoupleChoiceCard(title: "내 초대코드 만들기", subtitle: "코드를 상대에게 공유해 연결합니다") {
                router.push(.coupleInviteCode)
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)
            CoupleChoiceCard(title: "상대 코드로 연결하기", subtitle: "상대가 준 6자 코드를 입력해 연결합니다") {
                router.push(.coupleJoin)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
    }

    // MARK: - 연결됨

    private func pairedContent(partner: UserProfile?, usColorID: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let partner {
                PartnerProfileCard(partner: partner)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("공동 캘린더 색상")
                    .font(.pretendard(13, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
                    .padding(.leading, 4)
                CalendarColorPaletteCard(selectedID: usColorID, cornerRadius: 16, verticalPadding: 12) { id in
                    Task { await model.updateUsColor(id) }
                } onCustom: {
                    customColorSheetShown = true
                }
                Text("마지막 무지개 원을 눌러 원하는 색을 직접 고를 수 있어요")
                    .font(.pretendard(12))
                    .foregroundStyle(LinkerColor.textSecondary)
                    .padding(.leading, 4)
                if let error = model.saveError {
                    Text(error)
                        .font(.pretendard(12))
                        .foregroundStyle(LinkerColor.destructiveRed)
                        .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 24)
    }
}

/// 파트너 프로필 카드 (읽기 전용). 원형 아바타 (없으면 닉네임 첫 글자) · 닉네임 · 생일 · 파트너 캘린더 색 점.
private struct PartnerProfileCard: View {
    let partner: UserProfile

    private var name: String {
        let nickname = partner.nickname?.trimmingCharacters(in: .whitespaces) ?? ""
        return nickname.isEmpty ? "파트너" : nickname
    }

    var body: some View {
        HStack(spacing: 16) {
            avatar
                .frame(width: 64, height: 64)
                .background(LinkerColor.avatarPlaceholderBg)
                .clipShape(.circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.pretendard(18, weight: .bold))
                    .foregroundStyle(LinkerColor.textPrimary)
                let handle = ProfileFormatting.handleString(fromISO: partner.birthDate)
                if !handle.isEmpty {
                    Text(handle)
                        .font(.pretendard(14))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 캘린더에서 파트너 일정이 어떤 색으로 뜨는지 미리보기.
            Circle()
                .fill(LinkerColor.calendarColor(for: partner.calendarColor))
                .frame(width: 14, height: 14)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var avatar: some View {
        if let url = ProfileFormatting.secureImageURL(partner.profileImageUrl) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
            .accessibilityLabel("파트너 프로필 사진")
        } else {
            Text(String(name.prefix(1)))
                .font(.pretendard(26, weight: .semibold))
                .foregroundStyle(LinkerColor.avatarPlaceholderFg)
        }
    }
}

/// 선택지 카드 — 제목 · 부제 · `›` (Compose `ChoiceCard`).
private struct CoupleChoiceCard: View {
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.pretendard(17, weight: .semibold))
                        .foregroundStyle(LinkerColor.textPrimary)
                    Text(subtitle)
                        .font(.pretendard(13))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("›")
                    .font(.pretendard(22, weight: .medium))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

/// 선택지 로딩 스켈레톤 — 설명 두 줄 + 카드 두 장 자리.
private struct CoupleChoicesSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                SkeletonBar(width: 200, height: 14, color: LinkerColor.skeletonLabel)
                SkeletonBar(width: 150, height: 14, color: LinkerColor.skeletonLabel)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            ForEach(0..<2, id: \.self) { index in
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBar(width: 140, height: 16)
                    SkeletonBar(width: 200, height: 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
                .padding(.horizontal, 16)
                .padding(.top, index == 0 ? 24 : 12)
            }
        }
        .accessibilityLabel("불러오는 중")
    }
}

/// 커플 화면 상단 설명 문구 (15pt · 행간 20 · 회색).
struct CoupleDescriptionText: View {
    let text: String

    /// - Parameter text: 설명 문구.
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.pretendard(15))
            .lineSpacing(20 - 15 * 1.19)
            .foregroundStyle(LinkerColor.textSecondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Not paired") {
    let model = CoupleLinkModel()
    model.setPreviewState(.notPaired)
    return NavigationStack { CoupleLinkView(model: model) }
        .environment(AppRouter())
}
