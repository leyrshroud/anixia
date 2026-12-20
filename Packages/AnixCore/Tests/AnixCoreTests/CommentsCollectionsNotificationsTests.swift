import XCTest
@testable import AnixCore

final class CommentsCollectionsNotificationsTests: XCTestCase {
    func testReleaseCommentDecodingAndVoteDelta() throws {
        let json = """
        {
          "id": 901,
          "message": "Отличная серия!",
          "timestamp": 1730000000,
          "type": 0,
          "vote": 0,
          "parent_comment_id": null,
          "vote_count": 12,
          "likes_count": 15,
          "is_spoiler": true,
          "is_edited": false,
          "is_deleted": false,
          "is_reply": false,
          "reply_count": 3,
          "can_like": true,
          "posted_at_episode": 11,
          "profile": {
            "id": 77,
            "login": "senpai",
            "avatar": "https://s.anixmirai.com/avatar/77.jpg",
            "is_verified": true,
            "is_sponsor": true,
            "badge": {
              "name": "Отаку",
              "image_url": "https://s.anixmirai.com/badge/1.png"
            }
          }
        }
        """.data(using: .utf8)!

        let comment = try JSONDecoder().decode(ReleaseComment.self, from: json)
        XCTAssertEqual(comment.id, 901)
        XCTAssertEqual(comment.message, "Отличная серия!")
        XCTAssertTrue(comment.isSpoiler)
        XCTAssertEqual(comment.replyCount, 3)
        XCTAssertEqual(comment.profile.login, "senpai")
        XCTAssertTrue(comment.profile.isVerified)
        XCTAssertEqual(comment.profile.badgeName, "Отаку")
        XCTAssertEqual(comment.profile.badgeImage, "https://s.anixmirai.com/badge/1.png")

        let liked = comment.applyingVote(.like)
        XCTAssertEqual(liked.vote, 2)
        XCTAssertEqual(liked.voteCount, 13)
        XCTAssertEqual(liked.likesCount, 16)

        let disliked = liked.applyingVote(.dislike)
        XCTAssertEqual(disliked.vote, 1)
        XCTAssertEqual(disliked.voteCount, 11)
        XCTAssertEqual(disliked.likesCount, 15)

        let cleared = disliked.applyingVote(.none)
        XCTAssertEqual(cleared.vote, 0)
        XCTAssertEqual(cleared.voteCount, 12)
        XCTAssertEqual(comment.postedAtEpisode, 11)
        XCTAssertEqual(liked.postedAtEpisode, 11)
        XCTAssertEqual(cleared.postedAtEpisode, 11)
    }

    func testCommentAuthorFlatBadgeURLAndTypeDecoding() throws {
        let json = """
        {
          "id": 42,
          "login": "aqrioza",
          "avatar": "https://s.anixmirai.com/avatar/42.jpg",
          "badge_name": "Первое возвращение",
          "badge_type": 2,
          "badge_url": "https://s.anixmirai.com/badges/icon_42.png"
        }
        """.data(using: .utf8)!

        let author = try JSONDecoder().decode(CommentAuthor.self, from: json)
        XCTAssertEqual(author.badgeName, "Первое возвращение")
        XCTAssertEqual(author.badgeType, 2)
        XCTAssertEqual(author.badgeImage, "https://s.anixmirai.com/badges/icon_42.png")
    }

    func testCommentAddEncodesCamelCaseAndRepliesUsesPost() async throws {
        let mock = MockHTTPTransport { req in
            if req.url.path.hasPrefix("/release/comment/add/") {
                let json = """
                { "code": 0, "comment": { "id": 1001, "message": "Ответ", "profile": { "id": 1, "login": "me" } } }
                """.data(using: .utf8)!
                return HTTPResponse(statusCode: 200, url: req.url, body: json)
            }
            if req.url.path.hasPrefix("/release/comment/replies/") {
                let json = """
                { "code": 0, "content": [], "total_count": 0, "total_page_count": 0, "current_page": 0 }
                """.data(using: .utf8)!
                return HTTPResponse(statusCode: 200, url: req.url, body: json)
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 0}"#.data(using: .utf8)!)
        }

        let client = AnixClient(token: "tok-1", transport: mock)
        let added = try await client.addReleaseComment(
            releaseId: 55,
            message: "Ответ",
            spoiler: true,
            parentCommentId: 901,
            replyToProfileId: 77
        )
        XCTAssertEqual(added.id, 1001)
        let addReq = try XCTUnwrap(mock.requests.first)
        XCTAssertEqual(addReq.method, "POST")
        XCTAssertEqual(addReq.url.path, "/release/comment/add/55")
        let addBody = try XCTUnwrap(String(data: addReq.body ?? Data(), encoding: .utf8))
        XCTAssertTrue(addBody.contains("\"parentCommentId\":901"))
        XCTAssertTrue(addBody.contains("\"replyToProfileId\":77"))
        XCTAssertTrue(addBody.contains("\"spoiler\":true"))

        try await client.voteReleaseComment(commentId: 901, vote: .like)
        let voteReq = try XCTUnwrap(mock.requests.dropFirst().first)
        XCTAssertEqual(voteReq.method, "GET")
        XCTAssertEqual(voteReq.url.path, "/release/comment/vote/901/2")

        _ = try await client.releaseCommentReplies(commentId: 901, page: 0, sort: .oldest)
        let repliesReq = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(repliesReq.method, "POST")
        XCTAssertEqual(repliesReq.url.path, "/release/comment/replies/901/0")
    }

    func testCollectionHubDecoding() throws {
        let json = """
        {
          "code": 0,
          "my_count": 2,
          "my": [
            { "id": 1, "title": "Любимое", "description": "Топ", "image": "https://img/1.jpg", "favorites_count": 5, "comment_count": 1, "is_private": false, "is_favorite": true }
          ],
          "recommended": [],
          "weekly": [
            { "id": 2, "title": "Подборка недели", "description": "", "image": "https://img/2.jpg", "favorites_count": 120, "comment_count": 14, "creator": { "id": 10, "login": "curator" }, "releases": [ { "id": 99, "title_ru": "Фрирен", "image": "https://img/99.jpg" } ] }
          ]
        }
        """.data(using: .utf8)!

        let hub = try JSONDecoder().decode(CollectionHubResponse.self, from: json)
        XCTAssertEqual(hub.myCount, 2)
        XCTAssertEqual(hub.my.first?.title, "Любимое")
        XCTAssertTrue(hub.my.first?.isFavorite ?? false)
        XCTAssertEqual(hub.weekly.first?.creator?.login, "curator")
        XCTAssertEqual(hub.weekly.first?.releases.first?.displayTitle, "Фрирен")
    }

    func testNotificationHeterogeneousDecodingAndCount() async throws {
        let epJSON = """
        {
          "id": 10,
          "type": "episode",
          "timestamp": 1730000100,
          "is_new": true,
          "episode": {
            "name": "11 серия",
            "position": 11,
            "release": { "id": 500, "title_ru": "Магическая битва", "image": "https://img/jjk.jpg" },
            "source": { "name": "Kodik", "type": { "name": "AniLibria" } }
          }
        }
        """.data(using: .utf8)!
        let epItem = try JSONDecoder().decode(AppNotificationItem.self, from: epJSON)
        XCTAssertEqual(epItem.title, "Магическая битва")
        XCTAssertEqual(epItem.message, "Вышла 11 серия · AniLibria")
        XCTAssertEqual(epItem.releaseId, 500)
        XCTAssertTrue(epItem.isNew)

        let commentJSON = """
        {
          "id": 11,
          "type": "releaseComment",
          "timestamp": 1730000200,
          "is_new": false,
          "comment": {
            "id": 333,
            "message": "Согласен!",
            "is_spoiler": true,
            "profile": { "id": 8, "login": "alex", "avatar": "https://img/a.jpg" },
            "release": { "id": 501, "title_ru": "Ван Пис", "image": "https://img/op.jpg" }
          }
        }
        """.data(using: .utf8)!
        let commentItem = try JSONDecoder().decode(AppNotificationItem.self, from: commentJSON)
        XCTAssertEqual(commentItem.title, "alex · Ван Пис")
        XCTAssertTrue(commentItem.isSpoiler)
        XCTAssertEqual(commentItem.commentId, 333)
        XCTAssertEqual(commentItem.releaseId, 501)

        let friendJSON = """
        {
          "id": 12,
          "type": "friend",
          "status": "confirm",
          "timestamp": 1730000300,
          "is_new": true,
          "by_profile": { "id": 99, "login": "kate", "avatar": "https://img/k.jpg" }
        }
        """.data(using: .utf8)!
        let friendItem = try JSONDecoder().decode(AppNotificationItem.self, from: friendJSON)
        XCTAssertEqual(friendItem.title, "kate")
        XCTAssertEqual(friendItem.profileId, 99)

        let mock = MockHTTPTransport { req in
            let body = #"{"code": 0, "count": 6}"#.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: body)
        }
        let client = AnixClient(token: "tok", transport: mock)
        let count = try await client.notificationCount()
        XCTAssertEqual(count, 6)
    }

    func testFeedArticlePayloadBlocksDecoding() throws {
        let json = """
        {
          "id": 44,
          "creation_date": 1730000500,
          "comment_count": 12,
          "repost_count": 4,
          "vote_count": 88,
          "vote": 2,
          "is_pinned": false,
          "channel": { "id": 3, "title": "Аниме Новости", "avatar": "https://img/ch.jpg", "is_verified": true },
          "payload": {
            "blocks": [
              { "id": "b1", "type": "header", "data": { "text": "Анонс 2 сезона" } },
              { "id": "b2", "type": "paragraph", "data": { "text": "Премьера состоится осенью." } },
              { "id": "b3", "type": "image", "data": { "items": [ { "url": "https://img/news.jpg" } ] } }
            ]
          }
        }
        """.data(using: .utf8)!

        let article = try JSONDecoder().decode(FeedArticle.self, from: json)
        XCTAssertEqual(article.id, 44)
        XCTAssertEqual(article.title, "Анонс 2 сезона")
        XCTAssertEqual(article.summaryText, "Премьера состоится осенью.")
        XCTAssertEqual(article.previewImage, "https://img/news.jpg")
        XCTAssertEqual(article.channel?.title, "Аниме Новости")
        XCTAssertEqual(article.blocks.count, 3)
    }

    func testHomeTabPresets() {
        XCTAssertEqual(HomeTabPreset.allCases.count, 8)
        XCTAssertEqual(HomeTabPreset.donghua.defaultFilter.country, "Китай")
        XCTAssertEqual(HomeTabPreset.anime.defaultFilter.country, "Япония")
        XCTAssertEqual(HomeTabPreset.ongoing.defaultFilter.statusId, ReleaseStatusKind.airing.rawValue)
        XCTAssertEqual(HomeTabPreset.announced.defaultFilter.statusId, ReleaseStatusKind.announced.rawValue)
        XCTAssertEqual(HomeTabPreset.finished.defaultFilter.statusId, ReleaseStatusKind.finished.rawValue)
        XCTAssertEqual(HomeTabPreset.films.defaultFilter.categoryId, ReleaseCategoryKind.movie.rawValue)
    }

    func testRichProfileV11Decoding() throws {
        let json = """
        {
          "id": 777,
          "login": "Łeyr Šhroud",
          "avatar": "https://s.anixmirai.com/avatar/777.jpg",
          "status": "« Аниме мир - необъятный »",
          "is_online": true,
          "is_verified": false,
          "is_sponsor": true,
          "rating_score": 10,
          "register_date": 1626566400,
          "watching_count": 1,
          "plan_count": 72,
          "completed_count": 567,
          "hold_on_count": 7,
          "dropped_count": 13,
          "friend_count": 36,
          "watched_episode_count": 6891,
          "watched_time": 161880,
          "pinned_section_id": 1,
          "badge_count": 4,
          "badge": {
            "id": 9,
            "name": "Роза",
            "type": 1,
            "badge_url": "https://s.anixmirai.com/badge/rose.png"
          },
          "roles": [
            { "id": 2, "name": "Модератор", "color": "#8C9BE0" }
          ],
          "friends_preview": [
            { "id": 11, "login": "f1", "avatar": "https://img/f1.jpg" },
            { "id": 12, "login": "f2", "avatar": "https://img/f2.jpg" }
          ],
          "preferred_genres": [
            { "name": "Экшен", "percentage": 11.4 },
            { "name": "Фэнтези", "percentage": 10.7 }
          ],
          "preferred_audiences": [
            { "name": "Сёнен", "percentage": 6 }
          ],
          "preferred_themes": [
            { "name": "Школа", "percentage": 6 }
          ],
          "watch_dynamics": [
            { "id": 1, "timestamp": 1732406400, "day": 24, "count": 0 },
            { "id": 2, "timestamp": 1732492800, "day": 25, "count": 5 }
          ],
          "theme_enabled": true,
          "theme_background_url": "https://s.anixmirai.com/themes/forest.jpg",
          "votes": [
            { "id": 500, "title_ru": "Фрирен", "my_vote": 5, "image": "https://img/frieren.jpg" }
          ]
        }
        """.data(using: .utf8)!

        let p = try JSONDecoder().decode(Profile.self, from: json)
        XCTAssertEqual(p.id, 777)
        XCTAssertEqual(p.ratingScore, 10)
        XCTAssertEqual(p.totalListCount, 660)
        XCTAssertEqual(p.badge?.imageUrl, "https://s.anixmirai.com/badge/rose.png")
        XCTAssertEqual(p.badgeCount, 4)
        XCTAssertEqual(p.roles.first?.name, "Модератор")
        XCTAssertEqual(p.friendsPreview.count, 2)
        XCTAssertEqual(p.preferredGenres.first?.percentage, 11)
        XCTAssertEqual(p.preferredAudiences.first?.name, "Сёнен")
        XCTAssertEqual(p.preferredThemes.first?.name, "Школа")
        XCTAssertEqual(p.watchDynamics.count, 2)
        XCTAssertEqual(p.watchDynamics.last?.count, 5)
        XCTAssertEqual(p.themeBackgroundUrl, "https://s.anixmirai.com/themes/forest.jpg")
        XCTAssertEqual(p.votes.first?.effectiveVote, 5)
        XCTAssertEqual(p.pinnedSectionId, 1)
    }

    func testReleaseNoteVideoBannersAndVideosDecoding() throws {
        let relJSON = """
        {
          "id": 999,
          "title_ru": "Магическая битва 4",
          "country": "Япония",
          "status_id": 3,
          "broadcast": 6,
          "note": "Премьера в октябре. Больше подробностей сообщат позже",
          "note_background_color_dark": "#232325",
          "note_text_color_dark": "#E0E0E0",
          "restriction_note": null,
          "video_banners": [
            { "name": "Трейлеры", "image": "https://img/trailer.jpg", "value": "https://youtu.be/abc", "action_id": 1, "is_new": true }
          ]
        }
        """.data(using: .utf8)!

        let rel = try JSONDecoder().decode(Release.self, from: relJSON)
        XCTAssertTrue(rel.isAnnouncedRelease)
        XCTAssertEqual(rel.countryFlagEmoji, "🇯🇵")
        XCTAssertEqual(rel.broadcastScheduleText, "каждую субботу")
        XCTAssertEqual(rel.note, "Премьера в октябре. Больше подробностей сообщат позже")
        XCTAssertEqual(rel.noteBackgroundColorDark, "#232325")
        XCTAssertEqual(rel.videoBanners.count, 1)
        XCTAssertEqual(rel.videoBanners.first?.name, "Трейлеры")
        XCTAssertTrue(rel.videoBanners.first?.isNew ?? false)

        let vidJSON = """
        {
          "code": 0,
          "blocks": [
            {
              "category": { "id": 1, "name": "Трейлеры" },
              "videos": [
                { "id": 7, "title": "Официальный трейлер", "image": "https://img/t1.jpg", "url": "https://youtu.be/xyz", "player_url": "https://youtu.be/embed/xyz", "category": { "name": "Трейлеры" }, "hosting": { "name": "YouTube" } }
              ]
            }
          ],
          "last_videos": []
        }
        """.data(using: .utf8)!

        let vidRes = try JSONDecoder().decode(ReleaseVideosResponse.self, from: vidJSON)
        XCTAssertEqual(vidRes.blocks.count, 1)
        XCTAssertEqual(vidRes.blocks.first?.categoryName, "Трейлеры")
        XCTAssertEqual(vidRes.blocks.first?.videos.first?.hostingName, "YouTube")
    }

    func testProfileCoverAvatarAnimationBadgeFallbackAndLoginHistory() throws {
        let profileJSON = """
        {
          "id": 42,
          "login": "Łeyr Šhroud",
          "avatar": "https://s.anixmirai.com/avatar/42.jpg",
          "avatar_animation": "https://s.anixmirai.com/avatar/42.mp4",
          "cover": "https://s.anixmirai.com/cover/42.jpg",
          "cover_animation": "https://s.anixmirai.com/cover/42.mp4",
          "video_count": 3,
          "badge": {
            "id": 5,
            "name": "Анимешник",
            "type": 2,
            "image_url": "https://s.anixmirai.com/badges/5.json",
            "image_medium_url": "https://s.anixmirai.com/badges/5_med.png",
            "is_showcased": true
          },
          "release_videos_preview": [
            { "id": 100, "title": "AMV", "image": "https://img/amv.jpg", "url": "https://youtu.be/1" }
          ]
        }
        """.data(using: .utf8)!

        let profile = try JSONDecoder().decode(Profile.self, from: profileJSON)
        XCTAssertEqual(profile.resolvedCoverURL, "https://s.anixmirai.com/cover/42.jpg")
        XCTAssertEqual(profile.resolvedCoverAnimationURL, "https://s.anixmirai.com/cover/42.mp4")
        XCTAssertEqual(profile.resolvedAvatarAnimationURL, "https://s.anixmirai.com/avatar/42.mp4")
        XCTAssertEqual(profile.videoCount, 3)
        XCTAssertEqual(profile.releaseVideosPreview.count, 1)
        XCTAssertEqual(profile.badge?.imageUrl, "https://s.anixmirai.com/badges/5_med.png")
        XCTAssertEqual(profile.badge?.lottieUrl, "https://s.anixmirai.com/badges/5.json")
        XCTAssertTrue(profile.badge?.isShowcased ?? false)

        let historyJSON = """
        { "id": 1, "newLogin": "OldNick", "timestamp": 1700000000 }
        """.data(using: .utf8)!
        let historyItem = try JSONDecoder().decode(ProfileLoginHistoryItem.self, from: historyJSON)
        XCTAssertEqual(historyItem.newLogin, "OldNick")
    }

    func testRandomCollectionReleaseAndCollectionComments() async throws {
        let mock = MockHTTPTransport { req in
            if req.url.path == "/release/collection/42/random" {
                let json = """
                { "code": 0, "release": { "id": 777, "title_ru": "Случайный тайтл" } }
                """.data(using: .utf8)!
                return HTTPResponse(statusCode: 200, url: req.url, body: json)
            }
            if req.url.path == "/collection/comment/all/42/0" {
                let json = """
                {
                  "code": 0,
                  "content": [
                    { "id": 301, "message": "Топ подборка!", "profile": { "id": 9, "login": "viewer" } }
                  ],
                  "total_count": 1,
                  "total_page_count": 1,
                  "current_page": 0
                }
                """.data(using: .utf8)!
                return HTTPResponse(statusCode: 200, url: req.url, body: json)
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 0}"#.data(using: .utf8)!)
        }

        let client = AnixClient(token: "tok-col", transport: mock)
        let release = try await client.randomCollectionRelease(collectionId: 42, extendedMode: true)
        XCTAssertEqual(release.id, 777)
        XCTAssertEqual(release.titleRu, "Случайный тайтл")

        let comments = try await client.collectionComments(collectionId: 42, page: 0, sort: .popular)
        XCTAssertEqual(comments.content.count, 1)
        XCTAssertEqual(comments.content.first?.id, 301)
        XCTAssertEqual(comments.content.first?.message, "Топ подборка!")

        let firstReq = try XCTUnwrap(mock.requests.first)
        XCTAssertEqual(firstReq.method, "GET")
        XCTAssertEqual(firstReq.url.path, "/release/collection/42/random")
        XCTAssertTrue(firstReq.url.query?.contains("extended_mode=true") ?? false)

        let secondReq = try XCTUnwrap(mock.requests.dropFirst().first)
        XCTAssertEqual(secondReq.method, "GET")
        XCTAssertEqual(secondReq.url.path, "/collection/comment/all/42/0")
        XCTAssertTrue(secondReq.url.query?.contains("sort=\(CommentSortType.popular.rawValue)") ?? false)
    }

    func testFeedMediaBlocksPopularCommentDateQueryAndSubscribe() async throws {
        let json = """
        {
          "id": 99,
          "creation_date": 1730001000,
          "comment_count": 3,
          "repost_count": 0,
          "vote_count": 11,
          "vote": 0,
          "is_pinned": false,
          "is_signed": true,
          "author": { "id": 5, "login": "MaKwelly" },
          "channel": { "id": 12, "title": "База данных", "avatar": "https://img/db.jpg", "is_subscribed": false, "recent_article_count": 2 },
          "popular_comment": {
            "id": 501,
            "message": "Жинка",
            "vote_count": 7,
            "timestamp": 1730001200,
            "profile": { "id": 8, "login": "fan", "avatar": "https://img/fan.jpg" }
          },
          "payload": {
            "blocks": [
              { "id": "p1", "type": "paragraph", "data": { "text": "Йоруичи Шихоин — <a href=\\"https://anixart.tv\\">Блич</a>." } },
              { "id": "d1", "type": "delimiter", "data": {} },
              { "id": "m1", "type": "media", "data": { "items": [ { "url": "https://img/yoruichi.jpg", "width": 800, "height": 1000 } ] } }
            ]
          }
        }
        """.data(using: .utf8)!

        let article = try JSONDecoder().decode(FeedArticle.self, from: json)
        XCTAssertTrue(article.isSigned)
        XCTAssertEqual(article.author?.login, "MaKwelly")
        XCTAssertEqual(article.channel?.recentArticleCount, 2)
        XCTAssertEqual(article.popularComment?.message, "Жинка")
        XCTAssertEqual(article.previewImage, "https://img/yoruichi.jpg")
        XCTAssertEqual(article.blocks[1].type, "delimiter")
        XCTAssertEqual(article.blocks[2].imageAspectRatio ?? 0, 0.8, accuracy: 0.001)

        let liked = article.applyingVote(.like)
        XCTAssertEqual(liked.vote, 2)
        XCTAssertEqual(liked.voteCount, 12)

        let mock = MockHTTPTransport { req in
            if req.url.path == "/feed/all/0" {
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code":0,"content":[],"total_count":0,"total_page_count":0,"current_page":0}"#.data(using: .utf8)!)
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code":0}"#.data(using: .utf8)!)
        }

        let client = AnixClient(token: "tok-feed", transport: mock)
        _ = try await client.feedArticles(page: 0, latestOnly: false, date: .latest)
        try await client.subscribeChannel(channelId: 12)

        let feedReq = try XCTUnwrap(mock.requests.first)
        XCTAssertEqual(feedReq.method, "GET")
        XCTAssertEqual(feedReq.url.path, "/feed/all/0")
        XCTAssertTrue(feedReq.url.query?.contains("date=0") ?? false)

        let subReq = try XCTUnwrap(mock.requests.dropFirst().first)
        XCTAssertEqual(subReq.method, "POST")
        XCTAssertEqual(subReq.url.path, "/channel/subscribe/12")
    }

    func testRandomFavoriteAndProfileListRelease() async throws {
        let mock = MockHTTPTransport { req in
            if req.url.path == "/release/random/favorite" {
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code":0,"release":{"id":101,"title_ru":"Fav"}}"#.data(using: .utf8)!)
            }
            if req.url.path == "/release/random/profile/list/77/1" {
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code":0,"release":{"id":202,"title_ru":"Watching"}}"#.data(using: .utf8)!)
            }
            return HTTPResponse(statusCode: 404, url: req.url, body: #"{"code":1}"#.data(using: .utf8)!)
        }

        let client = AnixClient(token: "tok-bm", transport: mock)
        let fav = try await client.randomFavoriteRelease(extendedMode: true)
        XCTAssertEqual(fav.id, 101)

        let watching = try await client.randomProfileListRelease(profileId: 77, status: .watching, extendedMode: true)
        XCTAssertEqual(watching.id, 202)

        let firstReq = try XCTUnwrap(mock.requests.first)
        XCTAssertEqual(firstReq.method, "GET")
        XCTAssertEqual(firstReq.url.path, "/release/random/favorite")
        XCTAssertTrue(firstReq.url.query?.contains("extended_mode=true") ?? false)

        let secondReq = try XCTUnwrap(mock.requests.dropFirst().first)
        XCTAssertEqual(secondReq.method, "GET")
        XCTAssertEqual(secondReq.url.path, "/release/random/profile/list/77/1")
        XCTAssertTrue(secondReq.url.query?.contains("extended_mode=true") ?? false)
    }

    func testCommentPerDayCountAndCollectionReleaseCountDecoding() throws {
        let releaseJSON = #"{"id":10,"title_ru":"Test","comment_count":500,"comment_per_day_count":146}"#.data(using: .utf8)!
        let release = try JSONDecoder().decode(Release.self, from: releaseJSON)
        XCTAssertEqual(release.commentCount, 500)
        XCTAssertEqual(release.commentPerDayCount, 146)

        let colJSON = #"{"id":20,"title":"Романтика","favorites_count":15,"comment_count":5,"release_count":95}"#.data(using: .utf8)!
        let col = try JSONDecoder().decode(AnimeCollection.self, from: colJSON)
        XCTAssertEqual(col.favoritesCount, 15)
        XCTAssertEqual(col.commentCount, 5)
        XCTAssertEqual(col.releaseCount, 95)

        let colFallbackJSON = #"{"id":21,"title":"Без счётчика","releases":[{"id":1},{"id":2}]}"#.data(using: .utf8)!
        let colFallback = try JSONDecoder().decode(AnimeCollection.self, from: colFallbackJSON)
        XCTAssertEqual(colFallback.releaseCount, 2)
    }

    func testReleaseVideoItemRichDecodingAndFavoriteAPIs() async throws {
        let videoObjJSON = """
        {
          "id": 55,
          "title": "Тизер (Crunchyroll) Sub",
          "image": "https://img/teaser.jpg",
          "url": "https://youtu.be/abc",
          "timestamp": 1732262460,
          "is_favorite": true,
          "profile": { "id": 1, "login": "Anixart" },
          "category": { "id": 1, "name": "Трейлеры" },
          "hosting": { "id": 2, "name": "YouTube" },
          "release": { "id": 999, "title_ru": "Чёрный Клевер 2" }
        }
        """.data(using: .utf8)!
        let v1 = try JSONDecoder().decode(ReleaseVideoItem.self, from: videoObjJSON)
        XCTAssertEqual(v1.id, 55)
        XCTAssertEqual(v1.timestamp, 1732262460)
        XCTAssertEqual(v1.authorLogin, "Anixart")
        XCTAssertEqual(v1.categoryName, "Трейлеры")
        XCTAssertEqual(v1.hostingName, "YouTube")
        XCTAssertEqual(v1.releaseId, 999)
        XCTAssertEqual(v1.releaseTitle, "Чёрный Клевер 2")
        XCTAssertTrue(v1.isFavorite)
        XCTAssertFalse(v1.updatingFavorite(false).isFavorite)

        let videoIntRelJSON = #"{"id":56,"title":"PV1","release":777,"is_favorite":false}"#.data(using: .utf8)!
        let v2 = try JSONDecoder().decode(ReleaseVideoItem.self, from: videoIntRelJSON)
        XCTAssertEqual(v2.releaseId, 777)
        XCTAssertFalse(v2.isFavorite)

        let mock = MockHTTPTransport { req in
            if req.url.path == "/releaseVideoFavorite/all/42/0" {
                let body = #"{"code":0,"content":[{"id":55,"title":"Тизер","is_favorite":true}],"total_count":1,"total_page_count":1,"current_page":0}"#.data(using: .utf8)!
                return HTTPResponse(statusCode: 200, url: req.url, body: body)
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code":0}"#.data(using: .utf8)!)
        }

        let client = AnixClient(token: "tok-vid", transport: mock)
        let favList = try await client.profileFavoriteVideos(profileId: 42, page: 0)
        XCTAssertEqual(favList.content.count, 1)
        try await client.addFavoriteReleaseVideo(videoId: 55)
        try await client.removeFavoriteReleaseVideo(videoId: 55)

        XCTAssertEqual(mock.requests.map { $0.url.path }, [
            "/releaseVideoFavorite/all/42/0",
            "/releaseVideoFavorite/add/55",
            "/releaseVideoFavorite/delete/55",
        ])
        XCTAssertTrue(mock.requests.allSatisfy { $0.method == "GET" })
    }

    func testChannelBlogCoverAndAnimationsDecoding() async throws {
        let mock = MockHTTPTransport { req in
            let body = """
            {
              "code": 0,
              "channel": {
                "id": 88,
                "title": "Блог",
                "cover": "https://s.anixsekai.com/covers/88.jpg",
                "cover_animation": "https://s.anixsekai.com/covers/88.mp4",
                "avatar_animation": "https://s.anixsekai.com/avatars/88.webm",
                "is_blog": true,
                "blog_profile_id": 42
              }
            }
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: body)
        }

        let client = AnixClient(token: "tok-blog", transport: mock)
        let res = try await client.channelBlog(profileId: 42)
        XCTAssertEqual(mock.requests.first?.method, "GET")
        XCTAssertEqual(mock.requests.first?.url.path, "/channel/blog/42")
        XCTAssertEqual(res.channel?.cover, "https://s.anixsekai.com/covers/88.jpg")
        XCTAssertEqual(res.channel?.coverAnimation, "https://s.anixsekai.com/covers/88.mp4")
        XCTAssertEqual(res.channel?.avatarAnimation, "https://s.anixsekai.com/avatars/88.webm")
    }

    func testFriendStatusAcceptedCodesAndErrorCodes() async throws {
        let mock = MockHTTPTransport { req in
            switch req.url.path {
            case "/profile/friend/request/send/10":
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 2, "friend_status": 2}"#.data(using: .utf8)!)
            case "/profile/friend/request/send/11":
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 3, "friend_status": 0}"#.data(using: .utf8)!)
            case "/profile/friend/request/send/12":
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 8}"#.data(using: .utf8)!)
            case "/profile/friend/request/remove/10":
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 3, "friend_status": null}"#.data(using: .utf8)!)
            case "/profile/friend/request/remove/11":
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 2, "friend_status": null}"#.data(using: .utf8)!)
            default:
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 0}"#.data(using: .utf8)!)
            }
        }

        let client = AnixClient(token: "tok-fr", transport: mock)
        let accepted = try await client.sendFriendRequest(profileId: 10)
        XCTAssertEqual(accepted.code, 2)
        XCTAssertEqual(accepted.friendStatus, 2)

        let sent = try await client.sendFriendRequest(profileId: 11)
        XCTAssertEqual(sent.code, 3)
        XCTAssertEqual(sent.friendStatus, 0)

        let removed = try await client.removeFriend(profileId: 10)
        XCTAssertEqual(removed.code, 3)
        XCTAssertNil(removed.friendStatus)

        let canceled = try await client.removeFriend(profileId: 11)
        XCTAssertEqual(canceled.code, 2)
        XCTAssertNil(canceled.friendStatus)

        do {
            _ = try await client.sendFriendRequest(profileId: 12)
            XCTFail("Expected code 8 to throw")
        } catch let AnixError.apiError(code, _, message) {
            XCTAssertEqual(code, 8)
            XCTAssertTrue(message.contains("ограничил"))
        }
    }

    func testProfileThemeSocialPrivacyChannelNotificationsAndFriendAuthorFields() async throws {
        let profileJSON = """
        {
          "id": 7,
          "login": "tester",
          "is_social_hidden": false,
          "is_friend_requests_disallowed": true,
          "theme_enabled": true,
          "theme_gradient_start_color": "#2A1F3D",
          "theme_gradient_end_color": "#18181A",
          "theme_gradient_angle": "DIAGONAL_TL_BR",
          "theme_icon_res_name": "heart",
          "theme_icon_url": "https://s.anixsekai.com/themes/icon.png",
          "theme_icon_color": "#FF66AA",
          "theme_icon_alpha": 0.16,
          "theme_icon_density": "SPARSE",
          "theme_icon_size": "LARGE",
          "theme_animation_enabled": true,
          "theme_animation_speed": "SLOW",
          "theme_background_mode": "COVER",
          "theme_background_url": "https://s.anixsekai.com/themes/bg.jpg",
          "theme_background_alpha": 0.25,
          "vk_page": "durov",
          "tg_page": "anixart"
        }
        """.data(using: .utf8)!
        let profile = try JSONDecoder().decode(Profile.self, from: profileJSON)
        XCTAssertTrue(profile.isFriendRequestsDisallowed)
        XCTAssertFalse(profile.isSocialHidden)
        XCTAssertTrue(profile.themeEnabled)
        XCTAssertEqual(profile.themeGradientAngle, "DIAGONAL_TL_BR")
        XCTAssertEqual(profile.themeIconUrl, "https://s.anixsekai.com/themes/icon.png")
        XCTAssertEqual(profile.themeIconDensity, "SPARSE")
        XCTAssertEqual(profile.themeIconSize, "LARGE")
        XCTAssertTrue(profile.themeAnimationEnabled)
        XCTAssertEqual(profile.resolvedCoverURL, "")
        XCTAssertTrue(profile.hasSocialContacts)

        let authorJSON = #"{"id": 9, "login": "friend", "friend_count": 418, "is_online": true}"#.data(using: .utf8)!
        let author = try JSONDecoder().decode(CommentAuthor.self, from: authorJSON)
        XCTAssertEqual(author.friendCount, 418)
        XCTAssertTrue(author.isOnline)

        let channelJSON = #"{"id": 88, "title": "Блог", "is_notifications_enabled": true, "is_muted": false}"#.data(using: .utf8)!
        let channel = try JSONDecoder().decode(FeedChannel.self, from: channelJSON)
        XCTAssertTrue(channel.isNotificationsEnabled)
        XCTAssertFalse(channel.updatingNotifications(false).isNotificationsEnabled)

        let mock = MockHTTPTransport { req in
            if req.url.path == "/profile/social/7" {
                return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 0, "vk_page": "vkuser", "tg_page": "@tguser", "discord_page": "disc#1234"}"#.data(using: .utf8)!)
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: #"{"code": 0}"#.data(using: .utf8)!)
        }
        let client = AnixClient(token: "tok", transport: mock)
        let social = try await client.profileSocial(profileId: 7)
        XCTAssertEqual(social.vkPage, "vkuser")
        XCTAssertEqual(social.tgPage, "@tguser")
        XCTAssertEqual(social.discordPage, "disc#1234")

        try await client.enableChannelNotifications(channelId: 88)
        try await client.disableChannelNotifications(channelId: 88)
        XCTAssertEqual(mock.requests.map { "\($0.method) \($0.url.path)" }, [
            "GET /profile/social/7",
            "POST /channel/notifications/enable/88",
            "POST /channel/notifications/disable/88",
        ])
    }

    func testCustomMyTabSettingsRoundTripAndEpisodesFilterCount() throws {
        var filter = FilterRequest(episodesFrom: 12, episodesTo: 24, genres: ["Экшен"])
        XCTAssertEqual(filter.activeFilterCount, 2)
        filter.episodesFrom = nil
        XCTAssertEqual(filter.activeFilterCount, 2)
        filter.episodesTo = nil
        XCTAssertEqual(filter.activeFilterCount, 1)

        let settings = AppSettings(
            customMyTabFilter: FilterRequest(episodesFrom: 1, episodesTo: 12, sort: .gradeDesc, genres: ["Драма"]),
            customMyTabTitle: "Короткие драмы"
        )
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(decoded.customMyTabTitle, "Короткие драмы")
        XCTAssertEqual(decoded.customMyTabFilter?.episodesFrom, 1)
        XCTAssertEqual(decoded.customMyTabFilter?.episodesTo, 12)
        XCTAssertEqual(decoded.customMyTabFilter?.genres, ["Драма"])
    }

    func testChannelManagementModelsEncodingAndErrors() throws {
        let chJSON = """
        {
          "code": 0,
          "suggestion_count": 3,
          "channel": {
            "id": 42,
            "title": "Мой канал",
            "description": "Описание",
            "permission": 2,
            "is_creator": true,
            "is_administrator_or_higher": true,
            "is_commenting_enabled": false,
            "is_article_suggestion_enabled": true,
            "is_deleted": false
          }
        }
        """.data(using: .utf8)!
        let res = try JSONDecoder().decode(ChannelResponse.self, from: chJSON)
        XCTAssertEqual(res.suggestionCount, 3)
        let ch = try XCTUnwrap(res.channel)
        XCTAssertTrue(ch.canManageChannel)
        XCTAssertTrue(ch.isChannelCreator)
        XCTAssertFalse(ch.isCommentingEnabled)
        XCTAssertTrue(ch.isArticleSuggestionEnabled)
        XCTAssertTrue(ch.updatingMuted(true).isMuted)

        let createReq = ChannelCreateEditRequest(
            title: "Новый канал",
            description: "Тестовое описание",
            isCommentingEnabled: true,
            isArticleSuggestionEnabled: false
        )
        let createData = try JSONEncoder().encode(createReq)
        let createObj = try JSONSerialization.jsonObject(with: createData) as? [String: Any]
        XCTAssertEqual(createObj?["title"] as? String, "Новый канал")
        XCTAssertEqual(createObj?["is_commenting_enabled"] as? Bool, true)
        XCTAssertEqual(createObj?["is_article_suggestion_enabled"] as? Bool, false)

        let payload = ArticlePayloadInput(blocks: [
            .header(id: "h1", text: "Заголовок", level: 2),
            .paragraph(id: "p1", text: "Привет, мир!"),
            .quote(id: "q1", text: "Цитата", caption: "Автор"),
            .media(id: "m1", items: [ArticleUploadedImage(id: "img1", url: "https://img/1.jpg", width: 800, height: 600)]),
        ], time: 1700000000000)
        let articleReq = ArticleCreateEditRequest(isSigned: true, payload: payload)
        let articleData = try JSONEncoder().encode(articleReq)
        let articleObj = try JSONSerialization.jsonObject(with: articleData) as? [String: Any]
        XCTAssertEqual(articleObj?["is_signed"] as? Bool, true)
        let payloadObj = articleObj?["payload"] as? [String: Any]
        XCTAssertEqual(payloadObj?["block_count"] as? Int, 4)
        let blocks = payloadObj?["blocks"] as? [[String: Any]]
        XCTAssertEqual(blocks?.count, 4)
        XCTAssertEqual(blocks?.first?["type"] as? String, "header")
        XCTAssertEqual(blocks?.last?["type"] as? String, "media")

        XCTAssertEqual(AnixError.message(forCode: 2, path: "/channel/create"), "Название канала — от 5 до 60 символов")
        XCTAssertEqual(AnixError.message(forCode: 4, path: "/channel/create"), "Вы превысили допустимый еженедельный лимит по созданию каналов")
        XCTAssertEqual(AnixError.message(forCode: 3, path: "/channel/delete/1"), "Нет прав на управление этим каналом")
        XCTAssertEqual(AnixError.message(forCode: 3, path: "/channel/1/editor/available"), "Вы превысили дневной лимит публикаций")
        XCTAssertEqual(AnixError.message(forCode: 10, path: "/article/create/1"), "Вы заблокированы в этом канале")
    }

    func testAccountSettingsAndHealthModelsDecoding() throws {
        let loginInfoJSON = """
        {
          "code": 0,
          "login": "old_nick",
          "avatar": "https://img/a.jpg",
          "is_change_avaliable": false,
          "last_change_at": 1700000000,
          "next_change_avaliable_at": 1702592000
        }
        """.data(using: .utf8)!
        let loginInfo = try JSONDecoder().decode(ProfileLoginInfoResponse.self, from: loginInfoJSON)
        XCTAssertFalse(loginInfo.isChangeAvailable)
        XCTAssertEqual(loginInfo.lastChangeAt, 1700000000)
        XCTAssertEqual(loginInfo.nextChangeAvailableAt, 1702592000)

        let changeLoginJSON = #"{"code":3,"suggested_logins":["nick_1","nick_2"]}"#.data(using: .utf8)!
        let changeLogin = try JSONDecoder().decode(ChangeLoginResponse.self, from: changeLoginJSON)
        XCTAssertEqual(changeLogin.code, 3)
        XCTAssertEqual(changeLogin.suggestedLogins, ["nick_1", "nick_2"])

        let emailJSON = #"{"code":0,"hash":"abc123","timestamp_expires":1700000900}"#.data(using: .utf8)!
        let email = try JSONDecoder().decode(ChangeEmailResponse.self, from: emailJSON)
        XCTAssertEqual(email.hash, "abc123")
        XCTAssertEqual(email.timestampExpires, 1700000900)

        let passJSON = #"{"code":0,"token":"new-tok"}"#.data(using: .utf8)!
        let pass = try JSONDecoder().decode(ChangePasswordResponse.self, from: passJSON)
        XCTAssertEqual(pass.token, "new-tok")

        let healthJSON = """
        {
          "code": 0,
          "ban_count": 2,
          "ban_for_3_month_count": 1,
          "last_ban_timestamp": 1700000000,
          "last_ban_expires": 1700086400,
          "blog_suspension_expires": 1800000000,
          "blog_mute_expires": 0
        }
        """.data(using: .utf8)!
        let health = try JSONDecoder().decode(ProfileHealthStatusResponse.self, from: healthJSON)
        XCTAssertEqual(health.banCount, 2)
        XCTAssertEqual(health.banFor3MonthCount, 1)
        XCTAssertFalse(health.isBanned(now: 1750000000))
        XCTAssertTrue(health.isBlogSuspended(now: 1750000000))
        XCTAssertFalse(health.isBlogMuted(now: 1750000000))
        XCTAssertTrue(health.hasAnyActiveRestriction(now: 1750000000))

        let enforcementArrayJSON = """
        [
          {
            "id": 11,
            "type": "profile_ban",
            "reason": "Спам",
            "creation_timestamp": 1700000000,
            "appeal_type": "MESSAGE",
            "appeal_status": "NOT_SUBMITTED",
            "appeal_expires_timestamp": 2000000000,
            "is_revoked": false
          }
        ]
        """.data(using: .utf8)!
        let rawPage = try JSONDecoder().decode(ProfileEnforcementPage.self, from: enforcementArrayJSON)
        XCTAssertEqual(rawPage.items.count, 1)
        XCTAssertEqual(rawPage.items[0].typeTitle, "Блокировка аккаунта")
        XCTAssertTrue(rawPage.items[0].canAppeal)

        let enforcementWrappedJSON = """
        {
          "code": 0,
          "current_page": 0,
          "total_page_count": 1,
          "content": [
            {
              "id": 12,
              "type": "article_edit",
              "reason": "Нарушение",
              "creation_timestamp": 1700000000,
              "appeal_type": "NOT_AVAILABLE",
              "appeal_status": "UNKNOWN",
              "is_revoked": true
            }
          ]
        }
        """.data(using: .utf8)!
        let wrappedPage = try JSONDecoder().decode(ProfileEnforcementPage.self, from: enforcementWrappedJSON)
        XCTAssertEqual(wrappedPage.items.count, 1)
        XCTAssertEqual(wrappedPage.items[0].typeTitle, "Модерация записи")
        XCTAssertFalse(wrappedPage.items[0].canAppeal)

        XCTAssertEqual(AnixError.message(forCode: 3, path: "/profile/preference/login/change"), "Этот никнейм уже занят")
        XCTAssertEqual(AnixError.message(forCode: 2, path: "/profile/preference/email/change"), "Неверный текущий пароль")
        XCTAssertEqual(AnixError.message(forCode: 3, path: "/profile/preference/email/verify"), "Неверный код подтверждения")
        XCTAssertEqual(AnixError.message(forCode: 3, path: "/profile/preference/password/change"), "Неверный текущий пароль")
    }
}
