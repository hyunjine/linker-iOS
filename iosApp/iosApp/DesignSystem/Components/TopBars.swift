import SwiftUI

// 상단 바 계열.
//
// - NavigationStack 안의 push 화면: 네이티브 내비게이션 바를 쓴다 → `.appNavigationBar(title:)`.
//   iOS 26 시스템 back 버튼이 Compose `BackCircleButton` 과 같은 글래스 원형이다.
// - 스택 밖 (풀스크린 커버 등): ``AppTopBar`` / ``FrostedTopBar``.
// - 시트 안 편집 툴바: ``SheetToolbar`` (✕ · 타이틀 · 저장 pill) 또는 ``ModalTopBar`` (텍스트 버튼).

/// iOS 26 톤 상단 앱바 (Compose `AppTopBar`). 좌측 글래스 원형 뒤로가기 + 중앙 타이틀 + 우측 슬롯.
struct AppTopBar<Trailing: View>: View {
    /// 중앙 타이틀.
    let title: String
    /// 뒤로가기 탭 콜백.
    let onBack: () -> Void
    /// 우측 액션 슬롯 (저장 pill · 아이콘 버튼 등).
    @ViewBuilder let trailing: () -> Trailing

    /// - Parameters:
    ///   - title: 중앙 타이틀.
    ///   - onBack: 뒤로가기 탭 콜백.
    ///   - trailing: 우측 액션 슬롯.
    init(_ title: String, onBack: @escaping () -> Void, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.onBack = onBack
        self.trailing = trailing
    }

    var body: some View {
        ZStack {
            Text(title)
                .linkerFont(.headline)
                .foregroundStyle(LinkerColor.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64)
            HStack {
                BackCircleButton(action: onBack)
                Spacer()
                trailing()
            }
        }
        .frame(height: 54)
        .padding(.horizontal, 16)
    }
}

extension AppTopBar where Trailing == EmptyView {
    /// 우측 슬롯 없는 상단 바.
    ///
    /// - Parameters:
    ///   - title: 중앙 타이틀.
    ///   - onBack: 뒤로가기 탭 콜백.
    init(_ title: String, onBack: @escaping () -> Void) {
        self.init(title, onBack: onBack) { EmptyView() }
    }
}

/// 화면 배경과 같은 ``LinkerColor/surfaceGray`` 단색 상단 바 (Compose `FrostedTopBar`, #329).
///
/// status bar 영역까지 배경을 깔아 스크롤 컨텐츠와 이질감 없이 분리한다.
struct FrostedTopBar: View {
    /// 중앙 타이틀.
    let title: String
    /// 뒤로가기 탭 콜백.
    let onBack: () -> Void

    var body: some View {
        AppTopBar(title, onBack: onBack)
            .background(LinkerColor.surfaceGray, ignoresSafeAreaEdges: .top)
    }
}

/// iOS 26 모달 편집 화면용 텍스트 버튼 툴바 (Compose `ModalTopBar`). 좌 "취소" / 중앙 타이틀 / 우 "저장".
struct ModalTopBar: View {
    /// 중앙 타이틀.
    let title: String
    /// 좌측 버튼 라벨 (관례상 "취소").
    let leadingText: String
    /// 좌측 버튼 탭 콜백.
    let onLeading: () -> Void
    /// 우측 버튼 라벨 (관례상 "저장" / "완료").
    let trailingText: String
    /// 우측 버튼 활성 여부. `false` 면 30% 톤 + 탭 무시.
    var trailingEnabled: Bool = true
    /// 우측 버튼 탭 콜백.
    let onTrailing: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(.pretendard(15, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            HStack {
                Button(leadingText, action: onLeading)
                    .font(.pretendard(15))
                    .foregroundStyle(LinkerColor.primaryBlue)
                Spacer()
                Button(trailingText, action: onTrailing)
                    .font(.pretendard(15, weight: .semibold))
                    .foregroundStyle(LinkerColor.primaryBlue.opacity(trailingEnabled ? 1 : 0.3))
                    .disabled(!trailingEnabled)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

/// 편집용 바텀시트 상단 툴바 (Compose `SheetToolbar`). 좌 ✕ 글래스 원 + 중앙 타이틀 + 우 글래스 저장 pill.
struct SheetToolbar: View {
    /// 중앙 타이틀.
    let title: String
    /// 저장 버튼 라벨 (기본 "저장").
    var confirmLabel: String = "저장"
    /// 저장 활성 여부.
    var confirmEnabled: Bool = true
    /// `true` 면 저장 pill 에 인디케이터 표시 + 탭 무시 (#269).
    var confirmLoading: Bool = false
    /// ✕ 탭 콜백 — 시트 닫기.
    let onCancel: () -> Void
    /// 저장 탭 콜백.
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .linkerFont(.headline)
                .foregroundStyle(LinkerColor.textPrimary)
            HStack {
                CircleCloseButton(action: onCancel)
                Spacer()
                SaveActionPill(label: confirmLabel, enabled: confirmEnabled, loading: confirmLoading, action: onConfirm)
            }
        }
        .frame(height: 44)
    }
}

extension View {
    /// NavigationStack 화면에 앱 톤 내비게이션 바를 붙인다. 인라인 타이틀을 Pretendard 로 그리고
    /// 우측 액션을 툴바에 올린다. back 버튼은 시스템 (iOS 26 글래스 원형) 을 그대로 쓴다.
    ///
    /// - Parameters:
    ///   - title: 중앙 타이틀.
    ///   - trailing: 우측 툴바 액션. iOS 26 에서 자동으로 글래스 버튼이 된다.
    /// - Returns: 내비게이션 바가 설정된 뷰.
    func appNavigationBar<Trailing: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let trailingView = trailing()
        return navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .linkerFont(.headline)
                        .foregroundStyle(LinkerColor.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) { trailingView }
            }
    }

    /// 우측 액션 없는 ``appNavigationBar(title:trailing:)``.
    ///
    /// - Parameter title: 중앙 타이틀.
    /// - Returns: 내비게이션 바가 설정된 뷰.
    func appNavigationBar(title: String) -> some View {
        appNavigationBar(title: title) { EmptyView() }
    }
}

#Preview("Top bars") {
    VStack(spacing: 24) {
        AppTopBar("프로필 편집", onBack: {}) {
            SaveActionPill(label: "저장") {}
        }
        .background(LinkerColor.previewGlassBackground)
        FrostedTopBar(title: "D-day", onBack: {})
        ModalTopBar(title: "일정 편집", leadingText: "취소", onLeading: {}, trailingText: "저장", onTrailing: {})
            .background(LinkerColor.surfaceCard)
        SheetToolbar(title: "닉네임", onCancel: {}, onConfirm: {})
            .padding(.horizontal, 16)
    }
    .frame(maxHeight: .infinity)
    .background(LinkerColor.surfaceGray)
}

#Preview("Navigation bar") {
    NavigationStack {
        List { Text("내용") }
            .appNavigationBar(title: "설정") {
                Button("저장") {}
            }
    }
}
