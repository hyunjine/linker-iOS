import Foundation
import Supabase

/// 앱 아이콘 교체 업로드 (#588). Edge Function `upload-app-icon` 호출.
///
/// 함수가 PNG 를 검사한 뒤 저장소의 AppIcon 을 바꾸는 PR 을 `release` 에 만들고 바로 머지한다.
/// release push 로 Xcode Cloud 가 새 TestFlight 빌드를 만들고, 그 빌드부터 모든 사용자의 아이콘이 바뀐다.
struct AppIconRepository: Sendable {

    private static let functionName = "upload-app-icon"

    /// 함수가 GitHub API 를 여러 번 부르고 머지까지 기다려 일반 요청보다 오래 걸린다.
    private static let timeout: TimeInterval = 60

    /// 업로드 성공 결과.
    struct UploadResult: Decodable, Sendable, Equatable {
        /// 머지된 PR 번호.
        let pullRequestNumber: Int
        /// PR 웹 주소.
        let pullRequestUrl: String
    }

    /// 함수가 돌려준 실패. `message` 는 사용자에게 그대로 보여 줄 한국어 문장.
    struct UploadError: LocalizedError, Sendable, Equatable {
        /// HTTP 상태 코드.
        let status: Int
        /// 기계용 오류 코드 (`cooldown` · `has_alpha` 등). 본문을 못 읽으면 nil.
        let code: String?
        /// 사용자 안내 문장.
        let message: String

        var errorDescription: String? { message }
    }

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 1024×1024 불투명 PNG 를 올려 아이콘 교체 PR 을 만들고 머지한다. 인코딩은 호출부 몫 (``AppIconEncoder``).
    ///
    /// - Parameter png: ``AppIconEncoder/prepare(_:)`` 가 만든 PNG 바이트.
    /// - Returns: 머지된 PR 정보.
    /// - Throws: 함수가 4xx · 5xx 를 돌려주면 ``UploadError`` (서버 메시지 포함), 네트워크 오류는 그대로.
    func upload(png: Data) async throws -> UploadResult {
        do {
            return try await client.functions.invoke(
                Self.functionName,
                options: FunctionInvokeOptions(
                    headers: ["Content-Type": "image/png"],
                    body: png,
                    timeoutInterval: Self.timeout
                )
            )
        } catch let FunctionsError.httpError(code, data) {
            throw Self.uploadError(status: code, body: data)
        }
    }

    /// 함수 실패 본문 `{ "error": 코드, "message": 안내 }` → ``UploadError``. 본문을 못 읽으면 상태 코드로 안내한다.
    ///
    /// - Parameters:
    ///   - status: HTTP 상태 코드.
    ///   - body: 응답 본문.
    /// - Returns: 사용자에게 보여 줄 오류.
    static func uploadError(status: Int, body: Data) -> UploadError {
        struct Body: Decodable {
            let error: String?
            let message: String?
        }
        let decoded = try? JSONDecoder().decode(Body.self, from: body)
        // 우리 함수의 실패 본문은 항상 `error` 코드를 함께 준다. 코드가 없으면 게이트웨이 응답 (영문) 이라 쓰지 않는다.
        if let code = decoded?.error, let message = decoded?.message, !message.isEmpty {
            return UploadError(status: status, code: code, message: message)
        }
        let fallback = status == 404
            ? "아이콘 업로드 기능이 아직 서버에 준비되지 않았어요. 관리자에게 알려 주세요."
            : "업로드하지 못했어요. 잠시 뒤 다시 시도해 주세요. (오류 \(status))"
        return UploadError(status: status, code: nil, message: fallback)
    }
}
