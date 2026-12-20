import SwiftUI
import UIKit

/// Shown once after a crash (and from Настройки → Дополнительно): what happened, ready to copy or send.
struct CrashReportSheet: View {
    let report: CrashReporter.Report
    var isAfterCrash = true

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isAfterCrash ? "Приложение закрылось с ошибкой" : "Отчёт о последнем сбое")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Text(isAfterCrash
                         ? "Скопируйте отчёт и отправьте его разработчику."
                         : report.date.formatted(date: .long, time: .shortened))
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
                .padding(.top, -6)
                .padding(.trailing, -6)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView([.vertical, .horizontal]) {
                Text(report.text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AnixColors.textBody)
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
            .padding(.horizontal, 16)

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = report.text
                    Haptics.success()
                    withAnimation(.easeOut(duration: 0.2)) { copied = true }
                } label: {
                    Label(copied ? "Скопировано" : "Скопировать", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.watchButtonFg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AnixColors.watchButtonBg, in: Capsule())
                }
                .buttonStyle(.plain)

                ShareLink(item: report.text, subject: Text("Отчёт о сбое Anixia")) {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AnixColors.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// Настройки → Дополнительно → «Отчёт о сбое».
struct CrashReportSettingsView: View {
    @ObservedObject private var reporter = CrashReporter.shared
    @State private var shown: CrashReporter.Report?

    var body: some View {
        let report = reporter.lastReport
        SettingsGroup(
            header: "Диагностика"
        ) {
            if let report {
                SettingsButtonRow(
                    icon: "ladybug.fill",
                    title: "Отчёт о последнем сбое",
                    subtitle: report.date.formatted(date: .abbreviated, time: .shortened),
                    accessory: .chevron
                ) {
                    shown = report
                }
                SettingsDivider()
                SettingsButtonRow(icon: "trash", title: "Удалить отчёт", isDestructive: true) {
                    reporter.deleteLastReport()
                }
            } else {
                SettingsRowContent(icon: "checkmark.shield.fill", title: "Сбоев не было", accessory: .none)
            }
        }
        .sheet(item: $shown) { report in
            CrashReportSheet(report: report, isAfterCrash: false)
                .presentationDetents([.large])
        }
    }
}
