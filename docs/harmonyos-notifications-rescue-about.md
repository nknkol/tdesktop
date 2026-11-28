# HarmonyOS Native Notifications

## Scope

Telegram Desktop publishes local HarmonyOS notifications while its application
process is running. Offline delivery belongs to Push Kit and is outside this
architecture. Telegram remains the source of truth for notification policy,
privacy, unread state, actions, sounds, and message identity. The HAP entry
module owns Notification Kit calls and HarmonyOS lifecycle integration.

The implementation targets HarmonyOS 6.0.2 API 22 on phone, tablet, and 2-in-1
devices. Every optional system feature is capability-tolerant: failure to
create an icon, sound, action, group, badge, or settings page never prevents a
basic text notification from being published.

## Layers

`Window::Notifications::System` decides whether a message is eligible, whether
it is silent, which details may be shown, and which Telegram actions are
allowed. `Platform::Notifications::Manager` converts the resulting
`NativeManager::NotificationInfo` into a versioned JSON command. Identifiers
that exceed JavaScript's exact integer range are serialized as decimal strings.

`libentry.so` provides the bidirectional boundary:

- C++ calls exported symbols to query synchronous notification permission,
  register the platform-event callback, and enqueue JSON commands.
- N-API thread-safe functions deliver commands to ArkTS.
- ArkTS sends activation, action, reply, permission, operation-result, and
  diagnostic events back through N-API.
- Events arriving before Telegram registers its callback are retained in a
  small bounded FIFO and are dispatched on Telegram's main thread.

`PlatformBridge.ets` performs all asynchronous Notification Kit, image, file,
WantAgent, badge, and settings work. `QAbility.ets` forwards cold-start and
warm-start Wants and rechecks permission when the ability returns to the
foreground.

## Identity And Grouping

Each notification carries the full Telegram identity:

- account session ID
- peer ID
- forum topic root ID
- monoforum/saved-sublist peer ID
- message ID

A stable positive system ID and a full textual label identify the delivered
notification. The textual identity is also stored in Want parameters and
Notification Kit `extraInfo`; it is authoritative if a 31-bit hash collides.
`appMessageId` uses the same identity for local/cloud deduplication compatibility.

`groupName` represents one Telegram notification context: account, peer, forum
topic, and monoforum peer. Messages from the same conversation context are
grouped by HarmonyOS. Different accounts and topics never share a system group.

Clearing does not depend only on process-local bookkeeping. Exact-item
cancellation uses the deterministic ID and label. Topic, saved-sublist,
history, and session clears filter active notifications by Telegram identity
metadata, while clear-all uses `cancelAll()`. This also removes notifications
delivered before manager recreation or retained across an ability restart.
Operation completion updates local bookkeeping; enqueue success is not treated
as publish success.

## Content And Privacy

Telegram composes localized title, subtitle, message text, account suffix,
scheduled-message text, reaction text, poll-vote text, and privacy fallbacks in
the shared native manager. HarmonyOS publishes basic text content with a social
communication slot for audible messages.

When Telegram hides names and photos, the notification contains the generic
Telegram title, protected preview text, and no peer avatar. Login-code spoiler
handling remains in the shared formatter. Platform payloads and diagnostics do
not log message text, reply text, sound bytes, or avatar bytes.

Peer avatars are generated with `Window::Notifications::GenerateUserpic`,
encoded as a bounded PNG, decoded to a PixelMap in ArkTS, and assigned as the
large icon. The image is omitted if it exceeds the Kit limit, decoding fails,
or privacy requires it. The application icon remains the system-provided small
icon fallback.

## Sound Policy

Telegram passes a `silent` decision and, for audible messages, the locally
resolved notification sound. ArkTS stores converted WAV data in an EL1
application files cache and supplies Notification Kit a `uri::` file URI.
Cache keys distinguish Telegram ringtone document IDs and the default sound.

API 22 has no writable per-notification `notificationFlags`; writable sound
suppression starts at API 23. Silent messages therefore use a low-alert
Notification Kit slot and no custom sound. Audible messages use
`SOCIAL_COMMUNICATION` with the cached sound URI. If the custom sound cannot be
materialized, the notification falls back to the system behavior for the
selected slot and records a content-free diagnostic.

Notification Kit exposes no per-notification volume. Telegram's master and
per-chat ringtone volume cannot be transferred to the system notification
renderer, so native notification volume follows system settings. The settings
UI does not claim that Telegram's notification-volume slider controls native
HarmonyOS sounds.

## Actions

A notification exposes no more than the API 22 limit of two action buttons.
Buttons are selected deterministically from the actions allowed by Telegram's
shared `DisplayOptions`:

- inline reply, with `NotificationUserInput`, when text replies are allowed
- mark as read when it is safe to acknowledge the message
- Telegram bot callback buttons for supported callback markup, using stable
  `callbackButton:<row>:<column>` action IDs

The bridge reports the action kind, Telegram notification identity, action ID,
and optional input text. C++ validates all fields and calls
`notificationReplied`, `notificationActionActivated`, or
`notificationActivated` only on the main thread. Telegram revalidates the
session, message, permissions, reply markup coordinates, and callback type
before sending a reply, marking read, or requesting a bot callback answer.

On devices whose notification center does not render user input or action
buttons, the notification remains clickable and all unavailable commands
remain available after opening the chat. Unsupported or malformed action
events are ignored and diagnosed without exposing their content.

## Activation And Lifecycle

Notification body clicks use a `START_ABILITY` WantAgent containing string
identifiers. Both `onCreate` and `onNewWant` feed the same parser, covering cold
and warm activation. The N-API pending-event FIFO bridges the startup interval
before Telegram's notification manager exists.

Telegram activation opens the correct account, chat, forum topic, saved
sublist, and message using the shared notification routing code. Passcode lock
behavior remains authoritative: the application is shown without exposing the
target until unlocked. Successful activation clears the appropriate
conversation notifications.

Action WantAgents use unique request codes and immutable identity parameters so
one notification cannot overwrite another notification's routing data.
Destroyed abilities release or replace N-API thread-safe handlers, and C++
ignores late events while the application is quitting.

## Badge Synchronization

HarmonyOS badge state mirrors `Core::App().unreadBadge()`, including Telegram's
existing include-muted and count-messages policy. The primary HarmonyOS main
window sends the initial value and every `unreadBadgeChanges()` update through
the bridge. ArkTS calls `notificationManager.setBadgeNumber()`, including zero
to clear the badge.

Badge synchronization is independent of whether native notification toasts are
enabled. Failed updates are logged and retried on the next unread-state change
or ability foreground transition. NotificationRequest `badgeNumber` is not
used as an increment because Telegram owns an absolute unread count.

## Permission UX

Notification permission is requested only from an explicit user action that
enables desktop/native notifications. Publishing never repeatedly opens a
permission dialog. The bridge serializes concurrent permission requests and
reports the resulting enabled state.

The notification settings section reflects the synchronous Kit state. When
Telegram notifications are enabled but system permission is disabled, it
offers the localized Open Settings action. On API 22 this uses
`openNotificationSettings(context)` and rechecks permission on foreground,
because the API returning the setting directly is newer than the target SDK.
Denial and unsupported settings-page errors leave Telegram settings intact and
show a truthful disabled-system state.

## Diagnostics And Limits

Every command has an operation ID. C++ logs command enqueue, validated result,
and reason codes; ArkTS logs permission, image, sound, WantAgent, publish,
cancel, group-clear, active-query, badge, and settings failures with
`BusinessError.code`. Logs contain system ID, hashed/group identity, action
kind, and elapsed time, but no user content.

The bridge enforces Notification Kit limits before publishing:

- at most two action buttons
- bounded title/button and serialized command sizes
- bounded PixelMap data
- bounded active notification count and conservative publish rate

Optional-field failures are retried once with a basic notification payload.
Permission denial, unsupported capability error 801, service failures, and
invalid payload errors are distinguished. Diagnostics make clear whether a
command was queued, published, downgraded, cancelled, or rejected.

