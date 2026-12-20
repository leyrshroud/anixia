import SwiftUI
import AnixCore

/// Full lists behind the Discover rails («Сейчас смотрят ›», «Обсуждаемые ›», «Рекомендации ›»).
enum DiscoverListKind: String, Hashable {
    case watching
    case discussing
    case recommendations

    var title: String {
        switch self {
        case .watching: return "Сейчас смотрят"
        case .discussing: return "Обсуждаемые"
        case .recommendations: return "Рекомендации"
        }
    }

    var fetch: Paginator<Release>.Fetch {
        switch self {
        case .watching:
            return { client, page in try await client.discoverWatching(page: page) }
        case .recommendations:
            return { client, page in try await client.discoverRecommendations(page: page) }
        case .discussing:
            // Single-page endpoint.
            return { client, page in
                if page == 0 {
                    return try await client.discoverDiscussing()
                }
                return PageableResponse<Release>()
            }
        }
    }
}

struct DiscoverListView: View {
    let kind: DiscoverListKind

    @EnvironmentObject private var appState: AppState
    @StateObject private var paginator: Paginator<Release>

    init(kind: DiscoverListKind) {
        self.kind = kind
        self._paginator = StateObject(wrappedValue: Paginator(fetch: kind.fetch))
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: kind.title)
            ScrollView {
                PaginatedReleaseGrid(paginator: paginator)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
        }
    }
}
