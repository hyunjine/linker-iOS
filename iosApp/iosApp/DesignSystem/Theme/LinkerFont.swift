import SwiftUI
import UIKit

/// 앱 폰트 굵기. 시스템 폰트 (SF Pro, 한글은 Apple SD Gothic Neo 폴백) 의 4종 (Regular · Medium · Semibold · Bold) 만 쓴다.
enum LinkerFontWeight: CaseIterable {
    /// Regular.
    case regular
    /// Medium.
    case medium
    /// Semibold.
    case semibold
    /// Bold.
    case bold

    /// SwiftUI 굵기.
    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }

    /// UIKit 굵기. 기본 행간 계산 (``LinkerTextStyle`` 의 `lineHeight` 보정) 에 쓴다.
    var uiFontWeight: UIFont.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }
}

/// 구 이름 호환 별칭. 병렬 브랜치가 머지될 때 빌드가 깨지지 않도록 남겨 둔다 (#492).
@available(*, deprecated, renamed: "LinkerFontWeight")
typealias PretendardWeight = LinkerFontWeight

extension Font {
    /// 앱 폰트 (시스템 폰트 SF Pro). 한글은 시스템 폴백인 Apple SD Gothic Neo 로 그려진다.
    ///
    /// 크기는 Dynamic Type 에 맞춰 `.body` 기준으로 함께 커진다 (렌더 시점의 글자 크기 설정 기준).
    ///
    /// - Parameters:
    ///   - size: 기본 (Large) 글자 크기 설정에서의 포인트 크기.
    ///   - weight: 굵기. 기본 Regular.
    /// - Returns: 시스템 폰트.
    static func linker(_ size: CGFloat, weight: LinkerFontWeight = .regular) -> Font {
        .system(size: UIFontMetrics(forTextStyle: .body).scaledValue(for: size), weight: weight.fontWeight)
    }

    /// 구 이름 호환 별칭. ``linker(_:weight:)`` 와 같다 (#492).
    ///
    /// - Parameters:
    ///   - size: 포인트 크기.
    ///   - weight: 굵기. 기본 Regular.
    /// - Returns: 시스템 폰트.
    @available(*, deprecated, renamed: "linker(_:weight:)")
    static func pretendard(_ size: CGFloat, weight: LinkerFontWeight = .regular) -> Font {
        linker(size, weight: weight)
    }
}

/// 앱에서 실제 쓰이는 텍스트 스타일 (`fontSize` × `fontWeight` 빈도 상위) 을 이름 붙인 토큰.
///
/// ```swift
/// Text("프로필 편집").linkerFont(.headline)
/// Text("본문").font(.linker(17))   // 토큰에 없는 조합
/// ```
enum LinkerTextStyle: CaseIterable {
    /// 32 Bold — 큰 숫자 · 온보딩 타이틀.
    case largeTitle
    /// 26 SemiBold — 화면 대제목.
    case title
    /// 22 Regular — 휠 피커 항목.
    case title2
    /// 18 Bold — 카드 · 섹션 제목.
    case title3
    /// 17 SemiBold · 22 행간 — 상단 바 타이틀 · 알림창 제목.
    case headline
    /// 17 Regular · 22 행간 — 입력 필드 · 리스트 행.
    case body
    /// 16 SemiBold — 강조 본문.
    case callout
    /// 15 SemiBold — 알림창 · 저장 pill 버튼 라벨.
    case button
    /// 15 Medium — 보조 강조.
    case subheadlineMedium
    /// 15 Regular — 검색 필드 · 보조 본문.
    case subheadline
    /// 14 Regular · 20 행간 — 알림창 본문 · 설명.
    case footnote
    /// 13 SemiBold — 선택된 세그먼트 · 강조 캡션.
    case captionEmphasized
    /// 13 Medium — 세그먼트 항목.
    case captionMedium
    /// 13 Regular — 섹션 라벨.
    case caption
    /// 12 Regular — 작은 메타 정보.
    case caption2

    /// 포인트 크기.
    var size: CGFloat {
        switch self {
        case .largeTitle: 32
        case .title: 26
        case .title2: 22
        case .title3: 18
        case .headline, .body: 17
        case .callout: 16
        case .button, .subheadlineMedium, .subheadline: 15
        case .footnote: 14
        case .captionEmphasized, .captionMedium, .caption: 13
        case .caption2: 12
        }
    }

    /// 굵기.
    var weight: LinkerFontWeight {
        switch self {
        case .largeTitle, .title3: .bold
        case .title, .headline, .callout, .button, .captionEmphasized: .semibold
        case .subheadlineMedium, .captionMedium: .medium
        case .title2, .body, .subheadline, .footnote, .caption, .caption2: .regular
        }
    }

    /// 지정 행간 (디자인 `lineHeight`). `nil` 이면 폰트 기본 행간.
    var lineHeight: CGFloat? {
        switch self {
        case .headline, .body: 22
        case .footnote: 20
        default: nil
        }
    }

    /// 이 스타일의 `Font`.
    var font: Font { .linker(size, weight: weight) }

    /// 시스템 폰트의 기본 행간 (`UIFont.lineHeight`). SF Pro 는 대략 글자 크기의 1.19 배.
    var defaultLineHeight: CGFloat {
        UIFont.systemFont(ofSize: size, weight: weight.uiFontWeight).lineHeight
    }
}

extension View {
    /// ``LinkerTextStyle`` 의 폰트와 행간을 적용한다.
    ///
    /// - Parameter style: 적용할 텍스트 스타일 토큰.
    /// - Returns: 폰트 · 행간이 적용된 뷰.
    func linkerFont(_ style: LinkerTextStyle) -> some View {
        // 지정 행간과 폰트 기본 행간의 차이만큼 lineSpacing 으로 보정.
        let spacing = style.lineHeight.map { max(0, $0 - style.defaultLineHeight) } ?? 0
        return font(style.font).lineSpacing(spacing)
    }
}
