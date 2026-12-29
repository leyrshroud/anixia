import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public actor AnixClient {
    public static let defaultBaseURL = URL(string: AppSettings.defaultAPIBaseURL)!
    public static let defaultUserAgent = "AnixartApp/10.0-26090418 (Android 14; SDK 34; arm64-v8a; OnePlus NE2210; ru)"

    private let transport: HTTPTransport
    private let userAgent: String
    private var baseURL: URL
    private var token: String?
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(
        baseURL: URL = AnixClient.defaultBaseURL,
        token: String? = nil,
        userAgent: String = AnixClient.defaultUserAgent,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.baseURL = baseURL
        self.token = token
        self.userAgent = userAgent
        self.transport = transport
    }

    public var currentBaseURL: URL { baseURL }
    public var currentToken: String? { token }

    public func setToken(_ token: String?) {
        self.token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        if self.token?.isEmpty == true {
            self.token = nil
        }
    }

    public func setBaseURL(_ url: URL) {
        self.baseURL = url
    }

    // MARK: - Core Request

    private func formEncode(_ params: [String: String?]) -> Data? {
        var components = URLComponents()
        components.queryItems = params.compactMap { key, value in
            guard let value else { return nil }
            return URLQueryItem(name: key, value: value)
        }
        let encoded = components.percentEncodedQuery?.replacingOccurrences(of: "%20", with: "+") ?? ""
        return encoded.data(using: .utf8)
    }

    public func sendRequest<T: Decodable>(
        path: String,
        method: String = "GET",
        query: [String: String?] = [:],
        apiVersion: Int? = nil,
        includeToken: Bool = true,
        requireAuth: Bool = false,
        jsonBody: Data? = nil,
        formBody: [String: String?]? = nil,
        rawBody: Data? = nil,
        rawContentType: String? = nil,
        extraHeaders: [String: String] = [:],
        acceptedCodes: Set<Int> = [0]
    ) async throws -> T {
        if requireAuth && token == nil {
            throw AnixError.unauthorized
        }

        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(url: baseURL.appendingPathComponent(normalizedPath), resolvingAgainstBaseURL: false) else {
            throw AnixError.invalidURL("\(baseURL.absoluteString)\(normalizedPath)")
        }

        var items: [URLQueryItem] = []
        for (key, value) in query {
            guard let value else { continue }
            items.append(URLQueryItem(name: key, value: value))
        }
        if includeToken, let token {
            items.append(URLQueryItem(name: "token", value: token))
        }
        if !items.isEmpty {
            components.queryItems = items
        }

        guard let url = components.url else {
            throw AnixError.invalidURL(components.string ?? normalizedPath)
        }

        var headers: [String: String] = [
            "User-Agent": userAgent,
            "Accept": "application/json",
        ]
        if let apiVersion {
            headers["API-Version"] = "v\(apiVersion)"
        }
        var body: Data?
        if let jsonBody {
            headers["Content-Type"] = "application/json"
            body = jsonBody
        } else if let formBody {
            headers["Content-Type"] = "application/x-www-form-urlencoded"
            body = formEncode(formBody)
        } else if let rawBody {
            if let rawContentType {
                headers["Content-Type"] = rawContentType
            }
            body = rawBody
        }
        for (k, v) in extraHeaders {
            headers[k] = v
        }

        let response = try await transport.send(HTTPRequest(
            url: url,
            method: method,
            headers: headers,
            body: body
        ))

        let trimmed = String(data: response.body, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            throw AnixError.httpError(statusCode: response.statusCode, message: "Пустой ответ сервера")
        }
        guard (200...299).contains(response.statusCode) else {
            throw AnixError.httpError(statusCode: response.statusCode, message: String(trimmed.prefix(200)))
        }

        if let codeProbe = try? decoder.decode(APIResponse.self, from: response.body),
           !acceptedCodes.contains(codeProbe.code) {
            let msg = AnixError.message(forCode: codeProbe.code, path: normalizedPath)
            throw AnixError.apiError(code: codeProbe.code, path: normalizedPath, message: msg)
        }

        do {
            return try decoder.decode(T.self, from: response.body)
        } catch {
            throw AnixError.decodingError("\(normalizedPath): \(error.localizedDescription)")
        }
    }

    // MARK: - Auth

    public func signIn(login: String, password: String) async throws -> SignInResponse {
        let res: SignInResponse = try await sendRequest(
            path: "/auth/signIn",
            method: "POST",
            includeToken: false,
            formBody: ["login": login, "password": password]
        )
        self.token = res.profileToken.token
        return res
    }

    public func signUp(login: String, email: String, password: String) async throws -> SignUpResponse {
        try await sendRequest(
            path: "/auth/signUp",
            method: "POST",
            includeToken: false,
            formBody: ["login": login, "email": email, "password": password],
            extraHeaders: ["X-Long-Code": "1"]
        )
    }

    public func verifySignUp(
        login: String,
        email: String,
        password: String,
        hash: String,
        code: String
    ) async throws -> VerifyResponse {
        let res: VerifyResponse = try await sendRequest(
            path: "/auth/verify",
            method: "POST",
            includeToken: false,
            formBody: [
                "login": login,
                "email": email,
                "password": password,
                "hash": hash,
                "code": code,
            ]
        )
        self.token = res.profileToken.token
        return res
    }

    public func resendSignUpCode(
        login: String,
        email: String,
        password: String,
        hash: String
    ) async throws -> APIResponse {
        try await sendRequest(
            path: "/auth/resend",
            method: "POST",
            includeToken: false,
            formBody: [
                "login": login,
                "email": email,
                "password": password,
                "hash": hash,
            ],
            extraHeaders: ["X-Long-Code": "1"]
        )
    }

    public func restorePassword(data: String) async throws -> RestoreResponse {
        try await sendRequest(
            path: "/auth/restore",
            method: "POST",
            includeToken: false,
            formBody: ["data": data],
            extraHeaders: ["X-Long-Code": "1"]
        )
    }

    public func verifyRestore(
        data: String,
        password: String,
        hash: String,
        code: String
    ) async throws -> VerifyResponse {
        let res: VerifyResponse = try await sendRequest(
            path: "/auth/restore/verify",
            method: "POST",
            includeToken: false,
            formBody: [
                "data": data,
                "password": password,
                "hash": hash,
                "code": code,
            ]
        )
        self.token = res.profileToken.token
        return res
    }

    // MARK: - Discover & Schedule

    public func discoverHub(
        recommendationsPreviousPage: Int = -1,
        collectionsPreviousPage: Int = -1
    ) async throws -> DiscoverHubResponse {
        try await sendRequest(
            path: "/discover/hub",
            method: "GET",
            query: [
                "recommendations_previous_page": String(recommendationsPreviousPage),
                "collections_previous_page": String(collectionsPreviousPage),
            ]
        )
    }

    public func discoverRecommendations(page: Int = 0) async throws -> PageableResponse<Release> {
        let previousPage = page == 0 ? 0 : page - 1
        return try await sendRequest(
            path: "/discover/recommendations/\(page)",
            method: "POST",
            query: ["previous_page": String(previousPage)]
        )
    }

    public func discoverWatching(page: Int = 0) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/discover/watching/\(page)",
            method: "POST"
        )
    }

    /// Every release of a franchise (`Release.related.id`), 25 per page, in chronological order.
    public func relatedReleases(relatedId: Int, page: Int = 0) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/related/\(relatedId)/\(page)",
            method: "GET"
        )
    }

    public func discoverDiscussing() async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/discover/discussing",
            method: "POST"
        )
    }

    public func discoverInteresting() async throws -> PageableResponse<InterestingItem> {
        try await sendRequest(
            path: "/discover/interesting",
            method: "POST"
        )
    }

    // MARK: - Config

    /// Anixart 11.1 version code; the `config/*` endpoints expect it.
    public static let configVersionCode = "26122006"

    public func configToggles() async throws -> ConfigTogglesResponse {
        try await sendRequest(
            path: "/config/toggles",
            method: "GET",
            query: [
                "version_code": Self.configVersionCode,
                "is_beta": "false",
                "is_api_alt": "false",
            ]
        )
    }

    /// API addresses and the «use mirrors in this network» advice.
    public func configUrls() async throws -> ConfigUrlsResponse {
        try await sendRequest(
            path: "/config/urls",
            method: "GET",
            query: [
                "version_code": Self.configVersionCode,
                "is_beta": "false",
            ]
        )
    }

    public func configBulletins() async throws -> ConfigBulletinsResponse {
        try await sendRequest(
            path: "/config/bulletins",
            method: "GET",
            query: [
                "version_code": Self.configVersionCode,
                "is_beta": "false",
            ]
        )
    }

    public func schedule() async throws -> ScheduleResponse {
        try await sendRequest(
            path: "/schedule",
            method: "GET",
            includeToken: false
        )
    }

    // MARK: - Catalog & Search

    public func filterReleases(
        _ filter: FilterRequest,
        page: Int = 0,
        extendedMode: Bool = false
    ) async throws -> PageableResponse<Release> {
        let data = try encoder.encode(filter)
        return try await sendRequest(
            path: "/filter/\(page)",
            method: "POST",
            query: extendedMode ? ["extended_mode": "true"] : [:],
            jsonBody: data
        )
    }

    public func searchReleases(
        query: String,
        page: Int = 0,
        searchBy: Int? = nil
    ) async throws -> ReleaseSearchResponse {
        struct SearchBody: Encodable {
            let query: String
            let searchBy: Int?
        }
        let body = try encoder.encode(SearchBody(query: query, searchBy: searchBy))
        return try await sendRequest(
            path: "/search/releases/\(page)",
            method: "POST",
            apiVersion: 2,
            jsonBody: body
        )
    }

    // MARK: - Release

    public func release(
        id: Int,
        extendedMode: Bool = true,
        details: Bool = true
    ) async throws -> Release {
        let res: ReleaseResponse = try await sendRequest(
            path: "/release/\(id)",
            method: "GET",
            query: [
                "extended_mode": extendedMode ? "true" : "false",
                "details": details ? "true" : "false",
            ]
        )
        guard let release = res.release else {
            throw AnixError.decodingError("Сервер не вернул данные релиза #\(id)")
        }
        return release
    }

    public func randomRelease(extendedMode: Bool = true) async throws -> Release {
        let res: ReleaseResponse = try await sendRequest(
            path: "/release/random",
            method: "GET",
            query: ["extended_mode": extendedMode ? "true" : "false"]
        )
        guard let release = res.release else {
            throw AnixError.decodingError("Не удалось получить случайный релиз")
        }
        return release
    }

    public func randomFavoriteRelease(extendedMode: Bool = true) async throws -> Release {
        let res: ReleaseResponse = try await sendRequest(
            path: "/release/random/favorite",
            method: "GET",
            query: ["extended_mode": extendedMode ? "true" : "false"],
            requireAuth: true
        )
        guard let release = res.release else {
            throw AnixError.decodingError("Не удалось получить случайный релиз из избранного")
        }
        return release
    }

    public func randomProfileListRelease(
        profileId: Int,
        status: BookmarkType,
        extendedMode: Bool = true
    ) async throws -> Release {
        let res: ReleaseResponse = try await sendRequest(
            path: "/release/random/profile/list/\(profileId)/\(status.rawValue)",
            method: "GET",
            query: ["extended_mode": extendedMode ? "true" : "false"],
            requireAuth: true
        )
        guard let release = res.release else {
            throw AnixError.decodingError("Не удалось получить случайный релиз из списка")
        }
        return release
    }

    public func releaseVideos(releaseId: Int) async throws -> ReleaseVideosResponse {
        try await sendRequest(
            path: "/video/release/\(releaseId)",
            method: "GET"
        )
    }

    /// Licensed services showing the title, in the server's order.
    public func streamingPlatforms(releaseId: Int) async throws -> [StreamingPlatform] {
        let page: PageableResponse<StreamingPlatform> = try await sendRequest(
            path: "/release/streaming/platform/\(releaseId)",
            method: "GET",
            includeToken: false
        )
        return page.content.filter { !$0.name.isEmpty && $0.link != nil }
    }

    public func voteRelease(id: Int, vote: Int) async throws {
        let clamped = min(max(vote, 1), 5)
        let _: APIResponse = try await sendRequest(
            path: "/release/vote/add/\(id)/\(clamped)",
            method: "GET",
            requireAuth: true
        )
    }

    public func deleteReleaseVote(id: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/release/vote/delete/\(id)",
            method: "GET",
            requireAuth: true
        )
    }

    // MARK: - Episodes

    public func voiceovers(releaseId: Int) async throws -> [Voiceover] {
        let res: VoiceoversResponse = try await sendRequest(
            path: "/episode/\(releaseId)",
            method: "GET"
        )
        return res.types
    }

    public func sources(releaseId: Int, voiceoverId: Int) async throws -> [EpisodeSource] {
        let res: SourcesResponse = try await sendRequest(
            path: "/episode/\(releaseId)/\(voiceoverId)",
            method: "GET",
            includeToken: false
        )
        return res.sources
    }

    public func episodes(
        releaseId: Int,
        voiceoverId: Int,
        sourceId: Int,
        sort: Int? = nil
    ) async throws -> [Episode] {
        let res: EpisodesResponse = try await sendRequest(
            path: "/episode/\(releaseId)/\(voiceoverId)/\(sourceId)",
            method: "GET",
            query: sort.map { ["sort": String($0)] } ?? [:]
        )
        return res.episodes
    }

    /// Preview frames for the seek bar, `nil` when the episode has none.
    public func storyboard(releaseId: Int, sourceId: Int, position: Int) async throws -> Storyboard? {
        let res: StoryboardResponse = try await sendRequest(
            path: "/episode/storyboard/\(releaseId)/\(sourceId)/\(position)",
            method: "GET",
            includeToken: false
        )
        return res.storyboard
    }

    public func markEpisodeWatched(releaseId: Int, sourceId: Int, position: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/episode/watch/\(releaseId)/\(sourceId)/\(position)",
            method: "POST",
            requireAuth: true
        )
    }

    public func markEpisodeUnwatched(releaseId: Int, sourceId: Int, position: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/episode/unwatch/\(releaseId)/\(sourceId)/\(position)",
            method: "POST",
            requireAuth: true
        )
    }

    // MARK: - Bookmarks, Favorites, History & Profile

    public func bookmarkList(
        status: BookmarkType,
        page: Int = 0,
        sort: BookmarkSortType = .newToOldAddTime,
        filterAnnounce: Int = 0
    ) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/profile/list/all/\(status.rawValue)/\(page)",
            method: "GET",
            query: [
                "sort": String(sort.rawValue),
                "filter_announce": String(filterAnnounce),
            ],
            requireAuth: true
        )
    }

    /// Any profile's list («Все списки» in the profile): `/profile/list/all/{profileId}/{status}/{page}`.
    /// The server answers with an empty page when the owner hides statistics from the viewer.
    public func profileBookmarkList(
        profileId: Int,
        status: BookmarkType,
        page: Int = 0,
        sort: BookmarkSortType = .newToOldAddTime,
        filterAnnounce: Int = 0
    ) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/profile/list/all/\(profileId)/\(status.rawValue)/\(page)",
            method: "GET",
            query: [
                "sort": String(sort.rawValue),
                "filter_announce": String(filterAnnounce),
            ]
        )
    }

    public func addToBookmarkList(releaseId: Int, status: BookmarkType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/list/add/\(status.rawValue)/\(releaseId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func removeFromBookmarkList(releaseId: Int, status: BookmarkType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/list/delete/\(status.rawValue)/\(releaseId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func favorites(
        page: Int = 0,
        sort: BookmarkSortType = .newToOldAddTime,
        filterAnnounce: Int = 0
    ) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/favorite/all/\(page)",
            method: "GET",
            query: [
                "sort": String(sort.rawValue),
                "filter_announce": String(filterAnnounce),
            ],
            requireAuth: true
        )
    }

    public func addFavorite(releaseId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/favorite/add/\(releaseId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func removeFavorite(releaseId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/favorite/delete/\(releaseId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func history(page: Int = 0) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/history/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func addHistory(releaseId: Int, sourceId: Int, position: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/history/add/\(releaseId)/\(sourceId)/\(position)",
            method: "GET",
            requireAuth: true
        )
    }

    public func deleteHistory(releaseId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/history/delete/\(releaseId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func profile(id: Int) async throws -> ProfileResponse {
        try await sendRequest(
            path: "/profile/\(id)",
            method: "GET"
        )
    }

    public func profileInfo() async throws -> ProfileInfoResponse {
        try await sendRequest(
            path: "/profile/info",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileLoginInfo() async throws -> ProfileLoginInfoResponse {
        try await sendRequest(
            path: "/profile/preference/login/info",
            method: "POST",
            requireAuth: true
        )
    }

    public func searchProfiles(
        query: String,
        page: Int = 0
    ) async throws -> PageableResponse<CommentAuthor> {
        struct SearchBody: Encodable {
            let query: String
        }
        let body = try encoder.encode(SearchBody(query: query))
        return try await sendRequest(
            path: "/search/profiles/\(page)",
            method: "POST",
            jsonBody: body
        )
    }

    /// Resolves the authenticated user's real profile using only the session token.
    /// Guards against stale or poisoned cached profile IDs by verifying `is_my_profile == true`.
    public func resolveOwnProfile() async -> ProfileResponse? {
        guard let token, !token.isEmpty else { return nil }

        // Path A: direct via own blog channel (`/profile/info` -> `/channel/{id}` -> `blog_profile_id`)
        if let info = try? await profileInfo(),
           let channelId = info.channelId, channelId > 0,
           let ch = try? await channel(id: channelId),
           let blogProfileId = ch.channel?.blogProfileId, blogProfileId > 0,
           let res = try? await profile(id: blogProfileId),
           res.isMyProfile {
            return res
        }

        // Path B: universal fallback via own login info + profile search
        if let loginInfo = try? await profileLoginInfo() {
            let login = loginInfo.login.trimmingCharacters(in: .whitespacesAndNewlines)
            if !login.isEmpty, let page = try? await searchProfiles(query: login, page: 0) {
                let exactMatches = page.content.filter {
                    $0.login.caseInsensitiveCompare(login) == .orderedSame
                }
                let others = page.content.filter {
                    $0.login.caseInsensitiveCompare(login) != .orderedSame
                }
                var seen = Set<Int>()
                let candidates = (exactMatches + others).compactMap { candidate -> Int? in
                    guard candidate.id > 0, seen.insert(candidate.id).inserted else { return nil }
                    return candidate.id
                }
                for candidateId in candidates.prefix(5) {
                    if let res = try? await profile(id: candidateId), res.isMyProfile {
                        return res
                    }
                }
            }
        }

        // Path C: extra fallback via own channels
        if let channels = try? await ownChannels(page: 0),
           let blog = channels.content.first(where: { $0.isBlog && ($0.blogProfileId ?? 0) > 0 }),
           let blogProfileId = blog.blogProfileId,
           let res = try? await profile(id: blogProfileId),
           res.isMyProfile {
            return res
        }

        return nil
    }

    public func profileVotedReleases(
        profileId: Int,
        page: Int = 0,
        sort: Int = 1
    ) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/profile/vote/release/voted/\(profileId)/\(page)",
            method: "GET",
            query: ["sort": String(sort)]
        )
    }

    public func profileFriends(
        profileId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/all/\(profileId)/\(page)",
            method: "GET"
        )
    }

    public func updateProfileStatus(_ status: String) async throws {
        struct Body: Encodable { let status: String }
        let data = try encoder.encode(Body(status: status))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/status/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    /// Sends a friend request or accepts an incoming one.
    /// Codes 2 (`RequestConfirmed`) and 3 (`RequestSent`) are success responses.
    @discardableResult
    public func sendFriendRequest(profileId: Int) async throws -> FriendStatusResponse {
        try await sendRequest(
            path: "/profile/friend/request/send/\(profileId)",
            method: "GET",
            requireAuth: true,
            acceptedCodes: [0, 2, 3]
        )
    }

    /// Cancels an outgoing friend request or removes an existing friend.
    /// Codes 2 (`RequestRemoved`) and 3 (`FriendshipRemoved`) are success responses.
    @discardableResult
    public func removeFriend(profileId: Int) async throws -> FriendStatusResponse {
        try await sendRequest(
            path: "/profile/friend/request/remove/\(profileId)",
            method: "GET",
            requireAuth: true,
            acceptedCodes: [0, 2, 3]
        )
    }

    public func hideFriendRequest(profileId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/friend/request/hide/\(profileId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func friendRecommendations() async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/recommendations",
            method: "GET",
            requireAuth: true
        )
    }

    public func incomingFriendRequests(page: Int = 0) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/requests/in/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func incomingFriendRequestsLast(count: Int = 5) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/requests/in/last",
            method: "GET",
            query: ["count": String(count)],
            requireAuth: true
        )
    }

    public func outgoingFriendRequests(page: Int = 0) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/requests/out/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func outgoingFriendRequestsLast(count: Int = 5) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/friend/requests/out/last",
            method: "GET",
            query: ["count": String(count)],
            requireAuth: true
        )
    }

    /// The signed-in user's own social links (`GET profile/preference/social`).
    /// `profile/preference/my` does not carry them.
    public func mySocialPages() async throws -> ProfileSocialResponse {
        try await sendRequest(
            path: "/profile/preference/social",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileSocial(profileId: Int) async throws -> ProfileSocialResponse {
        try await sendRequest(
            path: "/profile/social/\(profileId)",
            method: "GET"
        )
    }

    /// Returns the look of the chosen theme: the profile itself may stay stale for a while.
    public func selectProfileTheme(themeId: Int) async throws -> ProfileTheme? {
        struct Body: Encodable { let id: Int }
        let data = try encoder.encode(Body(id: themeId))
        let response: SelectThemeResponse = try await sendRequest(
            path: "/profile/preference/themes/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
        return response.theme
    }

    public func profileLoginHistory(
        profileId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<ProfileLoginHistoryItem> {
        try await sendRequest(
            path: "/profile/login/history/all/\(profileId)/\(page)",
            method: "GET"
        )
    }

    public func profileBadges(profileId: Int, recent: Bool = false) async throws -> ProfileBadgeListResponse {
        try await sendRequest(
            path: "/profile/\(profileId)/badge/list",
            method: "GET",
            query: ["recent": recent ? "true" : "false"]
        )
    }

    /// One page of a badge category (`/profile/{id}/badge/list/{categoryId}/{page}`):
    /// the list endpoint only returns a short preview of every section.
    public func profileBadgeSection(
        profileId: Int,
        categoryId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<ProfileBadge> {
        try await sendRequest(
            path: "/profile/\(profileId)/badge/list/\(categoryId)/\(page)",
            method: "GET"
        )
    }

    /// Pins a badge to the profile showcase (max 3). Codes: 2 — invalid badge, 3 — limit reached.
    public func pinProfileBadgeToShowcase(badgeId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/badge/showcase/pin/\(badgeId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func unpinProfileBadgeFromShowcase(badgeId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/badge/showcase/unpin/\(badgeId)",
            method: "POST",
            requireAuth: true
        )
    }

    /// Reorders the showcase; `ids` order becomes the display order.
    public func reorderProfileBadgeShowcase(ids: [Int]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["ids": ids])
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/badge/showcase/reorder",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    /// Puts the badge next to the nickname. The server answers with the badge it set.
    @discardableResult
    public func selectProfileBadge(badgeId: Int) async throws -> ProfileBadge? {
        let res: ProfileBadgeEditResponse = try await sendRequest(
            path: "/profile/preference/badge/edit/\(badgeId)",
            method: "GET",
            requireAuth: true
        )
        return res.badge
    }

    public func removeProfileBadge() async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/badge/remove",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileVideos(
        profileId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<ReleaseVideoItem> {
        try await sendRequest(
            path: "/video/profile/\(profileId)/\(page)",
            method: "GET"
        )
    }

    public func profileFavoriteVideos(
        profileId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<ReleaseVideoItem> {
        try await sendRequest(
            path: "/releaseVideoFavorite/all/\(profileId)/\(page)",
            method: "GET"
        )
    }

    public func addFavoriteReleaseVideo(videoId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/releaseVideoFavorite/add/\(videoId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func removeFavoriteReleaseVideo(videoId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/releaseVideoFavorite/delete/\(videoId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func myProfilePreferences() async throws -> ProfilePreferences {
        try await sendRequest(
            path: "/profile/preference/my",
            method: "GET",
            requireAuth: true
        )
    }

    /// «Скрывать виджеты каналов» (`POST profile/preference/episode-widget/edit?hidden=`).
    public func setEpisodeChannelWidgetsHidden(_ hidden: Bool) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/episode-widget/edit",
            method: "POST",
            query: ["hidden": hidden ? "true" : "false"],
            requireAuth: true
        )
    }

    public func updatePrivacyStats(_ permission: Int) async throws {
        struct Body: Encodable { let permission: Int }
        let data = try encoder.encode(Body(permission: permission))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/privacy/stats/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func updatePrivacyCounts(_ permission: Int) async throws {
        struct Body: Encodable { let permission: Int }
        let data = try encoder.encode(Body(permission: permission))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/privacy/counts/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func updatePrivacySocial(_ permission: Int) async throws {
        struct Body: Encodable { let permission: Int }
        let data = try encoder.encode(Body(permission: permission))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/privacy/social/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func updatePrivacyFriendRequests(_ permission: Int) async throws {
        struct Body: Encodable { let permission: Int }
        let data = try encoder.encode(Body(permission: permission))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/privacy/friendRequests/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func updateSocialPages(
        vk: String,
        tg: String,
        inst: String,
        tt: String,
        discord: String
    ) async throws {
        struct Body: Encodable {
            let vkPage: String
            let tgPage: String
            let instPage: String
            let ttPage: String
            let discordPage: String
        }
        let data = try encoder.encode(Body(vkPage: vk, tgPage: tg, instPage: inst, ttPage: tt, discordPage: discord))
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/social/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    // MARK: - Comments

    public func releaseComments(
        releaseId: Int,
        page: Int = 0,
        sort: CommentSortType = .newest
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/release/comment/all/\(releaseId)/\(page)",
            method: "GET",
            query: ["sort": String(sort.rawValue)]
        )
    }

    public func releaseCommentReplies(
        commentId: Int,
        page: Int = 0,
        sort: CommentSortType = .oldest
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/release/comment/replies/\(commentId)/\(page)",
            method: "POST",
            query: ["sort": String(sort.rawValue)],
            jsonBody: Data("{}".utf8)
        )
    }

    public func addReleaseComment(
        releaseId: Int,
        message: String,
        spoiler: Bool = false,
        parentCommentId: Int? = nil,
        replyToProfileId: Int? = nil
    ) async throws -> ReleaseComment {
        let payload = CommentAddRequest(
            message: message,
            spoiler: spoiler,
            parentCommentId: parentCommentId,
            replyToProfileId: replyToProfileId
        )
        let data = try encoder.encode(payload)
        let res: CommentResponse = try await sendRequest(
            path: "/release/comment/add/\(releaseId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
        guard let comment = res.comment else {
            throw AnixError.decodingError("Сервер не вернул созданный комментарий")
        }
        return comment
    }

    public func editReleaseComment(
        commentId: Int,
        message: String,
        spoiler: Bool = false
    ) async throws {
        let payload = CommentEditRequest(message: message, spoiler: spoiler)
        let data = try encoder.encode(payload)
        let _: APIResponse = try await sendRequest(
            path: "/release/comment/edit/\(commentId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func deleteReleaseComment(commentId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/release/comment/delete/\(commentId)",
            method: "GET",
            requireAuth: true
        )
    }

    /// Sends `.like` (2) or `.dislike` (1). Sending the active vote again toggles it off server-side; `.none` (0) returns HTTP 500.
    public func voteReleaseComment(commentId: Int, vote: CommentVoteType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/release/comment/vote/\(commentId)/\(vote.rawValue)",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileReleaseComments(
        profileId: Int,
        page: Int = 0,
        sort: CommentSortType = .newest
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/release/comment/all/profile/\(profileId)/\(page)",
            method: "GET",
            query: ["sort": String(sort.rawValue)]
        )
    }

    public func discoverCommentsWeek() async throws -> [ReleaseComment] {
        let res: DiscoverCommentsResponse = try await sendRequest(
            path: "/discover/comments",
            method: "POST"
        )
        return res.content
    }

    // MARK: - Collections

    public func collectionHub() async throws -> CollectionHubResponse {
        try await sendRequest(
            path: "/collection/hub",
            method: "GET"
        )
    }

    public func collections(
        page: Int = 0,
        where whereFilter: Int = 1,
        sort: Int = 1
    ) async throws -> PageableResponse<AnimeCollection> {
        try await sendRequest(
            path: "/collection/all/\(page)",
            method: "GET",
            query: [
                "where": String(whereFilter),
                "sort": String(sort),
            ]
        )
    }

    public func collection(id: Int) async throws -> CollectionResponse {
        try await sendRequest(
            path: "/collection/\(id)",
            method: "GET"
        )
    }

    public func collectionReleases(
        collectionId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/collection/\(collectionId)/releases/\(page)",
            method: "GET"
        )
    }

    public func releaseCollections(
        releaseId: Int,
        page: Int = 0,
        sort: Int = 1
    ) async throws -> PageableResponse<AnimeCollection> {
        try await sendRequest(
            path: "/collection/all/release/\(releaseId)/\(page)",
            method: "GET",
            query: ["sort": String(sort)]
        )
    }

    public func profileCollections(
        profileId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<AnimeCollection> {
        try await sendRequest(
            path: "/collection/all/profile/\(profileId)/\(page)",
            method: "GET"
        )
    }

    public func favoriteCollections(page: Int = 0) async throws -> PageableResponse<AnimeCollection> {
        try await sendRequest(
            path: "/collectionFavorite/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func addCollectionFavorite(collectionId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collectionFavorite/add/\(collectionId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func removeCollectionFavorite(collectionId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collectionFavorite/delete/\(collectionId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func addReleaseToCollection(collectionId: Int, releaseId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collectionMy/release/add/\(collectionId)",
            method: "GET",
            query: ["release_id": String(releaseId)],
            requireAuth: true
        )
    }

    public func removeReleaseFromCollection(collectionId: Int, releaseId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collectionMy/release/remove/\(collectionId)",
            method: "GET",
            query: ["release_id": String(releaseId)],
            requireAuth: true
        )
    }

    public func randomCollectionRelease(collectionId: Int, extendedMode: Bool = true) async throws -> Release {
        let res: ReleaseResponse = try await sendRequest(
            path: "/release/collection/\(collectionId)/random",
            method: "GET",
            query: ["extended_mode": extendedMode ? "true" : "false"]
        )
        guard let release = res.release else {
            throw AnixError.decodingError("Не удалось получить случайный релиз")
        }
        return release
    }

    public func collectionComments(
        collectionId: Int,
        page: Int = 0,
        sort: CommentSortType = .popular
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/collection/comment/all/\(collectionId)/\(page)",
            method: "GET",
            query: ["sort": String(sort.rawValue)]
        )
    }

    public func collectionCommentReplies(
        commentId: Int,
        page: Int = 0,
        sort: CommentSortType = .oldest
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/collection/comment/replies/\(commentId)/\(page)",
            method: "POST",
            query: ["sort": String(sort.rawValue)],
            jsonBody: Data("{}".utf8)
        )
    }

    public func addCollectionComment(
        collectionId: Int,
        message: String,
        spoiler: Bool = false,
        parentCommentId: Int? = nil,
        replyToProfileId: Int? = nil
    ) async throws -> ReleaseComment {
        let payload = CommentAddRequest(
            message: message,
            spoiler: spoiler,
            parentCommentId: parentCommentId,
            replyToProfileId: replyToProfileId
        )
        let data = try encoder.encode(payload)
        let res: CommentResponse = try await sendRequest(
            path: "/collection/comment/add/\(collectionId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
        guard let comment = res.comment else {
            throw AnixError.decodingError("Сервер не вернул созданный комментарий")
        }
        return comment
    }

    public func editCollectionComment(
        commentId: Int,
        message: String,
        spoiler: Bool = false
    ) async throws {
        let payload = CommentEditRequest(message: message, spoiler: spoiler)
        let data = try encoder.encode(payload)
        let _: APIResponse = try await sendRequest(
            path: "/collection/comment/edit/\(commentId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func deleteCollectionComment(commentId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collection/comment/delete/\(commentId)",
            method: "GET",
            requireAuth: true
        )
    }

    /// Sends `.like` (2) or `.dislike` (1). Sending the active vote again toggles it off server-side; `.none` (0) returns HTTP 500.
    public func voteCollectionComment(commentId: Int, vote: CommentVoteType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/collection/comment/vote/\(commentId)/\(vote.rawValue)",
            method: "GET",
            requireAuth: true
        )
    }

    // MARK: - Notification preferences

    public func notificationPreferences() async throws -> NotificationPreferences {
        try await sendRequest(
            path: "/profile/preference/notification/my",
            method: "GET",
            requireAuth: true
        )
    }

    /// Flips one server-side notification switch (the endpoint is a toggle, not a setter).
    public func toggleNotificationPreference(_ toggle: NotificationToggle) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/notification/\(toggle.rawValue)/edit",
            method: "GET",
            requireAuth: true
        )
    }

    public func updateNotificationListStatuses(_ statuses: [NotificationListStatus]) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "profileStatusNotificationPreferences": statuses.map(\.rawValue)
        ])
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/notification/status/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func allVoiceovers() async throws -> VoiceoverCatalog {
        try await sendRequest(
            path: "/type/all",
            method: "GET"
        )
    }

    public func updateNotificationVoiceovers(ids: [Int]) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "profileTypeNotificationPreferences": ids
        ])
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/notification/type/edit",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    /// Releases that have their own per-voiceover notification setup.
    public func notificationPreferenceReleases(page: Int) async throws -> PageableResponse<Release> {
        try await sendRequest(
            path: "/profile/preference/notification/release/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    // MARK: - Bookmark export

    public func exportBookmarks(lists: [BookmarkType]) async throws -> [Release] {
        let body = try JSONSerialization.data(withJSONObject: [
            "bookmarksExportProfileLists": lists.map(\.rawValue)
        ])
        let res: BookmarkExportResponse = try await sendRequest(
            path: "/export/bookmarks",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
        return res.releases
    }

    // MARK: - Notifications

    public func notificationCount() async throws -> Int {
        let res: NotificationCountResponse = try await sendRequest(
            path: "/notification/count",
            method: "GET",
            requireAuth: true
        )
        return res.count
    }

    public func notifications(
        kind: NotificationFilterKind = .all,
        page: Int = 0
    ) async throws -> PageableResponse<AppNotificationItem> {
        let path: String
        switch kind {
        case .all: path = "/notification/all/\(page)"
        case .episodes: path = "/notification/episodes/\(page)"
        case .comments: path = "/notification/releaseComments/\(page)"
        case .related: path = "/notification/related/release/\(page)"
        case .friends: path = "/notification/friends/\(page)"
        case .articles: path = "/notification/articles/\(page)"
        }
        return try await sendRequest(
            path: path,
            method: "GET",
            requireAuth: true
        )
    }

    public func markNotificationsRead() async throws {
        let _: APIResponse = try await sendRequest(
            path: "/notification/read",
            method: "GET",
            requireAuth: true
        )
    }

    public func clearAllNotifications() async throws {
        let _: APIResponse = try await sendRequest(
            path: "/notification/delete/all",
            method: "GET",
            requireAuth: true
        )
    }

    // MARK: - Feed & Channels

    public func feedArticles(
        page: Int = 0,
        latestOnly: Bool = false,
        date: FeedDateFilter = .latest,
        channelId: Int? = nil
    ) async throws -> PageableResponse<FeedArticle> {
        if latestOnly {
            return try await sendRequest(
                path: "/feed/latest/all/\(page)",
                method: "GET",
                requireAuth: false
            )
        }
        var query: [String: String] = ["date": String(date.rawValue)]
        if let channelId {
            query["channel_id"] = String(channelId)
        }
        return try await sendRequest(
            path: "/feed/all/\(page)",
            method: "GET",
            query: query,
            requireAuth: true
        )
    }

    public func subscribedChannels(page: Int = 0) async throws -> PageableResponse<FeedChannel> {
        try await sendRequest(
            path: "/channel/subscription/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func recommendedChannels(
        page: Int = 0,
        isBlog: Bool = false,
        excludeSubscribed: Bool = false
    ) async throws -> PageableResponse<FeedChannel> {
        try await sendRequest(
            path: "/channel/recommendations/\(page)",
            method: "GET",
            query: [
                "is_blog": isBlog ? "true" : "false",
                "exclude_subscribed": excludeSubscribed ? "true" : "false",
            ]
        )
    }

    private func buildMultipartBody(
        fieldName: String,
        filename: String,
        mimeType: String,
        fileData: Data,
        boundary: String,
        extraFields: [String: String] = [:]
    ) -> Data {
        var data = Data()
        for (key, value) in extraFields {
            data.append(Data("--\(boundary)\r\n".utf8))
            data.append(Data("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".utf8))
            data.append(Data("\(value)\r\n".utf8))
        }
        data.append(Data("--\(boundary)\r\n".utf8))
        data.append(Data("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(filename)\"\r\n".utf8))
        data.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        data.append(fileData)
        data.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return data
    }

    // MARK: - Profile Account Management

    public func uploadProfileAvatar(
        imageData: Data,
        filename: String = "avatar.jpg"
    ) async throws {
        let boundary = "Boundary-\(UUID().uuidString)"
        let multipart = buildMultipartBody(
            fieldName: "image",
            filename: filename,
            mimeType: "image/jpeg",
            fileData: imageData,
            boundary: boundary,
            extraFields: ["name": filename]
        )
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/avatar/edit",
            method: "POST",
            requireAuth: true,
            rawBody: multipart,
            rawContentType: "multipart/form-data; boundary=\(boundary)"
        )
    }

    public func deleteProfileAvatar() async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/avatar/delete",
            method: "GET",
            requireAuth: true
        )
    }

    public func createPersonalBlog() async throws -> ChannelResponse {
        try await sendRequest(
            path: "/channel/blog/create",
            method: "POST",
            requireAuth: true
        )
    }

    public func changeLogin(_ login: String) async throws -> ChangeLoginResponse {
        try await sendRequest(
            path: "/profile/preference/login/change",
            method: "POST",
            query: ["login": login],
            requireAuth: true,
            acceptedCodes: [0, 3]
        )
    }

    public func deleteLoginHistory() async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/login/history/delete",
            method: "POST",
            requireAuth: true
        )
    }

    public func requestEmailChange(
        currentEmail: String,
        newEmail: String,
        currentPassword: String
    ) async throws -> ChangeEmailResponse {
        try await sendRequest(
            path: "/profile/preference/email/change",
            method: "POST",
            apiVersion: 2,
            requireAuth: true,
            formBody: [
                "new_email": newEmail,
                "current_email": currentEmail,
                "current_password": currentPassword,
            ]
        )
    }

    public func resendEmailChangeCode(
        currentEmail: String,
        newEmail: String,
        currentPassword: String,
        hash: String
    ) async throws -> ChangeEmailResponse {
        try await sendRequest(
            path: "/profile/preference/email/resend",
            method: "POST",
            apiVersion: 2,
            requireAuth: true,
            formBody: [
                "new_email": newEmail,
                "current_email": currentEmail,
                "current_password": currentPassword,
                "hash": hash,
            ]
        )
    }

    public func verifyEmailChange(
        newEmail: String,
        code: String,
        hash: String
    ) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/preference/email/verify",
            method: "GET",
            query: [
                "new_email": newEmail,
                "code": code,
                "hash": hash,
            ],
            requireAuth: true
        )
    }

    public func changePassword(
        currentPassword: String,
        newPassword: String
    ) async throws -> ChangePasswordResponse {
        try await sendRequest(
            path: "/profile/preference/password/change",
            method: "POST",
            requireAuth: true,
            formBody: [
                "current": currentPassword,
                "new": newPassword,
            ]
        )
    }

    public func profileBlocklist(page: Int = 0) async throws -> PageableResponse<CommentAuthor> {
        try await sendRequest(
            path: "/profile/blocklist/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func addToBlocklist(profileId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/blocklist/add/\(profileId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func removeFromBlocklist(profileId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/profile/blocklist/remove/\(profileId)",
            method: "GET",
            requireAuth: true
        )
    }

    public func mutedChannels(page: Int = 0) async throws -> PageableResponse<FeedChannel> {
        try await sendRequest(
            path: "/channel/mute/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileHealthStatus() async throws -> ProfileHealthStatusResponse {
        try await sendRequest(
            path: "/profile/health/status",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileAccountEnforcements(page: Int = 0) async throws -> ProfileEnforcementPage {
        try await sendRequest(
            path: "/profile/health/enforcement/account/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func profileContentEnforcements(page: Int = 0) async throws -> ProfileEnforcementPage {
        try await sendRequest(
            path: "/profile/health/enforcement/content/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func appealEnforcement(id: Int, message: String) async throws {
        struct Body: Encodable { let message: String }
        let body = try encoder.encode(Body(message: message))
        let _: APIResponse = try await sendRequest(
            path: "/profile/health/enforcement/\(id)/appeal",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func ownChannels(page: Int = 0) async throws -> PageableResponse<FeedChannel> {
        try await sendRequest(
            path: "/channel/all/\(page)",
            method: "POST",
            requireAuth: true,
            jsonBody: Data("{\"permission\":2}".utf8)
        )
    }

    /// «Мои каналы»: channels the authenticated user created or administers, via `channel/all`
    /// with `permission: 1` (admin or creator), `isBlog: false` and `sort: 1`. Without
    /// `isBlog: false` the server also returns the personal blog, and channel tools
    /// (publish, delete) fail on it.
    public func managedChannels(page: Int = 0) async throws -> [FeedChannel] {
        let response: PageableResponse<FeedChannel> = try await sendRequest(
            path: "/channel/all/\(page)",
            method: "POST",
            requireAuth: true,
            jsonBody: Data("{\"permission\":1,\"isBlog\":false,\"sort\":1}".utf8)
        )
        var seen = Set<Int>()
        return response.content.filter {
            !$0.isDeleted && !$0.isBlog && $0.id > 0 && seen.insert($0.id).inserted
        }
    }

    public func createChannel(_ request: ChannelCreateEditRequest) async throws -> ChannelResponse {
        let body = try encoder.encode(request)
        return try await sendRequest(
            path: "/channel/create",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func editChannel(id: Int, _ request: ChannelCreateEditRequest) async throws -> ChannelResponse {
        let body = try encoder.encode(request)
        return try await sendRequest(
            path: "/channel/edit/\(id)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func deleteChannel(id: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/delete/\(id)",
            method: "POST",
            requireAuth: true
        )
    }

    public func uploadChannelAvatar(
        channelId: Int,
        imageData: Data,
        filename: String = "avatar.jpg"
    ) async throws -> ChannelUploadResponse {
        let boundary = "Boundary-\(UUID().uuidString)"
        let multipart = buildMultipartBody(
            fieldName: "image",
            filename: filename,
            mimeType: "image/jpeg",
            fileData: imageData,
            boundary: boundary
        )
        return try await sendRequest(
            path: "/channel/avatar/upload/\(channelId)",
            method: "POST",
            requireAuth: true,
            rawBody: multipart,
            rawContentType: "multipart/form-data; boundary=\(boundary)"
        )
    }

    public func uploadChannelCover(
        channelId: Int,
        imageData: Data,
        filename: String = "cover.jpg"
    ) async throws -> ChannelUploadResponse {
        let boundary = "Boundary-\(UUID().uuidString)"
        let multipart = buildMultipartBody(
            fieldName: "image",
            filename: filename,
            mimeType: "image/jpeg",
            fileData: imageData,
            boundary: boundary
        )
        return try await sendRequest(
            path: "/channel/cover/upload/\(channelId)",
            method: "POST",
            requireAuth: true,
            rawBody: multipart,
            rawContentType: "multipart/form-data; boundary=\(boundary)"
        )
    }

    public func deleteChannelCover(channelId: Int) async throws -> ChannelUploadResponse {
        try await sendRequest(
            path: "/channel/cover/delete/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func muteChannel(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/mute/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func unmuteChannel(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/unmute/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func channelPermissions(
        channelId: Int,
        page: Int = 0,
        permission: Int? = 1
    ) async throws -> PageableResponse<ChannelMember> {
        struct Body: Encodable { let permission: Int? }
        let body = try encoder.encode(Body(permission: permission))
        return try await sendRequest(
            path: "/channel/\(channelId)/permission/all/\(page)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func manageChannelPermission(
        channelId: Int,
        targetProfileId: Int,
        permission: Int
    ) async throws {
        let body = try encoder.encode(ChannelPermissionManageRequest(
            targetProfileId: targetProfileId,
            permission: permission
        ))
        let _: APIResponse = try await sendRequest(
            path: "/channel/\(channelId)/permission/manage",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func channelBlocks(
        channelId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<ChannelMember> {
        try await sendRequest(
            path: "/channel/\(channelId)/block/all/\(page)",
            method: "GET",
            requireAuth: true
        )
    }

    public func manageChannelBlock(
        channelId: Int,
        request: ChannelBlockManageRequest
    ) async throws {
        let body = try encoder.encode(request)
        let _: APIResponse = try await sendRequest(
            path: "/channel/\(channelId)/block/manage",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func editorAvailable(
        channelId: Int,
        isSuggestion: Bool = false,
        isEditMode: Bool = false
    ) async throws -> EditorAvailableResponse {
        try await sendRequest(
            path: "/channel/\(channelId)/editor/available",
            method: "GET",
            query: [
                "is_suggestion": isSuggestion ? "true" : "false",
                "is_edit_mode": isEditMode ? "true" : "false",
            ],
            requireAuth: true
        )
    }

    public func uploadArticleImage(
        mediaToken: String,
        imageData: Data
    ) async throws -> ArticleUploadedImage {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmmss"
        let filename = "temp_file_\(formatter.string(from: Date())).jpg"
        let boundary = "Boundary-\(UUID().uuidString)"
        let multipart = buildMultipartBody(
            fieldName: "file",
            filename: filename,
            mimeType: "image/jpeg",
            fileData: imageData,
            boundary: boundary
        )
        guard let url = URL(string: "https://editor.anixsekai.com/content/upload") else {
            throw AnixError.invalidURL("https://editor.anixsekai.com/content/upload")
        }
        let response = try await transport.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: [
                "User-Agent": userAgent,
                "Accept": "application/json",
                "Authorization": "Bearer \(mediaToken)",
                "Content-Type": "multipart/form-data; boundary=\(boundary)",
            ],
            body: multipart
        ))
        guard (200...299).contains(response.statusCode) else {
            let text = String(data: response.body, encoding: .utf8) ?? ""
            throw AnixError.httpError(statusCode: response.statusCode, message: String(text.prefix(200)))
        }
        let decoded: ArticleUploadFileResponse
        do {
            decoded = try decoder.decode(ArticleUploadFileResponse.self, from: response.body)
        } catch {
            throw AnixError.decodingError("/content/upload: \(error.localizedDescription)")
        }
        guard decoded.success == 1, let file = decoded.file, !file.url.isEmpty else {
            throw AnixError.httpError(statusCode: response.statusCode, message: "Не удалось загрузить изображение")
        }
        return file
    }

    public func createArticle(
        channelId: Int,
        request: ArticleCreateEditRequest
    ) async throws -> ArticleMutationResponse {
        let body = try encoder.encode(request)
        return try await sendRequest(
            path: "/article/create/\(channelId)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func editArticle(
        articleId: Int,
        request: ArticleCreateEditRequest
    ) async throws -> ArticleMutationResponse {
        let body = try encoder.encode(request)
        return try await sendRequest(
            path: "/article/edit/\(articleId)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func deleteArticle(articleId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/delete/\(articleId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func setArticlePinned(articleId: Int, isPinned: Bool) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/edit/pinned/\(articleId)",
            method: "GET",
            query: ["is_pinned": isPinned ? "true" : "false"],
            requireAuth: true
        )
    }

    public func channelSuggestions(
        channelId: Int,
        page: Int = 0
    ) async throws -> PageableResponse<FeedArticle> {
        struct Body: Encodable {
            let channelId: Int
            enum CodingKeys: String, CodingKey {
                case channelId = "channel_id"
            }
        }
        let body = try encoder.encode(Body(channelId: channelId))
        return try await sendRequest(
            path: "/article/suggestion/all/\(page)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func createArticleSuggestion(
        channelId: Int,
        request: ArticleSuggestionCreateEditRequest
    ) async throws -> ArticleMutationResponse {
        let body = try encoder.encode(request)
        return try await sendRequest(
            path: "/article/suggestion/create/\(channelId)",
            method: "POST",
            requireAuth: true,
            jsonBody: body
        )
    }

    public func publishArticleSuggestion(
        articleId: Int,
        isSigned: Bool
    ) async throws -> ArticleMutationResponse {
        try await sendRequest(
            path: "/article/suggestion/publish/\(articleId)",
            method: "POST",
            query: ["is_signed": isSigned ? "true" : "false"],
            requireAuth: true
        )
    }

    public func deleteArticleSuggestion(articleId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/suggestion/delete/\(articleId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func channel(id: Int) async throws -> ChannelResponse {
        try await sendRequest(
            path: "/channel/\(id)",
            method: "GET"
        )
    }

    public func channelBlog(profileId: Int) async throws -> ChannelResponse {
        try await sendRequest(
            path: "/channel/blog/\(profileId)",
            method: "GET"
        )
    }

    public func channelArticles(channelId: Int, page: Int = 0) async throws -> PageableResponse<FeedArticle> {
        try await sendRequest(
            path: "/channel/\(channelId)/article/all/\(page)",
            method: "POST",
            jsonBody: Data("{}".utf8)
        )
    }

    public func subscribeChannel(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/subscribe/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func unsubscribeChannel(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/unsubscribe/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func enableChannelNotifications(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/notifications/enable/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    public func disableChannelNotifications(channelId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/channel/notifications/disable/\(channelId)",
            method: "POST",
            requireAuth: true
        )
    }

    /// Sends `.like` (2) or `.dislike` (1). Sending the active vote again toggles it off server-side; `.none` (0) returns HTTP 500.
    public func voteArticle(articleId: Int, vote: CommentVoteType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/vote/\(articleId)/\(vote.rawValue)",
            method: "GET",
            requireAuth: true
        )
    }

    public func articleComments(
        articleId: Int,
        page: Int = 0,
        sort: CommentSortType = .popular
    ) async throws -> PageableResponse<ReleaseComment> {
        try await sendRequest(
            path: "/article/comment/all/\(articleId)/\(page)",
            method: "GET",
            query: ["sort": String(sort.rawValue)]
        )
    }

    public func addArticleComment(
        articleId: Int,
        message: String,
        spoiler: Bool = false,
        parentCommentId: Int? = nil,
        replyToProfileId: Int? = nil
    ) async throws -> ReleaseComment {
        let payload = CommentAddRequest(
            message: message,
            spoiler: spoiler,
            parentCommentId: parentCommentId,
            replyToProfileId: replyToProfileId
        )
        let data = try encoder.encode(payload)
        let res: CommentResponse = try await sendRequest(
            path: "/article/comment/add/\(articleId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
        guard let comment = res.comment else {
            throw AnixError.decodingError("Сервер не вернул созданный комментарий")
        }
        return comment
    }

    public func editArticleComment(
        commentId: Int,
        message: String,
        spoiler: Bool = false
    ) async throws {
        let payload = CommentEditRequest(message: message, spoiler: spoiler)
        let data = try encoder.encode(payload)
        let _: APIResponse = try await sendRequest(
            path: "/article/comment/edit/\(commentId)",
            method: "POST",
            requireAuth: true,
            jsonBody: data
        )
    }

    public func deleteArticleComment(commentId: Int) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/comment/delete/\(commentId)",
            method: "GET",
            requireAuth: true
        )
    }

    /// Sends `.like` (2) or `.dislike` (1). Sending the active vote again toggles it off server-side; `.none` (0) returns HTTP 500.
    public func voteArticleComment(commentId: Int, vote: CommentVoteType) async throws {
        let _: APIResponse = try await sendRequest(
            path: "/article/comment/vote/\(commentId)/\(vote.rawValue)",
            method: "GET",
            requireAuth: true
        )
    }
}
