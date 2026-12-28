import Foundation
import Supabase

/// `public.couple_photos` + private `couple-photos` 버킷. Kotlin `CouplePhotosRepository.kt` 이식.
///
/// 사진은 날짜 (`taken_on`) 에 속하고, 같은 커플만 볼 수 있으며, 올린 사람만 지울 수 있다
/// (RLS 가 강제 — 클라이언트는 UI 만 가린다).
///
/// 파일 경로 규칙 (버킷 정책이 첫 세그먼트를 `couple_id::text` 와 비교하므로 반드시 지킨다):
///  - 원본:   `{coupleId}/{photoId}.jpg`
///  - 썸네일: `{coupleId}/{photoId}_thumb.jpg`
///
/// Postgres `uuid::text` 는 소문자라 경로의 id 도 **소문자** 로 만든다 (`UUID.uuidString` 은 대문자).
///
/// 버킷이 private 이라 public URL 이 없다. 읽을 때마다 ``signedURLs(paths:)`` 로 발급받고, 발급 URL 은 매번 토큰이
/// 달라지므로 이미지 캐시 키는 URL 이 아니라 Storage 경로로 고정한다 (`Features/Photos/PhotoImageCache`).
struct CouplePhotosRepository: Sendable {

    /// 사진 버킷 id. 마이그레이션 `20261103054434__couple_photos.sql` 과 같아야 한다.
    static let bucket = "couple-photos"

    /// 버킷 `file_size_limit` 과 같은 파일당 상한 (byte).
    static let maxFileBytes = 5 * 1024 * 1024

    /// signed URL 유효 기간 (초). 그리드를 한참 띄워 둬도 만료되지 않을 만큼 넉넉하게 1시간.
    static let signedURLTTL = 3600

    /// 업로드 전 검증 실패.
    enum UploadError: LocalizedError {
        /// 커플에 속하지 않은 상태.
        case noCouple
        /// 로그인 세션이 없음.
        case notSignedIn
        /// 인코딩 결과가 버킷 상한을 넘음.
        case tooLarge(bytes: Int)

        var errorDescription: String? {
            switch self {
            case .noCouple: "커플에 속하지 않은 상태에서 사진 업로드 시도"
            case .notSignedIn: "로그인되지 않은 상태에서 사진 업로드 시도"
            case let .tooLarge(bytes):
                "사진이 너무 큽니다 (\(bytes / 1024)KB · 상한 \(CouplePhotosRepository.maxFileBytes / 1024)KB)"
            }
        }
    }

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저 id. 세션이 없으면 nil.
    var currentUserID: UUID? { client.auth.currentUser?.id }

    /// 내 커플 id. 캐시하지 않는다 — 커플 이동 · 파트너 참여가 즉시 반영돼야 한다. ``CouplesRepository/myCoupleID()`` 위임.
    ///
    /// - Returns: 커플 id. 세션이 없거나 커플이 없으면 nil.
    func myCoupleID() async throws -> UUID? {
        try await CouplesRepository(client: client).myCoupleID()
    }

    /// 내 커플의 전체 사진 (최신 날짜 먼저, 같은 날짜면 나중에 올린 것 먼저). 커플이 없으면 빈 배열.
    ///
    /// - Returns: 사진 row 목록.
    func list() async throws -> [CouplePhoto] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("couple_photos")
            .select()
            .eq("couple_id", value: coupleID)
            .order("taken_on", ascending: false)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// 사진 한 개. 전체 보기 화면이 id 로 진입할 때 쓴다.
    ///
    /// - Parameter id: 사진 id.
    /// - Returns: row. 없거나 RLS 로 안 보이면 nil.
    func find(id: UUID) async throws -> CouplePhoto? {
        let rows: [CouplePhoto] = try await client.from("couple_photos")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// 사진 업로드. 이미 규격대로 인코딩된 원본 · 썸네일 JPEG 를 올린 뒤 메타 row 를 넣는다.
    ///
    /// 순서가 "파일 먼저, row 나중" 인 이유: row 를 먼저 넣으면 업로드가 실패했을 때 파일 없는 row 가 그리드에
    /// 깨진 칸으로 남는다. 반대로 row insert 가 실패하면 올린 파일을 best-effort 로 되지운다 (orphan 과금 방지).
    ///
    /// - Parameters:
    ///   - original: 원본 JPEG (긴 변 2048px · 품질 85).
    ///   - thumbnail: 썸네일 JPEG (긴 변 400px · 품질 85).
    ///   - takenOn: 사진을 붙일 날짜 (`yyyy-MM-dd`).
    ///   - takenAt: EXIF 촬영 시각 (#613). 없던 사진 (날짜를 직접 고른 사진) 은 nil.
    ///   - coordinate: EXIF 촬영 위치 (#613). 없으면 nil.
    /// - Returns: 생성된 사진 id.
    /// - Throws: ``UploadError`` (커플 미연결 · 세션 없음 · 5MB 초과) 또는 Storage · Postgrest 오류.
    func upload(
        original: Data,
        thumbnail: Data,
        takenOn: String,
        takenAt: PhotoTakenAt?,
        coordinate: PhotoCoordinate?
    ) async throws -> UUID {
        guard let coupleID = try await myCoupleID() else { throw UploadError.noCouple }
        guard let uid = currentUserID else { throw UploadError.notSignedIn }
        if original.count > Self.maxFileBytes { throw UploadError.tooLarge(bytes: original.count) }

        // couple_photos.id 는 서버 default 가 있지만 Storage 경로에 들어가야 해서 클라이언트가 먼저 만든다.
        let photoID = UUID()
        let couple = coupleID.uuidString.lowercased()
        let photo = photoID.uuidString.lowercased()
        let storagePath = "\(couple)/\(photo).jpg"
        let thumbPath = "\(couple)/\(photo)_thumb.jpg"
        let bucket = client.storage.from(Self.bucket)
        let options = FileOptions(contentType: "image/jpeg", upsert: false)

        try await bucket.upload(storagePath, data: original, options: options)
        do {
            try await bucket.upload(thumbPath, data: thumbnail, options: options)
        } catch {
            _ = try? await bucket.remove(paths: [storagePath])
            throw error
        }

        do {
            try await client.from("couple_photos")
                .insert(InsertPayload(
                    id: photo,
                    coupleID: couple,
                    uploadedBy: uid.uuidString.lowercased(),
                    takenOn: takenOn,
                    storagePath: storagePath,
                    thumbPath: thumbPath,
                    latitude: coordinate?.latitude,
                    longitude: coordinate?.longitude,
                    takenAt: takenAt?.date.ISO8601Format(),
                    takenAtOffsetMinutes: takenAt?.utcOffsetMinutes
                ))
                .execute()
        } catch {
            // row 가 없으면 영원히 참조되지 않는 파일 → 과금만 되는 orphan. 지우고 실패를 올린다.
            _ = try? await bucket.remove(paths: [storagePath, thumbPath])
            throw error
        }
        return photoID
    }

    /// 사진 삭제. DB row 와 Storage 파일 2개 (원본 · 썸네일) 를 모두 지운다.
    /// row 를 먼저 지우면 (RLS 로 올린 사람만 통과) 그 뒤 파일 삭제가 실패해도 화면에선 바로 사라진다.
    ///
    /// - Parameter photo: 지울 사진 row.
    func delete(_ photo: CouplePhoto) async throws {
        try await client.from("couple_photos")
            .delete()
            .eq("id", value: photo.id)
            .execute()
        _ = try await client.storage.from(Self.bucket)
            .remove(paths: [photo.storagePath, photo.thumbPath])
    }

    /// private 버킷 경로들에 대한 signed URL 을 한 번의 요청으로 발급한다.
    ///
    /// - Parameter paths: Storage 경로들.
    /// - Returns: `경로 → signed URL`. 발급에 실패한 경로는 빠진다.
    func signedURLs(paths: [String]) async throws -> [String: URL] {
        let unique = Array(Set(paths))
        guard !unique.isEmpty else { return [:] }
        let results = try await client.storage.from(Self.bucket)
            .createSignedURLs(paths: unique, expiresIn: Self.signedURLTTL)
        var map: [String: URL] = [:]
        for result in results {
            if case let .success(path, url) = result { map[path] = url }
        }
        return map
    }

    /// 내 커플의 `couple_photos` 변경 (파트너가 올리거나 지운 사진) 을 구독한다. 호출한 Task 가 취소될 때까지
    /// 돌고, 끝나면 채널을 정리한다.
    ///
    /// Kotlin `CoupleRealtime` 처럼 사진은 **별도 채널** 로 연다 — 구독이 실패해도 다른 실시간 동기화에 영향이 없다.
    /// 구독 준비 실패는 로그만 남기고 조용히 끝낸다 (화면은 진입 · 업로드 · 포그라운드 복귀 때 다시 불러온다).
    ///
    /// 구독마다 **고유한 topic** 으로 채널을 연다 (#540). supabase-swift 는 같은 topic 의 채널이 아직 등록돼 있으면
    /// 새로 만들지 않고 그 채널을 돌려준다. 화면을 나갔다 바로 돌아오면 이전 구독의 채널 제거 (`phx_leave` →
    /// `phx_close` 대기) 가 끝나기 전에 새 구독이 같은 채널을 받아, 콜백 등록이 무시되거나 (`subscribed` 상태)
    /// subscribe 가 거절되고 (`removed`), 이어서 이전 구독이 그 채널을 지워 버려 이후 변경을 하나도 못 받았다.
    /// 이전 구독과 채널을 공유하지 않으면 이 경합이 사라진다.
    ///
    /// 소켓이 끊겼다가 다시 붙으면 (백그라운드 복귀 · 네트워크 전환) 그 사이 변경은 재전송되지 않으므로, 재구독을 감지하면
    /// `onChange` 를 한 번 불러 다시 조회하게 한다.
    ///
    /// - Parameter onChange: 변경 이벤트 · 재구독마다 호출. 호출 쪽은 목록을 다시 불러오면 된다 (어떤 row 가
    ///   바뀌었는지는 넘기지 않는다 — DELETE payload 는 RLS 때문에 pk 만 실린다).
    func observeChanges(onChange: @escaping @MainActor () -> Void) async {
        guard let coupleID = try? await myCoupleID(), !Task.isCancelled else { return }
        let couple = coupleID.uuidString.lowercased()
        let channel = client.channel("photo-album:\(couple):\(UUID().uuidString.lowercased())")
        let changes = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "couple_photos",
            filter: .eq("couple_id", value: couple)
        )
        let statuses = channel.statusChange
        let client = client
        defer {
            // 호출 Task 는 대개 이미 취소 상태라 (화면 이탈) 제거는 분리된 Task 에서 끝까지 수행한다.
            Task.detached { await client.removeChannel(channel) }
        }
        do {
            try await channel.subscribeWithError()
        } catch {
            print("[Photo] couple_photos 구독 실패: \(error)")
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in changes {
                    await onChange()
                }
            }
            group.addTask {
                var tracker = RealtimeRejoinTracker()
                for await status in statuses where tracker.observe(subscribed: status == .subscribed) {
                    print("[Photo] couple_photos 재구독 — 끊긴 동안의 변경을 다시 조회")
                    await onChange()
                }
            }
            // 호출 Task 가 취소되면 두 스트림 모두 끝난다. 어느 한쪽이 먼저 끝나도 구독을 정리한다.
            await group.next()
            group.cancelAll()
        }
    }
}

/// INSERT payload. `created_at` 은 서버 DEFAULT. id 들은 Storage 경로와 같은 소문자 문자열로 보낸다.
/// 위치 · 촬영 시각 (#613) 은 nil 이면 키 자체를 보내지 않아 DB 에 null 로 남는다.
private struct InsertPayload: Encodable, Sendable {
    let id: String
    let coupleID: String
    let uploadedBy: String
    let takenOn: String
    let storagePath: String
    let thumbPath: String
    let latitude: Double?
    let longitude: Double?
    let takenAt: String?
    let takenAtOffsetMinutes: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case uploadedBy = "uploaded_by"
        case takenOn = "taken_on"
        case storagePath = "storage_path"
        case thumbPath = "thumb_path"
        case latitude
        case longitude
        case takenAt = "taken_at"
        case takenAtOffsetMinutes = "taken_at_offset_minutes"
    }
}
