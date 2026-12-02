import SwiftUI

/// 디데이 첫 조회 스켈레톤 (Kotlin `DdayLoadingScreen`, #329 · #398).
///
/// 조회 중 empty state 가 잠깐 보여 "설정 안 된 것" 처럼 오해되던 문제를 막으려고, 대부분 커플이 보게 될
/// ``DdayFilledContent`` 와 같은 배치로 그린다. 회색 배경 위 (사진 · 카운터) 는 ``LinkerColor/skeletonLabel``,
/// 흰 카드 안은 기본 ``LinkerColor/skeletonFill``.
struct DdayLoadingContent: View {
    /// milestone 줄 막대 폭 (이름, 날짜). 줄마다 달라야 텍스트처럼 보인다.
    private let rowWidths: [(CGFloat, CGFloat)] = [(96, 72), (120, 72), (84, 72), (108, 72)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in
                    SkeletonBox(.rect(cornerRadius: 12), color: LinkerColor.skeletonLabel)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            VStack(spacing: 14) {
                SkeletonBox(.rect(cornerRadius: 12), color: LinkerColor.skeletonLabel)
                    .frame(width: 132, height: 64)
                SkeletonBar(width: 136, height: 14, color: LinkerColor.skeletonLabel)
            }
            .padding(.top, 20)

            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    SkeletonBox(.rect(cornerRadius: 14)).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBar(width: 64, height: 11)
                        SkeletonBar(width: 120, height: 16)
                        SkeletonBar(width: 80, height: 12)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)

                SkeletonBox(.rect(cornerRadius: 9))
                    .frame(height: 32)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                ForEach(rowWidths.indices, id: \.self) { index in
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonBar(width: rowWidths[index].0, height: 14)
                            SkeletonBar(width: rowWidths[index].1, height: 12)
                        }
                        Spacer()
                        SkeletonBox(.rect(cornerRadius: 8)).frame(width: 52, height: 24)
                    }
                    .padding(.horizontal, 30)
                    .padding(.vertical, 10)
                }
            }
            .padding(.vertical, 16)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
            .padding(.horizontal, 16)
            .padding(.top, 20)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("불러오는 중")
    }
}
