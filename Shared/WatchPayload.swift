import Foundation

/// Contas que o iPhone entrega ao Watch em uma mensagem direta, sem ficar em fila no disco.
struct WatchPayload: Codable {
    struct Item: Codable {
        let account: Account
        let token: String
    }
    let items: [Item]

    static var current: WatchPayload {
        WatchPayload(items: Store.accounts.compactMap { account in
            Keychain.read(account: account.id.uuidString).map { Item(account: account, token: $0) }
        })
    }

    func install() throws {
        for account in Store.accounts { Store.remove(account) }
        for item in items { try Store.add(item.account, token: item.token) }
    }
}
