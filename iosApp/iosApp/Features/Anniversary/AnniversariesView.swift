import SwiftUI

/// 기념일 목록 화면 (Kotlin `AnniversariesScreen`). 검색 결과에서 진입.
///
/// 카드 탭 → 수정 시트, "삭제" → 바로 삭제 (Kotlin 과 같음), 우상단 + → 추가 시트.
struct AnniversariesView: View {
    @State private var model: AnniversariesModel
    @State private var editor: AnniversaryEditorTarget?
    @Environment(MainModel.self) private var mainModel: MainModel?

    /// - Parameter model: 화면 모델. nil 이면 실제 Repository 를 쓰는 모델.
    init(model: AnniversariesModel? = nil) {
        _model = State(initialValue: model ?? AnniversariesModel())
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(
                title: "기념일",
                trailing: .icon("plus", accessibilityLabel: "기념일 추가") {
                    if !model.busy { editor = .new }
                }
            )
            .task { await model.reload() }
            .refreshable { await model.reload() }
            // 추가 · 수정 · 삭제 결과를 메인 달력 기념일 chip 에도 반영.
            .onChange(of: model.items) { mainModel?.loadAnniversaries() }
            .appBottomSheet(
                item: $editor,
                sizing: .detents([.large]),
                background: LinkerColor.surfaceGray,
                showsDragIndicator: false
            ) { target in
                AnniversaryEditorSheet(target: target, busy: model.busy) { draft in
                    editor = nil
                    Task {
                        switch target {
                        case .new: await model.add(draft)
                        case let .edit(item): await model.update(id: item.id, draft)
                        }
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if !model.loaded {
            AnniversariesSkeleton()
        } else if model.loadFailed {
            LoadFailedContent("기념일을 불러오지 못했어요") {
                Task { await model.retry() }
            }
        } else if model.items.isEmpty {
            ScrollView {
                Text("아직 기념일이 없어요.\n우측 상단 + 로 추가하세요.")
                    .font(.pretendard(15))
                    .foregroundStyle(LinkerColor.textSecondary)
                    .containerRelativeFrame([.horizontal, .vertical])
            }
            .scrollsToTopOnTitleTap()
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.items) { item in
                        AnniversaryRow(item: item) {
                            if !model.busy { editor = .edit(item) }
                        } onDelete: {
                            guard !model.busy else { return }
                            Task { await model.delete(id: item.id) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollsToTopOnTitleTap()
        }
    }
}

/// 추가 · 수정 시트 대상.
enum AnniversaryEditorTarget: Identifiable, Hashable {
    /// 새 기념일.
    case new
    /// 기존 기념일 수정.
    case edit(Anniversary)

    var id: String {
        switch self {
        case .new: "new"
        case let .edit(item): item.id.uuidString
        }
    }
}

/// 기념일 카드 — 제목 · 날짜 (· 매년) + "삭제".
private struct AnniversaryRow: View {
    let item: Anniversary
    let onTap: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.pretendard(17, weight: .semibold))
                        .foregroundStyle(LinkerColor.textPrimary)
                    Text(Self.subtitle(for: item))
                        .font(.pretendard(13))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("수정")

            Button("삭제", action: onDelete)
                .font(.pretendard(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(.rect(cornerRadius: 6))
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title) 삭제")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 14))
    }

    /// `yyyy. MM. dd.` (+ ` · 매년`).
    static func subtitle(for item: Anniversary) -> String {
        let base = CalendarDate(iso: item.date).map(anniversaryDateText) ?? item.date
        return item.repeatYearly ? "\(base) · 매년" : base
    }
}

/// 기념일 날짜 표기 `yyyy. MM. dd.` (Kotlin `formatDate`).
///
/// - Parameter day: 날짜.
/// - Returns: 표기 문자열.
func anniversaryDateText(_ day: CalendarDate) -> String {
    "\(day.dottedSpaced)."
}

/// 첫 조회 스켈레톤 — 카드 3장.
private struct AnniversariesSkeleton: View {
    private let widths: [CGFloat] = [120, 96, 140]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(widths, id: \.self) { width in
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBar(width: width, height: 16)
                        SkeletonBar(width: 110, height: 12)
                    }
                    Spacer()
                    SkeletonBar(width: 28, height: 12)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 14))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("불러오는 중")
    }
}

#if DEBUG
#Preview("Empty") {
    NavigationStack { AnniversariesView(model: AnniversariesModel(previewItems: [])) }
}

#Preview("Filled") {
    NavigationStack { AnniversariesView(model: AnniversariesModel(previewItems: Anniversary.previewItems)) }
}

extension Anniversary {
    /// 미리보기 · 디버그 진입용 샘플.
    static let previewItems: [Anniversary] = [
        Anniversary(id: UUID(), coupleID: UUID(), title: "처음 만난 날", date: "2024-03-14", repeatYearly: true),
        Anniversary(id: UUID(), coupleID: UUID(), title: "100일", date: "2024-06-22", repeatYearly: false),
        Anniversary(id: UUID(), coupleID: UUID(), title: "1주년", date: "2025-03-14", repeatYearly: true),
    ]
}
#endif
