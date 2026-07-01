import FlumeKit
import SwiftUI

struct MemberList: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.flumeTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Members")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(model.selectedMembers.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(model.selectedMembers) { member in
                        HStack(alignment: .top, spacing: 7) {
                            Text(member.modePrefixDisplay)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                                .frame(width: 30, alignment: .trailing)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(member.nick)
                                        .font(.system(size: 12))
                                        .lineLimit(1)

                                    if member.isAway {
                                        Circle()
                                            .fill(.secondary)
                                            .frame(width: 5, height: 5)
                                    }
                                }

                                if let subtitle = memberSubtitle(member) {
                                    Text(subtitle)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contextMenu {
                            Button {
                                model.requestWhois(for: member.nick)
                            } label: {
                                Label("WHOIS", systemImage: "person.text.rectangle")
                            }

                            Button {
                                model.openQuery(with: member.nick)
                            } label: {
                                Label("Open Query", systemImage: "bubble.left.and.bubble.right")
                            }

                            Divider()

                            Button {
                                model.setMemberMode(.operatorUser, enabled: true, nick: member.nick)
                            } label: {
                                Label("Give Operator", systemImage: "star.circle")
                            }

                            Button {
                                model.setMemberMode(.operatorUser, enabled: false, nick: member.nick)
                            } label: {
                                Label("Remove Operator", systemImage: "star.slash")
                            }

                            Button {
                                model.setMemberMode(.voiced, enabled: true, nick: member.nick)
                            } label: {
                                Label("Give Voice", systemImage: "plus.message")
                            }

                            Button {
                                model.setMemberMode(.voiced, enabled: false, nick: member.nick)
                            } label: {
                                Label("Remove Voice", systemImage: "minus.message")
                            }

                            Divider()

                            Button(role: .destructive) {
                                model.kickMember(member.nick)
                            } label: {
                                Label("Kick", systemImage: "person.crop.circle.badge.xmark")
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func memberSubtitle(_ member: ChannelMember) -> String? {
        if let account = member.account {
            return "@\(account)"
        }
        if let user = member.user, let host = member.host {
            return "\(user)@\(host)"
        }
        if let host = member.host {
            return host
        }
        return member.realName
    }
}

struct UnreadBadge: View {
    var count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(minWidth: 18, minHeight: 18)
            .background(.red, in: Capsule())
    }
}

private extension ChannelMember {
    var modePrefixDisplay: String {
        let value = modes
            .sorted { $0.rank > $1.rank }
            .map(\.rawValue)
            .joined()
        return value.isEmpty ? mode.rawValue : value
    }
}
