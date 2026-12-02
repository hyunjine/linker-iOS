import PhotosUI
import SwiftUI

/// 커플 사진첩 화면 (Kotlin `PhotosScreen` · `PhotosRoute`). 드로어 "사진첩" 에서 진입.
///
/// 최신 달이 위에 오는 월별 그리드 (3열 정사각형 썸네일) + 우상단 추가 버튼. 사진 선택 → 날짜 확인 시트 → 업로드까지
/// 이 화면에서 끝내고, 화면 이동 (전체 보기 · 커플 연결) 만 라우터로 넘긴다.
/// 커플 미연결이면 그리드 대신 커플 연결 안내를 보여준다 — 사진은 커플 단위 데이터라 올릴 대상이 없다.
struct PhotosView: View {
    @Environment(AppRouter.self) private var router
    @State private var model: PhotosModel
    @State private var showPicker = false
    @State private var pickerItem: PhotosPickerItem?
    /// false 면 (프리뷰) 조회 · 구독을 하지 않는다.
    private let live: Bool

    init() {
        _model = State(initialValue: PhotosModel())
        live = true
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인용. 주어진 모델을 그대로 그리고 서버 조회를 하지 않는다.
    ///
    /// - Parameter model: 표시할 상태가 채워진 모델.
    init(previewModel model: PhotosModel) {
        _model = State(initialValue: model)
        live = false
    }
    #endif

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if model.uploading { uploadingBanner }
            if model.failed && model.pending == nil { failureBanner }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(LinkerColor.surfaceGray)
        .appNavigationBar(title: "사진첩") {
            if isCoupleLinked {
                Button(action: openPicker) {
                    Image(systemName: "plus")
                        .foregroundStyle(LinkerColor.textPrimary)
                }
                .accessibilityLabel("사진 추가")
                .disabled(model.preparing)
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await model.picked(data)
            }
        }
        .appBottomSheet(
            isPresented: Binding(get: { model.pending != nil }, set: { if !$0 { model.cancelPending() } })
        ) {
            PhotoDateConfirmSheet(
                preview: model.pending?.previewImage,
                // 사진첩에서 올리면 오늘이 기본값 (날짜 상세에서 올리면 그 날짜).
                initialDate: PhotoDate.today,
                busy: model.uploading,
                failed: model.failed
            ) { date in
                Task { await model.confirmUpload(date: date) }
            }
            .interactiveDismissDisabled(model.uploading)
        }
        .overlay {
            if model.preparing { ProgressView().controlSize(.large) }
        }
        .task {
            guard live else { return }
            await model.reload()
        }
        .task {
            guard live else { return }
            await model.observeRealtime()
        }
    }

    // MARK: - 상태별 콘텐츠

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            PhotoGridSkeleton()
        case .noCouple:
            messageState(
                "사진첩은 상대방과 연결한 뒤 쓸 수 있어요.\n연결하면 둘이 함께 사진을 모을 수 있어요.",
                button: "상대방 연결"
            ) { router.push(.coupleLink) }
        case let .loaded(sections) where sections.isEmpty:
            messageState("아직 사진이 없어요.\n날짜를 정해 첫 사진을 올려보세요.", button: "첫 사진 추가", action: openPicker)
        case let .loaded(sections):
            PhotoGrid(sections: sections) { router.push(.photoViewer(photoID: $0.id)) }
        }
    }

    private var isCoupleLinked: Bool {
        if case .noCouple = model.state { false } else { true }
    }

    private func openPicker() {
        showPicker = true
    }

    private func messageState(_ message: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 20) {
            Text(message)
                .font(.pretendard(15))
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .foregroundStyle(LinkerColor.textSecondary)
            PrimaryButton(button, action: action)
        }
        .padding(.horizontal, 32)
    }

    // MARK: - 배너

    /// 업로드 진행 배너.
    private var uploadingBanner: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).tint(LinkerColor.primaryBlue)
            Text("사진을 올리는 중…")
                .font(.pretendard(14))
                .foregroundStyle(LinkerColor.primaryBlue)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(LinkerColor.primaryBlue.opacity(0.12), in: .rect(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// 업로드 실패 배너 — "다시 시도" · 닫기.
    private var failureBanner: some View {
        HStack(spacing: 4) {
            Text("사진을 올리지 못했어요.")
                .font(.pretendard(14))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("다시 시도") { Task { await model.retryUpload() } }
                .font(.pretendard(14, weight: .bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            Button {
                model.dismissFailure()
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .accessibilityLabel("닫기")
        }
        .buttonStyle(.plain)
        .foregroundStyle(LinkerColor.chipHolidayText)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(LinkerColor.chipHolidayBg, in: .rect(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

/// 썸네일 사이 간격. iOS 사진 앱처럼 화면 끝까지 꽉 채운다 (좌우 여백 없음).
private let gridSpacing: CGFloat = 2

/// 월별 3열 정사각형 그리드.
private struct PhotoGrid: View {
    let sections: [PhotoMonthSection]
    let onTap: (PhotoItem) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 3)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: gridSpacing) {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.photos) { photo in
                            Button { onTap(photo) } label: {
                                PhotoImage(path: photo.thumbPath, url: photo.thumbURL)
                                    .aspectRatio(1, contentMode: .fit)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(PhotoDate.display(photo.takenOn)) 사진")
                        }
                    } header: {
                        Text(section.label)
                            .font(.pretendard(15, weight: .semibold))
                            .foregroundStyle(LinkerColor.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                            .padding(.bottom, 8)
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }
}

/// 최초 로딩 스켈레톤 — 월 제목 자리 + 썸네일 칸.
private struct PhotoGridSkeleton: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBar(width: 90, height: 15, color: LinkerColor.skeletonLabel)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 8)
            LazyVGrid(columns: columns, spacing: gridSpacing) {
                ForEach(0..<12, id: \.self) { _ in
                    SkeletonBox(Rectangle(), color: LinkerColor.skeletonLabel)
                        .aspectRatio(1, contentMode: .fit)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityLabel("불러오는 중")
    }
}

#if DEBUG
extension PhotosModel {
    /// 프리뷰 · 화면 확인용 모델.
    ///
    /// - Parameters:
    ///   - state: 목록 상태.
    ///   - uploading: 업로드 진행 중.
    ///   - failed: 업로드 실패.
    /// - Returns: 상태가 채워진 모델.
    static func preview(_ state: State, uploading: Bool = false, failed: Bool = false) -> PhotosModel {
        let model = PhotosModel()
        model.debugSet(state: state, uploading: uploading, failed: failed)
        return model
    }
}

#Preview("사진첩 · 빈 상태") {
    NavigationStack { PhotosView(previewModel: .preview(.loaded([]))) }
        .environment(AppRouter())
}

#Preview("사진첩 · 미연결") {
    NavigationStack { PhotosView(previewModel: .preview(.noCouple)) }
        .environment(AppRouter())
}

#Preview("사진첩 · 로딩") {
    NavigationStack { PhotosView(previewModel: .preview(.loading)) }
        .environment(AppRouter())
}
#endif
