import Foundation

extension Account {
    /// Aceita "gitlab.com", "https://git.exemplo.br/" ou uma instância em subpasta. Só HTTPS, para não expor o token.
    static func normalizedURL(_ text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") { value = "https://" + value }
        while value.hasSuffix("/") { value.removeLast() }
        guard var parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
              let host = parts.host, host.contains("."), parts.user == nil, parts.password == nil else { return nil }
        parts.scheme = "https"
        parts.host = host.lowercased()
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    /// Página do GitLab que cria o token já com nome e escopo preenchidos.
    static func tokenPage(for baseURL: URL) -> URL? {
        URL(string: baseURL.absoluteString + "/-/user_settings/personal_access_tokens?name=Glancelane&scopes=api")
    }
}

/// Um link de widget sempre abre o app dono dele. O app confere o destino e só então abre o navegador.
struct DeepLink: Equatable {
    let webURL: URL
    var mrKey: String?

    init(_ webURL: URL, mrKey: String? = nil) {
        self.webURL = webURL
        self.mrKey = mrKey
    }

    var url: URL {
        var parts = URLComponents()
        parts.scheme = "glancelane"
        parts.host = "open"
        parts.queryItems = [URLQueryItem(name: "url", value: webURL.absoluteString)]
        if let mrKey { parts.queryItems?.append(URLQueryItem(name: "mr", value: mrKey)) }
        return parts.url ?? webURL
    }

    /// Qualquer app pode chamar "glancelane://", por isso só valem HTTPS e servidores das contas cadastradas.
    init?(_ url: URL, allowedHosts: Set<String>) {
        guard url.scheme == "glancelane",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let text = items.first(where: { $0.name == "url" })?.value,
              let target = URL(string: text),
              let parts = URLComponents(url: target, resolvingAgainstBaseURL: false),
              parts.scheme == "https", let host = parts.host?.lowercased(),
              allowedHosts.contains(host) else { return nil }
        webURL = target
        mrKey = items.first { $0.name == "mr" }?.value
    }
}
