import SwiftUI
import UIKit
import WebKit
import AnixCore

/// Sticky bottom comment composer.
struct CommentComposerBar: View {
    @Binding var text: String
    @Binding var isSpoiler: Bool
    var placeholder: String = "Ваш комментарий"
    var rulesURL: URL = URL(string: "https://anixart-app.com/in-app/comment-rules?dark=true")!
    var bannerText: String? = nil
    var onCancelBanner: (() -> Void)? = nil
    var isSubmitting: Bool = false
    var isAuthenticated: Bool = true
    var autoFocus: Bool = false
    var onRequireAuth: () -> Void = {}
    var onSubmit: () -> Void

    @FocusState private var isFocused: Bool
    @State private var showRulesSheet = false

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AnixColors.border)
                .frame(height: 1)

            if let bannerText, !bannerText.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AnixColors.indicatorLabel)
                    Text(bannerText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textBody)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let onCancelBanner {
                        Button {
                            Haptics.tap()
                            onCancelBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(AnixColors.textSecondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Отмена")
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.vertical, 6)
                .background(AnixColors.surface.opacity(0.65))
            }

            if isAuthenticated {
                VStack(spacing: 10) {
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(placeholder).foregroundColor(AnixColors.textSecondary),
                        axis: .vertical
                    )
                    .font(.system(size: 15.5))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1...5)
                    .focused($isFocused)
                    .padding(.vertical, 6)

                    HStack(spacing: 8) {
                        Button {
                            Haptics.selection()
                            isSpoiler.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Спойлер")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(isSpoiler ? AnixColors.indicatorLabel : AnixColors.textSecondary)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(isSpoiler ? AnixColors.indicator : AnixColors.surface.opacity(0.6), in: Capsule())
                            .overlay(Capsule().strokeBorder(isSpoiler ? Color.clear : AnixColors.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Отметить как спойлер")

                        Button {
                            Haptics.tap()
                            showRulesSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.plaintext")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Правила")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(AnixColors.textSecondary)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(AnixColors.surface.opacity(0.6), in: Capsule())
                            .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Правила комментариев")

                        Spacer(minLength: 8)

                        Button {
                            Haptics.tap()
                            onSubmit()
                        } label: {
                            ZStack {
                                if isSubmitting {
                                    ProgressView()
                                        .tint(AnixColors.indicatorLabel)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(canSend ? AnixColors.watchButtonFg : AnixColors.textTertiary)
                                }
                            }
                            .frame(width: 36, height: 36)
                            .background(canSend ? AnixColors.watchButtonBg : AnixColors.surface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .accessibilityLabel("Отправить комментарий")
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.vertical, 10)
                .onAppear {
                    if autoFocus {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            isFocused = true
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        Haptics.tap()
                        onRequireAuth()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 16))
                                .foregroundStyle(AnixColors.indicatorLabel)
                            Text("Войдите, чтобы оставить комментарий")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("Войти")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.indicatorLabel)
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(AnixColors.indicator, in: Capsule())
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        showRulesSheet = true
                    } label: {
                        Image(systemName: "doc.plaintext")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(AnixColors.surface.opacity(0.6), in: Circle())
                            .overlay(Circle().strokeBorder(AnixColors.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Правила комментариев")
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.vertical, 12)
            }
        }
        .background(AnixColors.composer)
        .sheet(isPresented: $showRulesSheet) {
            CommentRulesSheet(url: rulesURL)
        }
    }
}

// MARK: - Rules sheet

struct CommentRulesSheet: View {
    let url: URL
    var title: String = "Правила"

    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = true
    @State private var didFail = false

    /// The site's `in-app` pages come without margins, on the same colour as our surface.
    private var isInAppPage: Bool { url.path.contains("/in-app/") }

    var body: some View {
        ZStack {
            AnixColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)

                    Spacer()

                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(AnixColors.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Закрыть")
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 12)

                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)

                ZStack {
                    if didFail {
                        EmptyStateView(
                            systemImage: "wifi.exclamationmark",
                            title: "Не удалось загрузить страницу",
                            message: "Проверьте подключение к интернету или откройте страницу в браузере.",
                            actionTitle: "Открыть в браузере",
                            action: {
                                UIApplication.shared.open(url)
                            }
                        )
                    } else {
                        RulesWebView(url: url, isLoading: $isLoading, didFail: $didFail)
                            .padding(.horizontal, isInAppPage ? AnixLayout.horizontalPadding : 0)
                            .padding(.top, isInAppPage ? 14 : 0)
                            .background(isInAppPage ? AnixColors.surface : AnixColors.background)
                            .ignoresSafeArea(edges: .bottom)
                    }

                    if isLoading && !didFail {
                        ProgressView()
                            .tint(AnixColors.indicatorLabel)
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct RulesWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var didFail: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, didFail: $didFail)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.customUserAgent = AnixClient.defaultUserAgent
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var isLoading: Bool
        @Binding var didFail: Bool

        init(isLoading: Binding<Bool>, didFail: Binding<Bool>) {
            _isLoading = isLoading
            _didFail = didFail
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading = true
            didFail = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading = false
            didFail = true
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading = false
            didFail = true
        }
    }
}
