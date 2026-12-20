# Official Anixart v11 — 1-to-1 iOS SwiftUI Specification

This spec is extracted **directly** from the decoded official `anixart-v11.apk` resources and user screenshots (`media_1797690266172_40972211.jpg` = Home, `media_1797690274764_984a3a86.jpg` = Release page).

**Decoded APK Resources**: `C:\Users\dmitry\.gemini\antigravity\brain\ab11298f-2705-4184-a19e-c78b86441399\scratch\anixart-v11-res`
**Target Platform**: **iOS 16.0+**, Swift 5.9, SwiftUI.
**STRICT RULE**: Do NOT use iOS 17+ APIs (`@Observable`, `ContentUnavailableView`, `.scrollPosition`, `.containerRelativeFrame`, `.symbolEffect`, `.sensoryFeedback`, 0-arg or 2-arg `.onChange`). Always use `ObservableObject`/`@Published`, `@StateObject`/`@ObservedObject`/`@EnvironmentObject`, and 1-arg `.onChange(of:) { newValue in }`. For wrapping chips, use iOS 16 `Layout` protocol (never escaping closures capturing non-escaping `@ViewBuilder`).

---

## 1. Exact Design Tokens (`values-night/colors.xml` & `values/dimens.xml`)

| Token | Dark Hex | Usage |
|---|---|---|
| `screenBackground` | `#121212` | All screens |
| `surfaceCard` | `#252525` | Floating bottom dock, Search FAB, floating pill tabs bar, settings rows |
| `surfaceCardAlpha` | `#E6252525` | Translucent floating bars (with ultraThinMaterial dark backing) |
| `surfaceBlock` | `#0DFFFFFF` | Subtle embedded cards/containers |
| `indicatorActive` | `#494458` | Active bottom dock tab pill, active floating tab pill, watched episode card, FAB fill |
| `indicatorLabelActive` | `#E8DEF7` | Active tab icon & text |
| `indicatorInactive` | `#9E9E9E` | Inactive tab icon & text |
| `border` | `#1AFFFFFF` | Hairline 1pt borders on posters, pills, floating dock |
| `separator` | `#26FFFFFF` | Vertical dividers in Release 3-column facts row |
| `primaryText` | `#FFFFFF` / `#E0E0E0` | Titles & main text |
| `secondaryText` | `#9E9E9E` / `#BDBDBD` | Metadata, subtitles, timestamps |
| `tertiaryText` | `#757575` | Hints & muted labels |
| `watchButtonBg` | `#EAEAEA` | White/light `▶ Смотреть` capsule pill |
| `watchButtonFg` | `#121212` | Black play triangle & text on watch button |
| `watchStripBg` | `#1AE0E0E0` | Dark caption strip attached below `▶ Смотреть` |
| `favoriteGold` | `#F2C46D` | Active favorite heart/star accent |
| `votePositive` | `#70A873` | Positive comment score |
| `voteNegative` | `#C24F4E` | Negative comment score |
| `badgeRed` | `#F04E5C` | Unread notification count badge |
| `spoilerBg` | `#1E1D22` | Hidden spoiler box in comments |

### Bookmark Status Colors (`release_status_*` & `release_tile_list_*`)
- **Смотрю (1)**: Bubble `#2D6E35` (white text); Tile fill `#3D70A873`, icon `#A9D8AB`, label `#C9E8CA`
- **В планах (2)**: Bubble `#7E3E88` (white text); Tile fill `#3DA770AC`, icon `#DDB3E0`, label `#EBCFEE`
- **Просмотрено (3)**: Bubble `#3E4D9E` (white text); Tile fill `#3D6974AD`, icon `#B8C0EC`, label `#D3D9F6`
- **Отложено (4)**: Bubble `#E0A93A` (dark text `#2B1F00`); Tile fill `#3DDB9D39`, icon `#F2C46D`, label `#F8DDA6`
- **Брошено (5)**: Bubble `#A83434` (white text); Tile fill `#3DC24F4E`, icon `#F2A7A5`, label `#F8CAC9`

### Official Pink Cat Logo (`res/drawable/logo.xml` + `$logo_new__0/1/2.xml`)
Implement `AnixartLogoView` drawing the exact 512×512 vector SVG paths from `res/drawable/logo.xml`:
- Face path gradient: `start(105.99, 69.7) -> end(357.11, 504.65)`, stops `#FDAA77 (0.0)`, `#FF5A67 (0.5)`, `#FA2961 (1.0)`.
- Left ear gradient: `start(40.85, 12.81) -> end(95.78, 107.95)`, stops `#646469 -> #26262B`.
- Right ear gradient: `start(471.89, 12.81) -> end(416.96, 107.95)`, stops `#646469 -> #26262B`.

---

## 2. Navigation Shell (`activity_main.xml`, `menu/bottom.xml`, `include_main_header.xml`)

### Floating Bottom Dock + Separate Circular Search FAB
DO NOT use a standard full-width `TabView` or iOS bottom bar! Build a custom floating overlay pinned to the bottom safe area (`paddingHorizontal: 14`, `paddingBottom: 8`):
- **Left/Center Capsule Dock**: height `56pt`, `cornerRadius: 28pt`, fill `#E6252525` over dark blur, `1pt` `#1AFFFFFF` rim, soft shadow (`radius: 10, y: 4`). Inner padding `4pt`.
  - Contains the **4 `RootTab` items**:
    1. `.home` (**Главная**, `house` / `house.fill`)
    2. `.discover` (**Обзор**, `safari` / `safari.fill`)
    3. `.bookmarks` (**Закладки**, `bookmark` / `bookmark.fill`)
    4. `.feed` (**Лента**, `rectangle.stack` / `rectangle.stack.fill`)
  - **CRITICAL BEHAVIOR** (see screenshot 3!):
    - **Active tab**: expands inside a `#494458` capsule pill (`height: 48pt`, animated with `matchedGeometryEffect`), displaying **BOTH filled icon + label (`#E8DEF7`, 14pt Medium)**.
    - **Inactive tabs**: compact circle/slot displaying **icon ONLY (`#9E9E9E`)**, NO label!
- **Right Separate Search FAB**: `spacing: 10pt` from the dock. A `56×56pt` circular button (`#E6252525` over dark blur, `1pt` `#1AFFFFFF` rim, shadow) with `magnifyingglass` icon (`#E0E0E0`). Tapping sets `appState.showSearchModal = true`.
- Make sure scrollable screens have bottom content inset (~`96pt`) so content scrolls behind the floating dock cleanly!
- When pushing `ReleaseDetailView`, `CommentsView`, `RepliesView`, `EpisodesView`, `CollectionDetailView`, hide the floating dock smoothly so detail views have full vertical space (or fade out when navigation path depth > 0).

### Shared Top Header (`MainHeaderBar`, matching `include_main_header.xml`)
Shown at the top of `HomeView`, `DiscoverView`, `BookmarksView`, `FeedView`:
- Height `52pt`, horizontal padding `12pt`, background `#121212` (subtle opacity when scrolled).
- Left: `AnixartLogoView` (`32×32pt` inside `40×40pt` tap area; tapping resets tab or scrolls top).
- Optional Center pill (when `appState.watchProgress.first` exists and `!appState.hideContinueWatchingBanner`): compact capsule showing `28×28` rounded poster, 1-line truncated title + episode number, small play circle (resumes player via `appState.resumeWatchProgress`), and `×` close button (`hideContinueWatchingBanner = true`).
- Right cluster (`spacing: 4pt`):
  - **Settings gear** (`gearshape`, `40×40` hit area) → `appState.showSettingsSheet = true`
  - **Notifications bell** (`bell`, `40×40` hit area) with red pill count badge (`unreadNotificationsCount` when > 0, `minWidth: 18, height: 18`, `#F04E5C` fill) → `appState.showNotificationsSheet = true`
  - **Profile avatar** (`32×32` circular `CachedAsyncImage` of `appState.currentProfile?.avatar`, fallback `person.crop.circle.fill`) → `appState.showProfileSheet = true`

Attach `.sheet` / `.fullScreenCover` hosts on `RootView` for:
- `appState.showSearchModal` → `NavigationStack { SearchView() }`
- `appState.showNotificationsSheet` → `NavigationStack { NotificationsView() }`
- `appState.showSettingsSheet` → `NavigationStack { SettingsView() }`
- `appState.showProfileSheet` → `NavigationStack { ProfileView() }`
- `appState.showAuthSheet` → `AuthView()`
- `appState.activePlayerSession` → `VideoPlayerView(context:)`

---

## 3. Core Reusable Components

### `FloatingTabsBar` (`fragment_tabs.xml`, `fragment_bookmark_tabs.xml`, `fragment_feed_tabs.xml`)
- Capsule container (`height: 40pt`, `cornerRadius: 20pt`, fill `#252525`, `1pt` `#1AFFFFFF` rim, inner padding `4pt`, horizontal margin `16pt`).
- Optional leading icon button (`32×32pt`, e.g., `slider.horizontal.3` on Home for Filter / `Моя вкладка`, or sort icon on Bookmarks).
- Horizontally scrollable pill tabs (`ScrollView(.horizontal)` + `ScrollViewReader` to center active pill).
- Active tab: `#494458` capsule fill, `#E8DEF7` 14pt Medium text, horizontal padding `14pt`.
- Inactive tab: clear background, `#9E9E9E` 14pt Medium text, horizontal padding `12pt`.

### `ReleaseCardView` (`item_release_card.xml`) — Official Screenshot 3 Style!
- Clean **2:3 poster** (`cornerRadius: 16pt`, `1pt` `#1AFFFFFF` stroke border).
- **NO star/rating chip overlaid on the poster image!**
- If `release.bookmarkType != nil`: centered status bubble overlapping the bottom edge of the poster (`offset(y: 0)` / overlapping `-10pt`, `height: 20pt`, colored per status color, `11pt` Semibold label).
- Below poster (`8pt` spacing, add a bit more if status bubble is shown):
  - Title: `14pt` Medium `#FFFFFF`, `lineLimit(2)`, leading-aligned, fixed height for neat grid alignment.
  - Subtitle: `13pt` Regular `#9E9E9E`, 1 line, **bullet `·`, NO star icon!**
    - Examples:
      - Finished with grade: `12 эп · 4.7`
      - Airing with known total: `11 из 12 эп · 4.6`
      - Airing with unknown total: `11 из ? эп · 4.6`
      - Announced with year/season: `осень 2027 г.` or `скоро`
    - Optional tiny gold star (`star.fill`, `10pt`, `#F2C46D`) trailing only when `release.isFavorite`.

### `CommentRowView` (`item_comment.xml`)
- Horizontal layout with `42×42` circular avatar on left (`12pt` gap).
- Header line: bold nickname (`14pt`, `#FFFFFF`), optional verified checkmark (`checkmark.seal.fill`, blue) / sponsor badge, optional small badge chip, relative Russian date (`2 ч. назад`, `15 дек.`), trailing `⋮` Menu (`Копировать`, plus `Редактировать` / `Удалить` if `comment.profile.id == appState.currentProfile?.id`).
- Body:
  - If `comment.isDeleted`: muted italic *"Комментарий удалён"*.
  - If `comment.isSpoiler && !isRevealed`: dark rounded spoiler box (`#1E1D22`, radius `12pt`, border `#1AFFFFFF`) displaying *"Комментарий содержит спойлер"* + *"Показать"* button; tapping reveals the message.
  - Otherwise: regular text (`14.5pt`, `#E0E0E0`, `lineSpacing(2)`).
- Footer action row:
  - Left: `Ответить` button (`13pt` Medium `#9E9E9E`).
  - Right: vote cluster — `chevron.down` (downvote, red tint when `vote == 1`), score number (`voteCount`, green `#70A873` if > 0, red `#C24F4E` if < 0, `#9E9E9E` if 0), `chevron.up` (upvote, green tint when `vote == 2`).
- Replies link: if `comment.replyCount > 0`, show subtle curved thread connector + `"Показать ответы (\(count)) ›"` button (`13pt` Medium `#E8DEF7`).

### `CommentComposerBar` (`item_release_comment_input.xml`)
- Sticky bottom bar above keyboard (`#1A1A1A`, top `1pt` `#1AFFFFFF` divider).
- Optional replying banner (`"Ответ @login"` + `×` cancel).
- Expanding `TextField` (`axis: .vertical`, `lineLimit(1...5)`, placeholder `"Ваш комментарий..."`).
- Action row: left **`Спойлер`** toggle pill (`eye.slash` icon, highlights `#494458`/`#E8DEF7` when active), right **Send** button (`paperplane.fill` / `ProgressView`).

---

## 4. Screen-by-Screen Specs

### 4.1 `HomeView` (Official Screenshot 3 + `fragment_tabs.xml`)
- `MainHeaderBar` at top.
- `FloatingTabsBar` with leading filter button (`slider.horizontal.3`) and `HomeTabPreset.allCases`:
  `Моя вкладка`, `Аниме`, `Дунхуа`, `Последнее`, `Онгоинги`, `Анонсы`, `Завершённые`, `Фильмы`.
- Tapping the leading filter button opens `FiltersSheetView` allowing user to apply/save custom filter to **"Моя вкладка"** (`appState.updateCustomMyTabFilter`).
- **3-column grid** (`LazyVGrid` with 3 `.flexible()` columns, `spacing: 10`, horizontal padding `16pt`, vertical spacing `14pt`) of `ReleaseCardView`.
- Infinite scroll pagination (`filterReleases`), pull-to-refresh, shimmer skeleton grid on initial load.
- Tab switching preserves scroll/state or smoothly reloads.

### 4.2 `DiscoverView` (`fragment_discover.xml` + `discover_*.xml`)
- `MainHeaderBar` at top.
- Vertical `ScrollView`:
  1. **Интересное** (`discover_interesting.xml`): horizontal snapping carousel of **16:9 wide banner cards** (`width ~ 310pt`, `cornerRadius: 16pt`, `1pt` rim), with **title (1 line) & description (2 lines) BELOW the card image**! (Not overlaid on top of image.)
  2. **Super Menu** (`discover_super_menu.xml`): horizontal row of 5 rounded-square shortcut tiles (`48×48pt`, `cornerRadius: 14pt`, fill `#252525`, icon `#E8DEF7`, `11pt` caption below):
     - `Расписание` (`calendar`) → `ScheduleView`
     - `Коллекции` (`rectangle.stack`) → switches to `.feed` tab
     - `Фильтр` (`slider.horizontal.3`) → `FiltersSheetView`
     - `Случайное` (`dice`) → calls `client.randomRelease()` & pushes `ReleaseDetailView`
     - `Топ` (`flame`) → pushes filtered popular list
  3. **Сейчас смотрят** (`discover_watching_now.xml`): section header with `›` chevron + horizontal carousel of `ReleaseCardView` (`width: 112pt`).
  4. **Обсуждаемые** (`discover_discussing.xml`): section header + horizontal carousel.
  5. **Коллекции недели** (`discover_collections_week.xml`): stacked-cover small collection cards (`width: 156pt`, layered card stack illusion behind main 16:9/4:3 cover, title, favorite count) opening `CollectionDetailView`!
  6. **Комментарии недели** (`discover_comments_week.xml`): horizontal compact comment cards (`width: 280pt`, fill `#1C1C1E`, radius `16pt`) with author avatar/name, release title tag, 3-line comment text (spoiler-aware), vote score — tapping opens the release!
  7. **Рекомендации** (`discover_recommendations.xml`): horizontal carousel.

### 4.3 `BookmarksView` (`fragment_bookmark_tabs.xml`)
- `MainHeaderBar` at top.
- `FloatingTabsBar` with leading sort menu button (`BookmarkSortType`) and tabs: `Смотрю`, `В планах`, `Просмотрено`, `Отложено`, `Брошено`, `Избранное`, `История`.
- Guest state: clean sign-in card with button setting `appState.showAuthSheet = true`.
- 3-column grid of `ReleaseCardView` (with pagination & pull-to-refresh).

### 4.4 `FeedView` (`fragment_feed_tabs.xml` + `fragment_collections.xml` + `fragment_collection.xml`)
- `MainHeaderBar` at top.
- `FloatingTabsBar` with 3 tabs:
  1. **`Коллекции`**: powered by `client.collectionHub()` (`Коллекции недели`, `Рекомендуемые`, `Мои коллекции` if signed in) + paginated `client.collections()` grid of stacked-cover collection cards.
  2. **`Свежее`**: `client.feedArticles(page:latestOnly: true)` — article cards with channel avatar/title, verified badge, timestamp, headline, summary, preview image, vote & comment counters.
  3. **`Моя лента`**: `client.feedArticles(page:latestOnly: false)` (sign-in prompt if guest).
- **`CollectionDetailView`**: blurred cover header, collection cover, title, creator row, description, favorite toggle button (`addCollectionFavorite` / `removeCollectionFavorite`), 3-column grid of releases (`collectionReleases`).

### 4.5 `ReleaseDetailView` (Official Screenshot 4 + `fragment_release.xml`)
- **Ambient Blurred Poster Backdrop**: full-width image (`height: 360pt`), `.blur(radius: 36)`, darkened overlay + vertical gradient fading seamlessly to `#121212`.
- **Top Floating Controls** (overlay pinned below safe area top):
  - Left: `←` back button (`40×40` circle/squircle, fill `#591E1E1E` over blur).
  - Right: `⋮` menu button (`Share`, `В коллекции`, `Скриншоты`, `Оценить`).
- **Centered Hero Poster Card**: `200×300pt`, `cornerRadius: 30pt`, `1pt` `#1AFFFFFF` border, soft drop shadow.
- **Centered Bold Title**: `22pt` Bold `#FFFFFF`, centered, `lineLimit(3)`, with inline **outlined age badge** (`16+` / `18+` / `12+`, rounded rect stroke `#9E9E9E`) right beside/after title.
- **Centered Original Title**: `14pt` `#9E9E9E`, single line truncated, trailing `›` chevron (tappable to show full alt titles & info sheet).
- **3-Column Divided Facts Row** (`height ~ 48pt`, vertical `1pt` `#26FFFFFF` dividers):
  - Col 1 (tappable → rating dialog): `4,0 ★` (bold `#FFFFFF`) / `2,5 тыс. оценок` (`12pt` `#9E9E9E`)
  - Col 2: `11 из 12` / `эп. по 23 мин`
  - Col 3: `Осень 2026` / `сериал · выходит`
- **Merged Watch Strip (`watch_strip`)** (`paddingHorizontal: 16pt`):
  - Top full-width capsule button: `height: 48pt`, `cornerRadius: 24pt`, fill `#EAEAEA`, foreground `#121212`, **`▶ Смотреть`** (or **`▶ Продолжить`** if watch progress exists).
  - Attached bottom strip (`#1AE0E0E0` fill, bottom corners `18pt`, tucked right beneath Watch button): white **`Новая`** capsule badge (when `episodeLastUpdate` exists) + `11 серия · AniMaunt (Kodik)` (or saved watch progress episode/time). Tapping opens `EpisodesView` / resumes player!
- **4 Equal Action Tiles** (`HStack(spacing: 8)`, each `height: 64pt`, `cornerRadius: 16pt`, fill `#1E1E1E` default or tinted per status/active state):
  1. `+ В список` (shows status title & tinted fill when in a list; opens bookmark picker sheet)
  2. `♡` + formatted favorite count (gold tint `#F2C46D` when favorite; toggles favorite)
  3. `💬` + formatted comment count (opens full `CommentsView`!)
  4. `Коллекции` (`plus.square.on.square`, opens `ReleaseCollectionsSheet` to browse collections containing this release & add/remove to own collections!)
- **Sections below hero**:
  1. **Об аниме**: expandable description (`lineLimit(4)` → expand toggle) + horizontal genre chips (outlined `#33FFFFFF`).
  2. **О релизе**: compact metadata grid (страна, студия, режиссёр, автор, первоисточник, выход по дням) + horizontal screenshot carousel (`240×135pt`, `cornerRadius: 16pt`) with fullscreen viewer.
  3. **Оценки и списки**: 5-to-1 rating histogram bars + bookmark distribution colored bar + interactive 5-star vote control.
  4. **Франшиза / Связанные**: chronological list of `relatedReleases` if present.
  5. **Комментарии** (`item_release_comment_input.xml` + `item_comments.xml`):
     - Section header `"Комментарии"` + count badge + `"Все ›"` button pushing `CommentsView`.
     - Compact inline composer prompt (`"Написать комментарий..."` tapping expands input or pushes `CommentsView`).
     - Top 5 comments rendered using `CommentRowView` (live loaded via `client.releaseComments(releaseId:page: 0, sort: .popular)`), with working voting & `"Показать ответы ›"`, plus full-width `"Показать все комментарии"` pill button!
  6. **Рекомендации**: horizontal carousel of `recommendedReleases`.

### 4.6 `CommentsView` & `RepliesView` (`fragment_comments.xml`, `fragment_replies.xml`)
- **`CommentsView`**:
  - Nav bar title `"Комментарии"` + count + sort menu (`Популярные`, `Новые`, `Старые`).
  - Paginated `LazyVStack` of `CommentRowView` with hairline dividers, pull-to-refresh, empty/error states.
  - Sticky `CommentComposerBar` at bottom (`addReleaseComment`, edit mode via `editReleaseComment`, delete via `deleteReleaseComment`, vote via `voteReleaseComment` with optimistic updates + rollback on error).
  - Guest tapping composer or vote opens `appState.showAuthSheet = true`.
- **`RepliesView`**:
  - Pinned parent `CommentRowView` inside slightly tinted header card (`#1C1C1E`).
  - Paginated thread replies via `client.releaseCommentReplies(commentId:page:sort:)`.
  - Sticky `CommentComposerBar` pre-filled with target `@username`, sending `parentCommentId` and `replyToProfileId`.

### 4.7 `NotificationsView` (`fragment_notifications.xml`)
- Presented from bell icon in `MainHeaderBar`.
- Filter chips (`NotificationFilterKind.allCases`: `Все`, `Эпизоды`, `Ответы`, `Релизы`, `Дружба`, `Записи`).
- List of notification rows with circular/rounded thumbnail, title, message (spoiler box if `isSpoiler`), relative date, unread dot (`#F04E5C` when `isNew`).
- Toolbar action: `"Прочитать все"` (`appState.markNotificationsRead()`).
- Tapping a notification with `releaseId` dismisses sheet and opens that release (`appState.deepLinkReleaseId = releaseId` or pushes inside sheet).

### 4.8 `EpisodesView`, `VideoPlayerView`, `SearchView`, `FiltersSheetView`, `ScheduleView`, `ProfileView`, `SettingsView`, `AuthView`
- **`EpisodesView`**: Official toolbar (`Выберите озвучку` / release title + sort order toggle), horizontal voiceover chips (`#494458` active), horizontal source chips, clean episode list rows (`#494458` tint for watched/last episode, green dot/check for watched, play icon).
- **`VideoPlayerView`**: Keep all existing `PlayerController` logic intact (AVPlayer, headers, PiP, quality picker, speed, skip OP/ED, next/prev episode, auto-save progress). Ensure clean dark overlay styling.
- **`SearchView`**: Top search field (`#252525` capsule), search history chips, live results in 3-column `ReleaseCardView` grid with pagination.
- **`FiltersSheetView`**: Official dark sheet with sort, category, status, season, year range, country, studio, age rating, genres (mode: all / any / exclude) using iOS 16 `Layout`-based `FlowLayout`. Supports both filtering Home's `"Моя вкладка"` (`appState.updateCustomMyTabFilter`) and ad-hoc filtered browsing!
- **`ScheduleView`**: Weekday pill tabs (`Пн`–`Вс`, defaulting to today), 3-column `ReleaseCardView` grid per day.
- **`ProfileView`**: Official dark header (avatar, nickname, status, verified/sponsor badges), colored 5-segment bookmark statistics bar + watched episodes & watch time, segmented tabs (`Комментарии` via `profileReleaseComments`, `Коллекции` via `profileCollections`), Sign In / Sign Out actions.
- **`SettingsView`**: Official Anixart v11 dark grouped preference rows (`#252525` rounded cards, `#4A4458` lavender circular icon containers): Appearance, Player, API Mirror, Cache/History clear, About.
- **`AuthView`**: Clean dark modal with Sign In, Sign Up (email verification code), and Password Restore flows backed by `AnixClient`.

---

## 5. Key API Signatures Available in `AnixCore` & `AppState`
- **Comments**:
  - `client.releaseComments(releaseId: Int, page: Int = 0, sort: CommentSortType = .newest) async throws -> PageableResponse<ReleaseComment>`
  - `client.releaseCommentReplies(commentId: Int, page: Int = 0, sort: CommentSortType = .oldest) async throws -> PageableResponse<ReleaseComment>`
  - `client.addReleaseComment(releaseId: Int, message: String, spoiler: Bool = false, parentCommentId: Int? = nil, replyToProfileId: Int? = nil) async throws -> ReleaseComment`
  - `client.editReleaseComment(commentId: Int, message: String, spoiler: Bool = false) async throws`
  - `client.deleteReleaseComment(commentId: Int) async throws`
  - `client.voteReleaseComment(commentId: Int, vote: CommentVoteType) async throws`
  - `client.profileReleaseComments(profileId: Int, page: Int = 0, sort: CommentSortType = .newest) async throws -> PageableResponse<ReleaseComment>`
  - `client.discoverCommentsWeek() async throws -> [ReleaseComment]`
- **Collections**:
  - `client.collectionHub() async throws -> CollectionHubResponse`
  - `client.collections(page: Int = 0, where: Int = 1, sort: Int = 1) async throws -> PageableResponse<AnimeCollection>`
  - `client.collection(id: Int) async throws -> CollectionResponse`
  - `client.collectionReleases(collectionId: Int, page: Int = 0) async throws -> PageableResponse<Release>`
  - `client.releaseCollections(releaseId: Int, page: Int = 0, sort: Int = 1) async throws -> PageableResponse<AnimeCollection>`
  - `client.profileCollections(profileId: Int, page: Int = 0) async throws -> PageableResponse<AnimeCollection>`
  - `client.favoriteCollections(page: Int = 0) async throws -> PageableResponse<AnimeCollection>`
  - `client.addCollectionFavorite(collectionId: Int) async throws`
  - `client.removeCollectionFavorite(collectionId: Int) async throws`
  - `client.addReleaseToCollection(collectionId: Int, releaseId: Int) async throws`
  - `client.removeReleaseFromCollection(collectionId: Int, releaseId: Int) async throws`
- **Notifications**:
  - `client.notificationCount() async throws -> Int`
  - `client.notifications(kind: NotificationFilterKind = .all, page: Int = 0) async throws -> PageableResponse<AppNotificationItem>`
  - `client.markNotificationsRead() async throws`
  - `client.clearAllNotifications() async throws`
- **Feed**:
  - `client.feedArticles(page: Int = 0, latestOnly: Bool = false) async throws -> PageableResponse<FeedArticle>`
- **Existing**:
  - `discoverHub()`, `discoverRecommendations(page:)`, `discoverWatching(page:)`, `discoverDiscussing()`, `discoverInteresting()`, `schedule()`, `filterReleases(_:page:extendedMode:)`, `searchReleases(query:page:searchBy:)`, `release(id:)`, `randomRelease()`, `voteRelease(id:vote:)`, `deleteReleaseVote(id:)`, `voiceovers(releaseId:)`, `sources(releaseId:voiceoverId:)`, `episodes(releaseId:voiceoverId:sourceId:sort:)`, `markEpisodeWatched(...)`, `markEpisodeUnwatched(...)`, `bookmarkList(status:page:sort:)`, `addToBookmarkList(releaseId:status:)`, `removeFromBookmarkList(releaseId:status:)`, `favorites(page:sort:)`, `addFavorite(releaseId:)`, `removeFavorite(releaseId:)`, `history(page:)`, `profile(id:)`.
- **HomeTabPreset**: `.myTab`, `.anime`, `.donghua`, `.latest`, `.ongoing`, `.announced`, `.finished`, `.films` (`.title`, `.defaultFilter`).
- **AppState**: `selectedTab: RootTab` (`.home`, `.discover`, `.bookmarks`, `.feed`), `unreadNotificationsCount`, `customMyTabFilter`, `showSearchModal`, `showNotificationsSheet`, `showSettingsSheet`, `showProfileSheet`, `showAuthSheet`, `hideContinueWatchingBanner`, `deepLinkReleaseId`, `activePlayerSession`, `refreshNotificationCount()`, `markNotificationsRead()`, `updateCustomMyTabFilter(_:)`.
