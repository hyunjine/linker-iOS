import SwiftUI

/// 본인 · 상대방 에브리타임 시간표 화면 (#306). Kotlin `EverytimeTimetableRoute` 이식.
///
/// 상단 세그먼트로 본인 · 상대방을 바꾸고, 활성 탭의 시간표 (학기 칩 + 격자) 또는 빈 상태를 보여준다.
/// 본인 탭 빈 상태의 "URL 추가하기" → URL 입력 시트 → 저장하면 바로 닫고 (낙관적) 백그라운드에서 저장 · 재조회.
struct EverytimeTimetableView: View {
    @State private var model: EverytimeTimetableModel
    @State private var showsURLSheet = false

    /// - Parameter model: 화면 모델. 기본은 서버 조회 모델 (프리뷰 · DEBUG 확인 시 주입).
    init(model: EverytimeTimetableModel = EverytimeTimetableModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            AppSegmentedControl(
                [EverytimeTimetableModel.Owner.me, .partner],
                selection: Binding(get: { model.activeOwner }, set: { model.selectTab($0) }),
                label: { model.tabLabel($0) }
            )
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 16)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "에브리타임 시간표", trailing: editAction)
        .task { await model.start() }
        .appBottomSheet(
            isPresented: $showsURLSheet,
            background: LinkerColor.surfaceGray,
            showsDragIndicator: false,
            onDismiss: { model.clearURLSaveError() }
        ) {
            EverytimeURLSheet(
                initial: model.myIdentifier.map(EverytimeURL.shareURL(for:)) ?? "",
                onCancel: { showsURLSheet = false },
                onConfirm: { raw in
                    showsURLSheet = false
                    model.saveMyURL(raw)
                }
            )
        }
        .appAlert(
            model.urlSaveError ?? "",
            isPresented: Binding(get: { model.urlSaveError != nil && !showsURLSheet }, set: { if !$0 { model.clearURLSaveError() } }),
            actions: [AlertAction("확인", style: .cancel)]
        )
    }

    /// 내비게이션 바 우측 "편집" (Figma 224:2113) — 내 URL 이 등록돼 있을 때만, 탭하면 URL 수정 시트.
    private var editAction: NavigationBarTrailing? {
        guard !model.loadingProfiles, model.myIdentifier != nil else { return nil }
        return .text("편집") { showsURLSheet = true }
    }

    @ViewBuilder
    private var content: some View {
        let active = model.activeOwner
        let payload = model.tab(active)
        if model.loadingProfiles {
            loadingContent
        } else if model.identifier(of: active) == nil {
            EverytimeEmptyState(owner: active) { showsURLSheet = true }
                .padding(.bottom, 40)
        } else if payload.loading && payload.timetable == nil {
            loadingContent
        } else if let error = payload.error, payload.timetable == nil {
            Text(error)
                .font(.pretendard(14))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity)
                .frame(height: 160)
        } else if let timetable = payload.timetable {
            ScrollView {
                VStack(spacing: 12) {
                    if !payload.semesters.isEmpty {
                        SemesterChips(
                            semesters: payload.semesters,
                            activeIdentifier: timetable.identifier,
                            onSelect: model.selectSemester
                        )
                    }
                    EverytimeTimetableGrid(lectures: timetable.lectures)
                        .padding(.horizontal, 16)
                }
                .padding(.bottom, 16)
            }
            .scrollsToTopOnTitleTap()
        }
    }

    /// 로딩 스켈레톤 (#400) — 학기 칩 자리 + 실제 격자 위 회색 강의 블록.
    private var loadingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    SkeletonBox(Capsule(), color: LinkerColor.skeletonLabel)
                        .frame(width: 96, height: 34)
                }
            }
            EverytimeTimetableGrid(skeletonSlots: EverytimeSkeletonSlot.defaults)
        }
        .padding(.horizontal, 16)
    }
}

/// 학기 칩 — 응답의 `primaryTables` 순서 그대로. 활성 칩은 파란 배경.
private struct SemesterChips: View {
    let semesters: [EverytimeSemester]
    let activeIdentifier: String
    let onSelect: (EverytimeSemester) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(semesters, id: \.identifier) { semester in
                    let active = semester.identifier == activeIdentifier
                    Button { onSelect(semester) } label: {
                        Text("\(String(semester.year))년 \(semester.semester)학기")
                            .font(.pretendard(13, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? LinkerColor.onPrimary : LinkerColor.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(active ? LinkerColor.primaryBlue : LinkerColor.surfaceCard, in: .capsule)
                            .overlay {
                                if !active { Capsule().strokeBorder(LinkerColor.separator, lineWidth: 1) }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// 활성 탭에 identifier 가 없을 때의 빈 상태. "URL 추가하기" 는 본인 탭에서만 (본인 URL 만 등록할 수 있다).
private struct EverytimeEmptyState: View {
    let owner: EverytimeTimetableModel.Owner
    let onAddURL: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "tablecells")
                .font(.system(size: 60, weight: .regular))
                .foregroundStyle(LinkerColor.chevron)
                .frame(width: 80, height: 80)
            Text(owner == .me ? "아직 시간표가 없어요" : "상대방이 아직 등록하지 않았어요")
                .font(.pretendard(18, weight: .bold))
                .foregroundStyle(LinkerColor.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 20)
            Text(owner == .me
                 ? "URL 을 추가하면 상대방과\n서로의 시간표를 확인할 수 있어요"
                 : "상대방이 URL 을 등록하면\n여기서 바로 시간표를 볼 수 있어요")
                .font(.pretendard(14, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 8)
            if owner == .me {
                SaveActionPill(label: "URL 추가하기", action: onAddURL)
                    .padding(.top, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("시간표") {
    NavigationStack {
        EverytimeTimetableView(model: .preview(
            myIdentifier: "sample2",
            me: .init(timetable: EverytimeTimetableModel.sampleTimetable, semesters: EverytimeTimetableModel.sampleTimetable.availableSemesters)
        ))
    }
}

#Preview("빈 상태") {
    NavigationStack { EverytimeTimetableView(model: .preview()) }
}

#Preview("로딩") {
    NavigationStack { EverytimeTimetableView(model: .preview(loadingProfiles: true)) }
}
#endif
