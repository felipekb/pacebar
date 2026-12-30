import SwiftUI

struct ProviderSetupCard: View {
    @ObservedObject var store: UsageStore
    let provider: Provider

    private var compact: Bool { store.layout == .compact }
    private var missing: Bool { store.states[provider]?.problem == .missing }
    private var checking: Bool { store.states[provider]?.fetching == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                BrandLabel(provider: provider, compact: compact, chevron: false)
                Spacer()
                Text(missing ? "CLI not found" : "Signed out")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(
                missing
                    ? "In Terminal, install with Homebrew, then sign in with \(provider.account)."
                    : "Run this in Terminal to sign in with \(provider.account)."
            )
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                if missing {
                    CopyCommand(command: provider.install)
                    Divider().padding(.horizontal, 9)
                }
                CopyCommand(command: provider.signIn)
            }
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                Link(destination: provider.setupGuide) {
                    HStack(spacing: 3) {
                        Text("Setup guide")
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium))
                    }
                }
                .accessibilityLabel("Open the \(provider.name) setup guide")
                .help("Open the official guide for other ways to install and sign in")
                Spacer()
                Button(checking ? "Checking…" : "Check again") {
                    store.refresh(.manual, only: provider)
                }
                .controlSize(.small)
                .disabled(checking)
                .accessibilityLabel("Check \(provider.name) again")
                .help("After signing in, check \(provider.name) for usage")
            }
        }
        .font(.system(size: 12))
        .padding(compact ? 11 : 14)
        .modifier(CardBackground(compact: compact))
    }
}

private struct CopyCommand: View {
    let command: String
    @State private var copied = false

    var body: some View {
        Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            copied = pasteboard.setString(command, forType: .string)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: command)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength: 0)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied ? Color.green : .secondary)
                    .frame(width: 17)
            }
            .padding(.horizontal, 9)
            .frame(height: 31)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied \(command)" : "Copy \(command)")
        .help(copied ? "Copied" : "Copy command")
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}
