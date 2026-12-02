import Foundation
import Supabase

/// 커플 채널 변경 콜백 묶음. Kotlin `CoupleRealtimeSubscription` 이식. 모두 메인 액터에서 불린다.
struct CoupleRealtimeHandlers: Sendable {
    /// `schedules` · `schedule_repeat_rules` 변경.
    var onSchedulesChanged: @MainActor @Sendable () -> Void = {}
    /// `couple_anniversaries` 변경.
    var onAnniversariesChanged: @MainActor @Sendable () -> Void = {}
    /// `couple_photos` 변경 (파트너가 올리거나 지운 사진).
    var onPhotosChanged: @MainActor @Sendable () -> Void = {}
    /// `couple_members` 변경 (파트너 join · 이탈).
    var onCoupleChanged: @MainActor @Sendable () -> Void = {}
    /// `users` 변경 (파트너 프로필 · 색).
    var onPartnerProfileChanged: @MainActor @Sendable () -> Void = {}
}

/// 커플 스코프 postgres_changes 구독 (supabase-swift Realtime v2). Kotlin `CoupleRealtime.kt` 이식.
///
/// 구독 대상:
/// - `schedules` · `couple_anniversaries` · `couple_members` — 내 couple 필터 (RLS 도 걸리지만 명시)
/// - `schedule_repeat_rules` · `users` — couple_id 컬럼이 없어 서버 필터 없이 RLS 에 맡긴다
/// - `couple_photos` — **별도 채널**. publication 에 아직 없는 테이블 (마이그레이션 미적용) 이 끼면 채널 subscribe 가
///   통째로 실패해 일정 동기화까지 죽으므로 실패를 분리한다.
///
/// 소켓은 포그라운드 동안만 의미가 있다. 백그라운드에서 놓친 변경은 화면 모델이 재진입 때 다시 조회해 메운다.
enum CoupleRealtime {

    /// 커플 채널을 열고 콜백을 연결한다. 반환된 Task 를 cancel 하면 채널을 제거한다.
    ///
    /// 준비 중 실패 (couple_id 조회 실패 · subscribe 실패) 는 로그만 남기고 포기한다 (#422) — 다음 재진입 때 다시 시도.
    ///
    /// - Parameters:
    ///   - client: Supabase 클라이언트.
    ///   - handlers: 테이블별 콜백.
    /// - Returns: 구독 Task.
    static func subscribe(
        client: SupabaseClient = SupabaseProvider.client,
        handlers: CoupleRealtimeHandlers
    ) -> Task<Void, Never> {
        Task { await listen(client: client, handlers: handlers) }
    }

    /// 커플 채널을 열고 호출 Task 가 cancel 될 때까지 유지한다. 준비 · 구독에 실패하면 바로 돌아온다.
    ///
    /// - Parameters:
    ///   - client: Supabase 클라이언트.
    ///   - handlers: 테이블별 콜백.
    static func listen(
        client: SupabaseClient = SupabaseProvider.client,
        handlers: CoupleRealtimeHandlers
    ) async {
        let coupleID: UUID
        do {
            guard let id = try await SchedulesRepository(client: client).myCoupleID() else {
                print("[Realtime] couple 없음 — 구독 스킵")
                return
            }
            coupleID = id
        } catch {
            print("[Realtime] couple 조회 실패 — 다음 재진입 때 재시도: \(error)")
            return
        }
        guard !Task.isCancelled else { return }
        await run(client: client, coupleID: coupleID, handlers: handlers)
    }

    /// 채널을 열어 cancel 될 때까지 유지한다.
    private static func run(client: SupabaseClient, coupleID: UUID, handlers: CoupleRealtimeHandlers) async {
        let idValue = coupleID.uuidString.lowercased()
        let channel = client.channel("couple:\(idValue)")
        let photoChannel = client.channel("couple-photos:\(idValue)")

        // 스트림은 subscribe 전에 등록해야 바인딩이 서버에 함께 올라간다.
        let streams: [(String, AsyncStream<AnyAction>, @MainActor @Sendable () -> Void)] = [
            ("schedules", channel.postgresChange(AnyAction.self, table: "schedules", filter: .eq("couple_id", value: idValue)),
             handlers.onSchedulesChanged),
            ("schedule_repeat_rules", channel.postgresChange(AnyAction.self, table: "schedule_repeat_rules"),
             handlers.onSchedulesChanged),
            ("couple_anniversaries", channel.postgresChange(AnyAction.self, table: "couple_anniversaries", filter: .eq("couple_id", value: idValue)),
             handlers.onAnniversariesChanged),
            ("couple_members", channel.postgresChange(AnyAction.self, table: "couple_members", filter: .eq("couple_id", value: idValue)),
             handlers.onCoupleChanged),
            ("users", channel.postgresChange(AnyAction.self, table: "users"),
             handlers.onPartnerProfileChanged),
        ]
        let photoStream = photoChannel.postgresChange(AnyAction.self, table: "couple_photos", filter: .eq("couple_id", value: idValue))

        await withTaskGroup(of: Void.self) { group in
            for (table, stream, handler) in streams {
                group.addTask {
                    for await _ in stream {
                        print("[Realtime] \(table) change")
                        await handler()
                    }
                }
            }
            group.addTask {
                for await _ in photoStream {
                    print("[Realtime] couple_photos change")
                    await handlers.onPhotosChanged()
                }
            }

            do {
                try await channel.subscribeWithError()
                print("[Realtime] couple:\(idValue) 채널 subscribe 완료")
            } catch {
                print("[Realtime] 구독 실패 — 다음 재진입 때 재시도: \(error)")
                group.cancelAll()
                return
            }
            do {
                try await photoChannel.subscribeWithError()
                print("[Realtime] couple-photos:\(idValue) 채널 subscribe 완료")
            } catch {
                print("[Realtime] couple_photos 구독 실패 (마이그레이션 미적용?): \(error)")
            }

            // cancel 될 때까지 유지. 취소되면 sleep 이 바로 끝나고 스트림 소비 Task 들도 함께 취소된다.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
            }
            group.cancelAll()
        }

        print("[Realtime] couple:\(idValue) 채널 unsubscribe")
        // 호출 Task 는 이미 취소 상태라 제거는 분리된 Task 에서 끝까지 수행한다.
        Task.detached {
            await client.removeChannel(channel)
            await client.removeChannel(photoChannel)
        }
    }
}
