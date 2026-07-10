# FlumeMac

FlumeMac is a native macOS and iPadOS IRC client in development. It is focused on a modern multi-network workflow, flexible window management, user themes, and standards-based IRCv3 support.

## Product Scope

- Native SwiftUI clients for macOS and iPadOS, backed by the shared `FlumeKit` protocol and domain layer.
- Multiple simultaneous networks/servers with status, channel, and query buffers.
- macOS multi-window workflows and iPadOS scene/window support where the platform permits it.
- Built-in and user-created visual themes.
- IRCv3 extensions that have been ratified as stable. Draft capabilities and commands are intentionally out of scope.

## Current Foundation

- Native Xcode app targets:
  - `FlumeMac` for macOS 15+
  - `FlumePad` for iPadOS 18+
- Swift Package products remain available for command-line builds and parser checks.
- `FlumeKit` core module for IRC domain, scripting, and protocol parsing.
- Native three-pane IRC workspace:
  - networks
  - buffers
  - transcript
  - member list
- Adaptive iPad workspace:
  - compact `NavigationSplitView` columns follow the selected layout mode
  - detached buffer scenes are value-based and retained in workspace layout for restoration
  - stale detached buffer references are pruned on launch
- Hidden/auto-hidden network-pane recovery controls:
  - slim edge rail for peeking/restoring the network pane
  - compact channel-header menu for show, auto-hide, and reset actions
- Multi-server, multi-buffer data model with distinct status, channel, and query buffers.
- Local JSON persistence for networks, buffers, selected theme, aliases, scripts, and current selection.
- Keychain storage for server/SASL passwords and script secrets; workspace JSON persists non-secret settings and per-script secret allowlists only.
- Theme presets inspired by native command-palette tools: restrained tinting, vibrancy, dark materials, and fast controls.
- Initial script/event pipeline for filtering and reacting to:
  - `privmsg`
  - `notice`
  - `server_notice`
  - `invite`
  - `action`
  - `join`
  - `part`
  - `quit`
- Persisted filter scopes:
  - global across all networks and channels
  - one specific channel
- Notification rules:
  - global mention/direct-message/keyword highlighting
  - muted senders
  - per-channel overrides for default behavior, all messages, mentions only, or muted
  - muted channels still receive transcript messages without unread/highlight noise
  - native macOS/iPadOS notification delivery via `UserNotifications` for eligible highlights
- Script Keychain boundary:
  - named script secrets are stored in Keychain
  - scripts persist an explicit allowlist of readable secret names
  - IRC server and SASL credentials are kept in a separate Keychain namespace
- Client-side PRECIS preparation helpers for:
  - RFC 8266 nicknames
  - RFC 8265 case-mapped usernames
  - RFC 8265 opaque strings
- Swift Testing coverage for scoped filters, PRECIS preparation, IRCv3 negotiation,
  transport-level session registration/reconnect behavior, app-model routing/state
  updates, ISUPPORT parsing, CTCP, SASL chunking/failure handling, and Unicode-safe
  IRC line splitting.
- IRC line parser with support for:
  - IRCv3 tags
  - prefixes
  - named commands
  - numeric replies
  - middle and trailing parameters
- Stable IRCv3 capability defaults for:
  - `account-notify`
  - `account-tag`
  - `away-notify`
  - `batch`
  - `cap-notify`
  - `chghost`
  - `echo-message`
  - `extended-join`
  - `invite-notify`
  - `message-tags`
  - `multi-prefix`
  - `server-time`
  - `setname`
  - `standard-replies`
  - `userhost-in-names`
- `IRCSession` actor using `Network.framework` for:
  - TLS or plain TCP connection setup
  - injectable connection transport for deterministic protocol tests
  - inbound byte buffering into IRC lines
  - parsed async event stream
  - outbound command serialization
  - registration handshake with CAP ACK/NAK-aware capability negotiation
  - CAP 302 multi-line capability discovery and capability gating
  - SASL PLAIN payload chunking
  - terminal failure on SASL credential errors instead of unauthenticated continuation
  - PING/PONG keepalive handling
  - reconnect backoff with single reconnect-task ownership
  - ordered, rate-limited outbound chat queue
- App-model session wiring:
  - add/edit server settings sheet
  - Keychain-backed server/SASL credential storage and migration from older workspace JSON
  - Keychain-backed named script secrets for future JavaScriptCore runtime APIs
  - connect/disconnect controls
  - live `IRCSession.events` routing into buffers
  - channel/private-message buffer creation from incoming traffic
  - server/status buffer for numerics, connection state, parse errors, and outbound commands
  - clearer nickname-error and CAP negotiation status messages
  - CASEMAPPING, CHANTYPES, PREFIX, and CHANMODES handling from ISUPPORT
  - JOIN, PART, QUIT, KICK, NICK, NAMES, and member-mode state updates
  - deterministic routing coverage for multi-network isolation and channel membership edge cases
  - actionable INVITE messages with Join/Dismiss controls
  - WHOIS output mirrored into the target nick/query buffer
  - combined channel settings sheet for topic updates and common mode changes
  - LIST channel-list routing with a searchable channel browser and Join actions
  - IRCv3 account/away/chghost/setname state updates across shared channel memberships
  - active batch tracking for tagged transcript messages
  - CTCP request/reply display and common automatic replies
  - Unicode-safe 512-byte message splitting
  - notification-aware unread/highlight routing
  - platform notification dispatch for highlighted messages in unselected buffers
- Native command palette:
  - `Command-K`
  - switch networks and buffers
  - connect or disconnect
  - add or edit servers
  - run aliases
- Slash command handling:
  - `/join <channel> [key]`
  - `/part [channel] [reason]`
  - `/msg <target> <message>`
  - `/notice <target> <message>`
  - `/query <nick> [message]`
  - `/me <action>`
  - `/nick <nickname>`
  - `/quote <raw server command>`
  - `/alias <cmd> <raw command template>`

Alias templates support `$*` or `{args}` placeholders. If no placeholder is present, typed arguments are appended. Templates ending with `:` append arguments directly for IRC trailing parameters.
- JavaScriptCore script runtime:
  - persisted script definitions
  - event context and runtime decision types
  - `on("event", handler)` and `on(["event"], handler)` registration
  - `event.drop()`, `event.highlight()`, `event.command(raw)`, and `event.reply(text)`
  - `console.log(...)` output routed into the script console
  - constrained `keychain.get(name)` access using per-script allowlists
  - bounded execution with timeout logging and output suppression after deadline expiry
  - import/export of combined scripts and hooks as JSON
  - permission review summaries for scope, events, and script-secret access
  - in-editor API reference and insertable examples
  - outbound command cap per script/event to prevent accidental command floods

## Run

Open `Flume.xcodeproj` and select either the `FlumeMac` or `FlumePad` scheme.

Command-line macOS build:

```sh
xcodebuild -project Flume.xcodeproj -scheme FlumeMac -destination 'platform=macOS' build
```

The original Swift Package executable is also available:

```sh
CLANG_MODULE_CACHE_PATH=.build/module-cache swift run
```

Run parser checks:

```sh
CLANG_MODULE_CACHE_PATH=.build/module-cache swift run ParserCheck
```

If Xcode is installed, open the package directory in Xcode for a native editing and preview workflow.

The app includes an explicit AppKit activation step so `swift run` can bring the window forward during early development. For distribution and fully native launch behavior, FlumeMac should move to an `.app` bundle target with an `Info.plist`, signing, Dock/menu ownership, and window restoration.

Workspace state is saved as JSON under:

```text
~/Library/Application Support/FlumeMac/workspace.json
```

## Architecture Direction

The app should split into four main layers:

- `IRCSession`: socket connection, TLS, SASL, capability negotiation, reconnect, backoff, parsing, and outbound command queue.
- `WorkspaceStore`: networks, buffers, unread state, scrollback persistence, identity settings, aliases, and notification state.
- `ScriptRuntime`: JavaScriptCore-backed sandboxed user scripts with event hooks, filters, transforms, command registration, timers, and scoped permissions.
- `SwiftUI/AppKit UI`: native macOS shell, command palette, theme editor, channel/member panes, transcript rendering, and script console.

## Next Steps

1. Add live smoke testing notes/matrix for Libera, OFTC, and an Ergo test server.
2. Add persistence controls for clearing scrollback and exporting/importing workspace state.
3. Add per-network identity profiles and TLS/certificate controls.
