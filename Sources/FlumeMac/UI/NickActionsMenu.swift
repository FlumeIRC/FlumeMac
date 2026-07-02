import SwiftUI

struct NickActionsMenu: View {
    @EnvironmentObject private var model: AppModel
    var nick: String

    var body: some View {
        Button {
            model.openQuery(with: nick)
        } label: {
            Label("Message", systemImage: "bubble.left.and.bubble.right")
        }

        Button {
            model.requestWhois(for: nick)
        } label: {
            Label("WHOIS", systemImage: "person.text.rectangle")
        }

        Menu {
            Button("PING") {
                model.sendCTCP("PING \(Int(Date.now.timeIntervalSince1970))", to: nick)
            }
            Button("VERSION") {
                model.sendCTCP("VERSION", to: nick)
            }
            Button("TIME") {
                model.sendCTCP("TIME", to: nick)
            }
            Button("CLIENTINFO") {
                model.sendCTCP("CLIENTINFO", to: nick)
            }
        } label: {
            Label("CTCP", systemImage: "terminal")
        }

        if model.canModerateSelectedChannel {
            Divider()

            Button {
                model.setMemberMode(.operatorUser, enabled: true, nick: nick)
            } label: {
                Label("Op", systemImage: "star.circle")
            }

            Button {
                model.setMemberMode(.voiced, enabled: true, nick: nick)
            } label: {
                Label("Voice", systemImage: "plus.message")
            }

            Divider()

            Button(role: .destructive) {
                model.banMember(nick)
            } label: {
                Label("Ban", systemImage: "nosign")
            }

            Button(role: .destructive) {
                model.kickMember(nick)
            } label: {
                Label("Kick", systemImage: "person.crop.circle.badge.xmark")
            }

            Button(role: .destructive) {
                model.kickBanMember(nick)
            } label: {
                Label("Kick + Ban", systemImage: "person.crop.circle.badge.minus")
            }
        }
    }
}
