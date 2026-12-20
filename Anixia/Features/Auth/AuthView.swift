import SwiftUI
import UIKit
import AnixCore

/// Sign in / sign up / password reset sheet in the app's iOS style: compact bar with a square
/// close button, logo hero, native segmented switch, fields grouped in one card like Settings.
struct AuthView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn
        case signUp
        case restore

        var id: String { rawValue }

        var title: String {
            switch self {
            case .signIn: return "Вход"
            case .signUp: return "Регистрация"
            case .restore: return "Сброс пароля"
            }
        }
    }

    fileprivate enum Field: Hashable {
        case login, email, password, passwordRepeat, code, restoreData
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .signIn
    @State private var login = ""
    @State private var email = ""
    @State private var password = ""
    @State private var passwordRepeat = ""
    @State private var code = ""
    @State private var restoreData = ""

    @State private var signUpHash: String?
    @State private var restoreHash: String?

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @FocusState private var focus: Field?

    private static let danger = SettingsStyle.destructive
    private static let success = Color(hex: "#8FD19E")

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 0) {
                    hero
                        .padding(.top, 8)
                        .padding(.bottom, 24)

                    if mode != .restore {
                        Picker("Режим", selection: segmentBinding) {
                            Text("Вход").tag(Mode.signIn)
                            Text("Регистрация").tag(Mode.signUp)
                        }
                        .pickerStyle(.segmented)
                        .disabled(isLoading)
                        .padding(.bottom, 20)
                    }

                    if let errorMessage {
                        banner(text: errorMessage, systemImage: "exclamationmark.triangle.fill", color: Self.danger)
                            .padding(.bottom, 16)
                            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                    } else if let infoMessage {
                        banner(text: infoMessage, systemImage: "envelope.fill", color: Self.success)
                            .padding(.bottom, 16)
                            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                    }

                    switch mode {
                    case .signIn: signInForm
                    case .signUp: signUpForm
                    case .restore: restoreForm
                    }

                    footer
                        .padding(.top, 12)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
                .anixReadableWidth(560)
                .animation(.easeInOut(duration: 0.2), value: mode)
                .animation(.easeInOut(duration: 0.2), value: errorMessage)
                .animation(.easeInOut(duration: 0.2), value: infoMessage)
                .animation(.easeInOut(duration: 0.2), value: signUpHash)
                .animation(.easeInOut(duration: 0.2), value: restoreHash)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .tint(SettingsStyle.accent)
        .onChange(of: mode) { _ in
            errorMessage = nil
            infoMessage = nil
            code = ""
        }
        .interactiveDismissDisabled(isLoading)
        .presentationDragIndicator(.visible)
    }

    private var segmentBinding: Binding<Mode> {
        Binding(get: { mode == .signUp ? .signUp : .signIn }, set: { mode = $0 })
    }

    // MARK: - Top bar & hero

    private var topBar: some View {
        ZStack {
            Text(mode.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64)

            HStack {
                Button {
                    Haptics.tap()
                    if mode == .restore {
                        mode = .signIn
                    } else {
                        dismiss()
                    }
                } label: {
                    AnixSquareIcon(systemName: mode == .restore ? "arrow.left" : "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode == .restore ? "Назад ко входу" : "Продолжить как гость")
                .disabled(isLoading)

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .frame(height: 68)
    }

    private var hero: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(SettingsStyle.iconGradient)
                if let symbol = heroSymbol {
                    Image(systemName: symbol)
                        .font(.system(size: 30, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AnixColors.indicatorLabel)
                } else {
                    AnixartLogoView(size: 46)
                }
            }
            .frame(width: 76, height: 76)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .accessibilityHidden(true)
            .padding(.bottom, 18)

            Text(headerTitle)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 8)

            Text(headerSubtitle)
                .font(.system(size: 15))
                .foregroundStyle(AnixColors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
    }

    /// The Anixart logo on the first screens, a symbol once a code is on its way.
    private var heroSymbol: String? {
        switch mode {
        case .signIn: return nil
        case .signUp: return signUpHash == nil ? nil : "envelope.open.fill"
        case .restore: return restoreHash == nil ? "key.fill" : "lock.rotation"
        }
    }

    private var headerTitle: String {
        switch mode {
        case .signIn: return "С возвращением!"
        case .signUp: return signUpHash == nil ? "Создайте аккаунт" : "Подтвердите почту"
        case .restore: return restoreHash == nil ? "Забыли пароль?" : "Новый пароль"
        }
    }

    private var headerSubtitle: String {
        switch mode {
        case .signIn:
            return "Войдите в аккаунт Anixart, чтобы синхронизировать списки, избранное и историю просмотра."
        case .signUp:
            return signUpHash == nil
                ? "Регистрация займёт меньше минуты."
                : "Мы отправили код на \(email.trimmed). Введите его ниже."
        case .restore:
            return restoreHash == nil
                ? "Укажите логин или почту — мы пришлём код для сброса пароля."
                : "Введите код из письма и придумайте новый пароль."
        }
    }

    @ViewBuilder
    private var footer: some View {
        Group {
            switch mode {
            case .signIn:
                linkButton("Забыли пароль?") { mode = .restore }
            case .signUp:
                if signUpHash != nil {
                    HStack {
                        linkButton("Изменить данные") {
                            signUpHash = nil
                            code = ""
                            infoMessage = nil
                        }
                        linkButton("Отправить код ещё раз") {
                            Task { await performResendCode() }
                        }
                    }
                }
            case .restore:
                if restoreHash != nil {
                    linkButton("Указать другой аккаунт") {
                        restoreHash = nil
                        code = ""
                        infoMessage = nil
                    }
                } else {
                    linkButton("Вспомнили пароль? Войти") { mode = .signIn }
                }
            }
        }
        .disabled(isLoading)
    }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(SettingsStyle.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func banner(text: String, systemImage: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 22)
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(AnixColors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Forms

    private var signInForm: some View {
        VStack(spacing: 16) {
            fieldsCard {
                AuthFieldRow(icon: "person", placeholder: "Логин или почта", text: $login, contentType: .username, focus: $focus, field: .login) {
                    focus = .password
                }
                SettingsDivider(inset: 52)
                AuthFieldRow(icon: "lock", placeholder: "Пароль", text: $password, isSecure: true, contentType: .password, submitLabel: .go, focus: $focus, field: .password) {
                    guard canSignIn else { return }
                    Task { await performSignIn() }
                }
            }
            primaryButton("Войти", enabled: canSignIn) {
                await performSignIn()
            }
        }
    }

    private var canSignIn: Bool {
        !login.trimmed.isEmpty && !password.isEmpty
    }

    @ViewBuilder
    private var signUpForm: some View {
        if signUpHash == nil {
            VStack(spacing: 16) {
                fieldsCard(footer: signUpHint) {
                    AuthFieldRow(icon: "person", placeholder: "Логин", text: $login, contentType: .username, focus: $focus, field: .login) {
                        focus = .email
                    }
                    SettingsDivider(inset: 52)
                    AuthFieldRow(icon: "envelope", placeholder: "Электронная почта", text: $email, contentType: .emailAddress, keyboard: .emailAddress, focus: $focus, field: .email) {
                        focus = .password
                    }
                    SettingsDivider(inset: 52)
                    AuthFieldRow(icon: "lock", placeholder: "Пароль", text: $password, isSecure: true, contentType: .newPassword, focus: $focus, field: .password) {
                        focus = .passwordRepeat
                    }
                    SettingsDivider(inset: 52)
                    AuthFieldRow(icon: "lock.rotation", placeholder: "Повторите пароль", text: $passwordRepeat, isSecure: true, contentType: .newPassword, submitLabel: .done, focus: $focus, field: .passwordRepeat) {
                        focus = nil
                    }
                }
                primaryButton("Получить код", enabled: canRequestSignUpCode) {
                    await performSignUp()
                }
            }
        } else {
            VStack(spacing: 16) {
                fieldsCard { codeField }
                primaryButton("Подтвердить", enabled: code.trimmed.count >= 4) {
                    await performVerifySignUp()
                }
            }
        }
    }

    private var canRequestSignUpCode: Bool {
        !login.trimmed.isEmpty && email.contains("@") && password.count >= 6 && password == passwordRepeat
    }

    private var signUpHint: Text {
        if !passwordRepeat.isEmpty && password != passwordRepeat {
            return Text("Пароли не совпадают").foregroundColor(Self.danger)
        }
        return Text("Пароль — не менее 6 символов.")
    }

    @ViewBuilder
    private var restoreForm: some View {
        if restoreHash == nil {
            VStack(spacing: 16) {
                fieldsCard {
                    AuthFieldRow(icon: "person", placeholder: "Логин или почта", text: $restoreData, contentType: .username, submitLabel: .send, focus: $focus, field: .restoreData) {
                        guard !restoreData.trimmed.isEmpty else { return }
                        Task { await performRestore() }
                    }
                }
                primaryButton("Отправить код", enabled: !restoreData.trimmed.isEmpty) {
                    await performRestore()
                }
            }
        } else {
            VStack(spacing: 16) {
                fieldsCard(footer: restoreHint) {
                    codeField
                    SettingsDivider(inset: 52)
                    AuthFieldRow(icon: "lock", placeholder: "Новый пароль", text: $password, isSecure: true, contentType: .newPassword, focus: $focus, field: .password) {
                        focus = .passwordRepeat
                    }
                    SettingsDivider(inset: 52)
                    AuthFieldRow(icon: "lock.rotation", placeholder: "Повторите пароль", text: $passwordRepeat, isSecure: true, contentType: .newPassword, submitLabel: .done, focus: $focus, field: .passwordRepeat) {
                        focus = nil
                    }
                }
                primaryButton(
                    "Сменить пароль и войти",
                    enabled: code.trimmed.count >= 4 && password.count >= 6 && password == passwordRepeat
                ) {
                    await performVerifyRestore()
                }
            }
        }
    }

    private var restoreHint: Text? {
        guard !passwordRepeat.isEmpty, password != passwordRepeat else { return nil }
        return Text("Пароли не совпадают").foregroundColor(Self.danger)
    }

    private var codeField: some View {
        AuthFieldRow(icon: "number", placeholder: "Код из письма", text: $code, contentType: .oneTimeCode, keyboard: .numberPad, focus: $focus, field: .code) {
            focus = nil
        }
    }

    /// Settings-style card: fields separated by hairlines, an optional note underneath.
    private func fieldsCard<Content: View>(footer: Text? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                content()
            }
            .background(SettingsStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
            .disabled(isLoading)

            if let footer {
                footer
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func primaryButton(_ title: String, enabled: Bool, action: @escaping () async -> Void) -> some View {
        let isActive = enabled && !isLoading
        return Button {
            Haptics.tap()
            focus = nil
            hideKeyboard()
            Task { await action() }
        } label: {
            ZStack {
                if isLoading {
                    ProgressView()
                        .tint(AnixColors.background)
                } else {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(enabled ? AnixColors.background : AnixColors.textTertiary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(enabled ? SettingsStyle.accent : SettingsStyle.card)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(AuthPressStyle())
        .disabled(!isActive)
        .animation(.easeOut(duration: 0.15), value: enabled)
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Actions

    @MainActor
    private func run(_ operation: () async throws -> Void) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await operation()
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func performSignIn() async {
        await run {
            try await appState.signIn(login: login.trimmed, password: password)
            Haptics.success()
            dismiss()
        }
    }

    private func performSignUp() async {
        await run {
            let response = try await appState.client.signUp(login: login.trimmed, email: email.trimmed, password: password)
            signUpHash = response.hash
            code = ""
            infoMessage = "Код подтверждения отправлен на \(email.trimmed)"
        }
    }

    private func performResendCode() async {
        guard let hash = signUpHash else { return }
        await run {
            _ = try await appState.client.resendSignUpCode(login: login.trimmed, email: email.trimmed, password: password, hash: hash)
            infoMessage = "Новый код отправлен на \(email.trimmed)"
        }
    }

    private func performVerifySignUp() async {
        guard let hash = signUpHash else { return }
        await run {
            let response = try await appState.client.verifySignUp(
                login: login.trimmed,
                email: email.trimmed,
                password: password,
                hash: hash,
                code: code.trimmed
            )
            await appState.completeAuth(profile: response.profile, profileToken: response.profileToken)
            Haptics.success()
            dismiss()
        }
    }

    private func performRestore() async {
        await run {
            let response = try await appState.client.restorePassword(data: restoreData.trimmed)
            restoreHash = response.hash
            code = ""
            password = ""
            passwordRepeat = ""
            infoMessage = "Код для сброса пароля отправлен на почту аккаунта"
        }
    }

    private func performVerifyRestore() async {
        guard let hash = restoreHash else { return }
        await run {
            let response = try await appState.client.verifyRestore(
                data: restoreData.trimmed,
                password: password,
                hash: hash,
                code: code.trimmed
            )
            await appState.completeAuth(profile: response.profile, profileToken: response.profileToken)
            Haptics.success()
            dismiss()
        }
    }
}

/// One input row inside the auth card: glyph, field, «show password» toggle for secure fields.
private struct AuthFieldRow: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var isSecure = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .next
    let focus: FocusState<AuthView.Field?>.Binding
    let field: AuthView.Field
    var onSubmit: () -> Void = {}

    @State private var isRevealed = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(AnixColors.textSecondary)
                .frame(width: 24)
                .accessibilityHidden(true)

            Group {
                if isSecure && !isRevealed {
                    SecureField("", text: $text, prompt: prompt)
                } else {
                    TextField("", text: $text, prompt: prompt)
                }
            }
            .font(.system(size: 17))
            .foregroundStyle(AnixColors.textPrimary)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(submitLabel)
            .focused(focus, equals: field)
            .onSubmit(onSubmit)
            .accessibilityLabel(placeholder)

            if isSecure {
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 16))
                        .foregroundStyle(AnixColors.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isRevealed ? "Скрыть пароль" : "Показать пароль")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, isSecure ? 10 : 16)
        .frame(minHeight: SettingsStyle.rowMinHeight)
    }

    private var prompt: Text {
        Text(placeholder).foregroundColor(AnixColors.textTertiary)
    }
}

private struct AuthPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
