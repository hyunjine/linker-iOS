import SwiftUI

/// 릴리즈 노트 마크다운 블록 하나.
enum ReleaseMarkdownBlock: Hashable, Sendable {
    /// `#` ~ `######` 제목.
    case heading(level: Int, text: String)
    /// 순서 없는 목록 항목 (`-` · `*` · `+`). `indent` 는 들여쓰기 단계.
    case bullet(indent: Int, text: String)
    /// 순서 있는 목록 항목 (`1.`).
    case ordered(indent: Int, number: String, text: String)
    /// 인용 (`>`).
    case quote(String)
    /// 코드 블록 (```).
    case code(String)
    /// 가로줄 (`---`).
    case rule
    /// 문단 (연속된 줄을 공백으로 잇는다).
    case paragraph(String)
}

/// GitHub 릴리즈 본문을 블록 단위로 나눈다. Compose 쪽 `multiplatform-markdown-renderer` 가 그리던 범위
/// (제목 · 목록 · 인용 · 코드 · 가로줄 · 문단) 만 다루고, 굵게 · 인라인 코드 · 링크 같은 인라인 서식은
/// ``ReleaseMarkdownView`` 가 `AttributedString(markdown:)` 으로 처리한다.
enum ReleaseMarkdownParser {

    /// - Parameter markdown: 마크다운 원문.
    /// - Returns: 블록 목록.
    static func parse(_ markdown: String) -> [ReleaseMarkdownBlock] {
        var blocks: [ReleaseMarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph.removeAll()
            }
        }

        for rawLine in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flushParagraph()
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(rawLine)
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            let indent = rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count / 2
            if let m = trimmed.wholeMatch(of: /(#{1,6})\s+(.*)/) {
                flushParagraph()
                blocks.append(.heading(level: m.1.count, text: String(m.2)))
            } else if trimmed.wholeMatch(of: /(-{3,}|\*{3,}|_{3,})/) != nil {
                flushParagraph()
                blocks.append(.rule)
            } else if let m = trimmed.wholeMatch(of: /[-*+]\s+(.*)/) {
                flushParagraph()
                blocks.append(.bullet(indent: indent, text: String(m.1)))
            } else if let m = trimmed.wholeMatch(of: /(\d+)[.)]\s+(.*)/) {
                flushParagraph()
                blocks.append(.ordered(indent: indent, number: String(m.1), text: String(m.2)))
            } else if let m = trimmed.wholeMatch(of: />\s?(.*)/) {
                flushParagraph()
                blocks.append(.quote(String(m.1)))
            } else {
                paragraph.append(trimmed)
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flushParagraph()
        return blocks
    }
}

/// 릴리즈 노트 본문 렌더러 (Kotlin `MarkdownReleaseBody`). 사용자 섹션만 받아 블록별로 그린다.
/// 글자 크기는 Compose `markdownTypography` 설정 (h1 20 · h2 18 · h3 15 · 본문 14 · 코드 13) 을 따른다.
struct ReleaseMarkdownView: View {
    /// 그릴 블록.
    let blocks: [ReleaseMarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.top, index > 0 && block.isHeading ? 8 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(LinkerColor.primaryBlue)
    }

    @ViewBuilder
    private func blockView(_ block: ReleaseMarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            inline(text)
                .font(headingFont(level))
                .foregroundStyle(LinkerColor.textPrimary)
        case let .bullet(indent, text):
            listItem(marker: "•", indent: indent, text: text)
        case let .ordered(indent, number, text):
            listItem(marker: "\(number).", indent: indent, text: text)
        case let .quote(text):
            HStack(spacing: 8) {
                Capsule().fill(LinkerColor.separator).frame(width: 3)
                inline(text)
                    .font(.pretendard(14))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .code(text):
            Text(text)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(LinkerColor.textPrimary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinkerColor.surfaceGray, in: .rect(cornerRadius: 8))
        case .rule:
            Rectangle()
                .fill(LinkerColor.textSecondary.opacity(0.3))
                .frame(height: 1)
                .padding(.vertical, 4)
        case let .paragraph(text):
            inline(text)
                .font(.pretendard(14))
                .foregroundStyle(LinkerColor.textPrimary)
        }
    }

    private func listItem(marker: String, indent: Int, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(marker)
            inline(text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.pretendard(14))
        .foregroundStyle(LinkerColor.textPrimary)
        .padding(.leading, CGFloat(indent) * 16)
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .pretendard(20, weight: .bold)
        case 2: .pretendard(18, weight: .semibold)
        case 3: .pretendard(15, weight: .semibold)
        case 4: .pretendard(14, weight: .semibold)
        case 5: .pretendard(13, weight: .semibold)
        default: .pretendard(12, weight: .semibold)
        }
    }

    /// 인라인 서식 (굵게 · 기울임 · 인라인 코드 · 링크) 을 적용한 텍스트. 파싱 실패면 원문 그대로.
    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return Text(attributed)
        }
        return Text(text)
    }
}

private extension ReleaseMarkdownBlock {
    var isHeading: Bool {
        if case .heading = self { true } else { false }
    }
}

#Preview {
    ScrollView {
        ReleaseMarkdownView(blocks: ReleaseMarkdownParser.parse("""
        # 제목 1
        ## 신규 기능
        - **사진첩** — 커플 사진을 [날짜](https://example.com)에 붙여요.
          - 하위 항목 `code`
        1. 첫째
        > 인용문
        ---
        문단 첫 줄
        이어지는 줄
        """))
        .padding(16)
    }
}
