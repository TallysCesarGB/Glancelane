import SwiftUI
import WidgetKit

struct AccountsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Notifier.enabledKey) private var notifies = true
    @State private var isBlocked = false
    @State private var accounts = Store.accounts
    @State private var demo = Store.demoRequested
    @State private var server = "gitlab.com"
    @State private var token = ""
    @State private var error: String?
    @State private var isSaving = false

    private var baseURL: URL? { Account.normalizedURL(server) }

    var body: some View {
        NavigationStack {
            Form {
                if !accounts.isEmpty {
                    Section("Contas") {
                        ForEach(accounts) { account in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(verbatim: "@\(account.username)")
                                    Text(account.host).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remover", role: .destructive) { remove(account) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
                Section {
                    TextField("Servidor", text: $server, prompt: Text(verbatim: "gitlab.com"))
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                    SecureField("Token de acesso", text: $token, prompt: Text(verbatim: "Cole aqui: glpat-…"))
                        .onSubmit { Task { await add() } }
                    if let baseURL, let page = Account.tokenPage(for: baseURL) {
                        Link("Criar token em \(baseURL.host() ?? "GitLab")", destination: page)
                    }
                    Button(isSaving ? "Verificando…" : "Adicionar conta") { Task { await add() } }
                        .disabled(isSaving)
                    if let error { Text(error).foregroundStyle(.red) }
                } header: {
                    Text("Adicionar conta")
                } footer: {
                    Text("Use o escopo api para mover issues. O token fica só no Keychain deste aparelho e, se você usar o Watch, no dele.")
                }
                Section {
                    Toggle("Avisar sobre comentários e issues atribuídas", isOn: $notifies)
                    if notifies, isBlocked {
                        Text("As notificações do Glancelane estão bloqueadas nos ajustes do sistema.")
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Notificações")
                } footer: {
                    #if os(macOS)
                    Text("Verifica a cada 2 minutos enquanto o Glancelane estiver aberto, mesmo sem janela.")
                    #else
                    Text("Verifica a cada 2 minutos com o app na tela. Em segundo plano, o sistema decide quando verificar.")
                    #endif
                }
                Section {
                    Toggle("Mostrar dados de exemplo", isOn: $demo)
                } footer: {
                    Text("Útil para gravar a tela sem expor seus projetos.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Contas")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Pronto") { finish() }.disabled(isSaving) }
            }
            .task(id: notifies) { isBlocked = await Notifier.shared.isBlocked() }
            .onChange(of: notifies) { Task { await Notifier.shared.setEnabled(notifies) } }
            .onChange(of: demo) {
                Store.demoRequested = demo
                changed()
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private func add() async {
        error = nil
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL else { return error = "Digite um servidor HTTPS válido, como gitlab.com." }
        guard !secret.isEmpty else { return error = "Cole o token de acesso." }

        isSaving = true
        defer { isSaving = false }
        do {
            let username = try await GitLabClient(baseURL: baseURL, token: secret).username()
            // Adicionar a mesma conta de novo troca o token.
            for old in Store.accounts where old.baseURL == baseURL && old.username == username { Store.remove(old) }
            try Store.add(Account(baseURL: baseURL, username: username), token: secret)
            token = ""
            changed()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Um token colado e ainda não adicionado não pode se perder ao fechar a tela.
    private func finish() {
        if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dismiss() } else { Task { await add() } }
    }

    private func remove(_ account: Account) {
        Store.remove(account)
        changed()
    }

    private func changed() {
        accounts = Store.accounts
        NotificationCenter.default.post(name: .deckChanged, object: nil)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await Notifier.shared.check(again: true) }
    }
}
