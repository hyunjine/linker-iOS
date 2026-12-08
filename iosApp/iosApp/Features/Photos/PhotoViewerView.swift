import SwiftUI

/// 사진 전체 보기 (Kotlin `PhotoViewerScreen` · `PhotoViewerRoute`). 사진첩 썸네일에서 진입.
///
/// 사진 · 날짜 · 올린 사람을 보여주고, **내가 올린 사진에만** 삭제 버튼을 노출한다 (서버 RLS `couple_photos_delete`
/// 가 실제 권한을 강제하고, 화면은 그에 맞춰 가린다). 2.0.0 에서 좌우 스와이프로 커플 사진을 넘겨 보고,
/// 핀치 · 더블 탭으로 확대할 수 있게 했다 (1.x 는 1:1 크롭 한 장). 확대는 ``ZoomablePhoto`` (`UIScrollView` 기반, #533).
struct PhotoViewerView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: PhotoViewerModel
    /// 삭제 확인 알림 (#471).
    @State private var confirmsDelete = false
    /// false 면 (프리뷰) 조회를 하지 않는다.
    private let live: Bool

    /// - Parameter photoID: 처음 보여줄 사진 id.
    init(photoID: UUID) {
        _model = State(initialValue: PhotoViewerModel(photoID: photoID))
        live = true
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인용. 주어진 모델을 그대로 그리고 서버 조회를 하지 않는다.
    ///
    /// - Parameter model: 표시할 상태가 채워진 모델.
    init(previewModel model: PhotoViewerModel) {
        _model = State(initialValue: model)
        live = false
    }
    #endif

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.state {
            case .loading:
                Color.clear
            case .notFound:
                Text("사진을 찾을 수 없어요.\n이미 삭제되었을 수 있어요.")
                    .font(.linker(15))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(LinkerColor.textSecondary)
            case let .loaded(items):
                VStack(spacing: 24) {
                    TabView(selection: $model.selection) {
                        ForEach(items) { photo in
                            ZoomablePhoto(photo: photo, isActive: photo.id == model.selection)
                                .tag(photo.id)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(maxHeight: .infinity)

                    if let photo = model.current {
                        details(photo)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "사진")
        .appAlert(
            "사진을 삭제할까요?",
            isPresented: $confirmsDelete,
            message: "삭제하면 되돌릴 수 없어요.",
            actions: [
                AlertAction("삭제", style: .destructive) {
                    Task { await model.deleteCurrent { router.pop() } }
                },
                AlertAction("취소", style: .cancel),
            ]
        )
        .task {
            guard live else { return }
            await model.load()
        }
        .task {
            // 파트너가 지운 사진이 넘겨 보기 목록에 남지 않게 (#540).
            guard live else { return }
            await model.observeRealtime()
        }
        .onChange(of: scenePhase) { _, phase in
            guard live, phase == .active else { return }
            Task { await model.refresh() }
        }
        .task(id: model.selection) {
            guard live else { return }
            await model.signAroundSelection()
        }
    }

    private func details(_ photo: PhotoItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            infoCard(date: PhotoDate.display(photo.takenOn), uploader: photo.uploaderLabel)
            if model.deleteFailed {
                Text("삭제하지 못했어요. 다시 시도해 주세요.")
                    .font(.linker(13))
                    .foregroundStyle(LinkerColor.destructiveRed)
                    .padding(.horizontal, 4)
            }
            if photo.deletable {
                Button {
                    confirmsDelete = true
                } label: {
                    Text(model.deleting ? "삭제 중…" : "사진 삭제")
                        .font(.linker(16, weight: .medium))
                        .foregroundStyle(LinkerColor.destructiveRed)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(model.deleting)
            }
        }
    }

    /// 날짜 · 올린 사람 두 행. 더보기 화면의 카드 리스트와 같은 규격.
    private func infoCard(date: String, uploader: String) -> some View {
        VStack(spacing: 0) {
            infoRow("날짜", value: date)
            LinkerColor.cardDivider
                .frame(height: 1)
                .padding(.leading, 16)
            infoRow("올린 사람", value: uploader)
        }
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.linker(16, weight: .medium))
                .foregroundStyle(LinkerColor.textPrimary)
            Spacer()
            Text(value)
                .font(.linker(16))
                .foregroundStyle(LinkerColor.textSecondary)
        }
        .padding(16)
    }
}
