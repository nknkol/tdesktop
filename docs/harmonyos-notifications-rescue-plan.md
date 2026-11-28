# HarmonyOS Native Notifications Implementation Plan

## Constraints And Working Rules

- Preserve the dirty worktree. The existing notification edits in the files
  listed below are the starting implementation, not disposable scaffolding.
  Inspect each file's pre-unit diff before editing and never restore or rewrite
  unrelated hunks. In particular, do not touch `core/application.cpp`,
  `logs.cpp`, Harmony build scripts, signing data in
  `harmonyos/build-profile.json5`, submodules, lockfiles, or third-party patches
  unless a build error directly proves a notification-specific change is
  required.
- Run the implementation units sequentially. Units 1-7 intentionally share the
  OHOS manager and ArkTS bridge, so concurrent edits would be incompatible.
- Each unit performs scoped static/parser tests and `git diff --check` for its
  touched files. Do not run the full Docker Telegram build after every unit;
  Phase 5 runs one integrated Debug build after Unit 8. An available HAP
  type-check may run at unit boundaries because it is the fastest way to catch
  ArkTS API-shape errors, but lack of a local Hvigor executable is recorded
  rather than worked around by editing project/signing files.
- Keep identity integers that may exceed JavaScript's exact range as validated
  decimal strings. Keep all text files LF-only and UTF-8 without BOM in this
  WSL checkout.
- Target HarmonyOS 6.0.2 API 22. Do not use writable
  `notificationFlags.soundEnabled`, `openNotificationSettingsWithResult`, or
  other API 23 declarations. Optional feature failure must degrade to a basic,
  body-clickable text notification.
- Do not add offline delivery, Push Kit, a notification runtime permission in
  `module.json5`, or Telegram API behavior in ArkTS.
- Do not log title, subtitle, body, reply text, avatar bytes, sound bytes, or
  full serialized commands/events. Logs may contain operation ID, system ID,
  identity/group hashes, action kind, stage, error code, downgrade reason, and
  elapsed time.

## Protocol Contract

All commands and events use a JSON envelope with `version: 1` and a bounded
`type`. Every command that expects completion carries a nonzero decimal-string
`operationId`; activation/action/reply events instead carry their notification
identity and never invent an operation ID.
Notification identity is the object `{ sessionId, peerId, topicRootId,
monoforumPeerId, messageId }`, with every value encoded as a decimal string.
Each published notification also has a deterministic positive 31-bit base ID,
a full textual `label`, an `appMessageId`, and a conversation `groupName`.
Because API 22 documents numeric ID as preferential when both ID and label are
present, ArkTS must query active Telegram notifications before publish and
resolve an occupied base-ID/different-label collision by bounded deterministic
probing. The actual selected ID is returned in `operation.result`; exact and
scoped clears locate the authoritative label/metadata before cancelling, so
they remain safe after a restart and never delete the colliding notification.

Commands:

- `notification.publish`: identity, system identity, group, privacy-safe text,
  `silent`, optional bounded base64 PNG avatar, optional sound `{ cacheKey,
  wav }`, and an ordered action list.
- `notification.cancel`: exact `id` and `label`.
- `notification.cancelScope`: scope kind plus the identity fields needed for
  topic, sublist, history, or session filtering.
- `notification.cancelAll`, `badge.set`, `permission.request`,
  `permission.query`, and `notification.openSettings`.
- `bridge.release` only if explicit ArkTS-side teardown cannot be represented by
  the N-API unregister function in Unit 1.

Events:

- `notification.activate`, `notification.action`, and `notification.reply`
  carry the full identity. Action events include only a recognized action kind
  and stable action ID; reply events additionally include a bounded reply.
- `operation.result` carries operation ID, command type, success, the actual
  system ID where applicable, optional downgrade stage/reason, and numeric
  `BusinessError.code`.
- `permission.state` carries `enabled` and a reason such as `query`,
  `request`, or `foreground`.
- `bridge.ready` carries a bridge-generation token and the set of validated
  sound cache keys available in the bounded persistent cache.
- `bridge.diagnostic` is content-free and bounded.

Parsing must reject unsupported versions, missing or wrong-typed properties,
invalid/zero mandatory IDs, negative/out-of-range system IDs, malformed action
IDs, oversized strings/base64, and replies beyond the chosen input limit.
Validation must use explicit integer ranges matching `SessionId`, `PeerId`,
`MsgId`, Notification Kit IDs, and badge counts; optional topic/sublist IDs may
be zero. Envelope validation happens before any content-bearing field is
copied into diagnostics.

## Unit 1: Versioned Transport, Validation, And Lifecycle

**Files**

- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.h`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/cpp/hello.cpp`
- `harmonyos/entry/src/main/cpp/types/libentry/index.d.ts`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
- `harmonyos/entry/src/main/ets/qability/QAbility.ets`

**Implementation**

1. Introduce small C++ helpers for envelope construction, monotonic operation
   IDs, string-based identity serialization, bounded JSON parsing, event
   dispatch, and content-free logging. Replace the activation-only parser with
   a discriminated parser for activation, action, reply, permission, operation
   result, bridge-ready, and diagnostic events. Dispatch accepted Telegram
   events with `crl::on_main`; on the main thread recheck `Core::Quitting()`,
   reacquire the current manager, and ignore results whose operation/generation
   is no longer owned by it.
2. Give the OHOS manager explicit construction/destruction or an equivalent
   lifetime owner so the static C callback is registered while usable and
   detached with `TelegramRegisterPlatformEventHandler(nullptr)` during
   teardown. The C callback must not capture a manager pointer. Manager
   recreation must re-register it, and the entry FIFO must safely retain the
   bounded cold-start interval.
3. Extend the N-API module with `unregisterPlatformHandler()` (and its
   TypeScript declaration), replace/unregister the ArkTS command thread-safe
   function under synchronization, and acquire a TSFN reference before a
   sender drops that synchronization so replacement cannot release a handler
   concurrently with queueing. Abort/release the old TSFN only after it is no
   longer publishable, retain the bounded pre-registration event FIFO, and
   bound command/event byte sizes before allocation. Ensure every failed
   nonblocking queue path frees its allocation and releases its acquired
   reference.
4. Define matching strict ArkTS command interfaces and a single parse/validate
   entry point. Unknown versions/types report a bounded diagnostic/result when
   possible and are otherwise ignored.
5. Make `QAbility.onDestroy()` detach the ArkTS handler before clearing the
   bridge and before/while delegating to Qt teardown in the ordering required
   by the actual `qpa.handleAbilityOnDestroy()` return type. Preserve cold-start
   and warm-start activation ordering. Remove or redact the existing
   `JSON.stringify(want.parameters)` logs in `onCreate()` and `onNewWant()`:
   full Wants contain Telegram routing identity and later may contain reply
   input, so logs may record only activation kind and validation outcome.

**Degradation**

- If either thread-safe function is absent, closing, full, or rejects a call,
  return queue failure without updating C++ delivery state. Pending activation
  events remain capped and oldest-first; malformed or late events are ignored.

**Checks**

- Run the available HAP type-check and any focused native compile/test target;
  defer the full Telegram Debug build to Phase 5. Exercise malformed JSON,
  unsupported version, an over-limit payload,
  handler replacement, unregister/re-register, and event-before-registration
  with focused parser/transport tests where the build permits; otherwise
  record these as device/manual checks.
- Confirm `git diff --check`, inspect all OHOS notification log call sites
  including pre-existing dirty hunks, and verify no full Want, command, event,
  identity label, or content-bearing field is logged.

**Dependency**

- None. This is the foundation for every later unit.

**Documentation**

- Keep the protocol table above synchronized if implementation discoveries
  require a field-name change. Record final limits and teardown semantics in
  the unit result log; no user-facing documentation change is expected.

## Unit 2: Reliable Publication Identity, Grouping, Results, And Clearing

**Files**

- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.h`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`

**Implementation**

1. Centralize identity generation in C++: positive 31-bit base system ID,
   authoritative full `label`, collision-resistant bounded
   `appMessageId`, and a `groupName` derived from session, peer, topic root, and
   monoforum peer. Put the same string identity into Want parameters and
   `NotificationRequest.extraInfo`.
2. Before publishing, query active Telegram-tagged requests for the base ID.
   Reuse it only for the same authoritative label; otherwise choose an unused
   positive ID by bounded deterministic probing and fail safely if the probe
   budget is exhausted. Publish `BASIC_TEXT` without asking for permission. Use
   `SOCIAL_COMMUNICATION` initially for audible payloads, preserve
   `tapDismissed`, and attach the body `START_ABILITY` WantAgent. Cap title,
   subtitle, body, label, group, and total serialized command sizes before
   enqueue.
3. Emit `operation.result` only after Notification Kit completes. Maintain
   C++ pending operations separately from successfully published identities;
   queue acceptance is diagnostic state only. Add a conservative pending and
   active count/rate guard that drops or coalesces safely without blocking the
   UI thread.
4. Make exact cancellation independent of local bookkeeping: query active
   Telegram-tagged requests, match the authoritative label/identity metadata,
   and cancel the actual resolved `id` plus `label`. Implement
   `notification.cancelScope` through the same
   `getActiveNotifications()`, accepting only this app's Telegram-tagged
   entries, parsing their `extraInfo`, filtering by the requested
   topic/sublist/history/session identity, and cancelling exact matches.
   `cancelGroup()` may optimize an exact conversation context but must not
   replace metadata filtering for broader scopes. Keep `cancelAll()` for
   Telegram's all-notifications operation.
5. Reconcile local bookkeeping from successful publish/cancel result events.
   Clearing must work for notifications retained across manager or ability
   recreation and must not be gated by the process-local set.

**Degradation**

- Failure to create a WantAgent still permits publication as text, but yields
  no click action and is reported as downgraded. A collision in the 31-bit base
  ID is resolved before publication and all clearing trusts validated
  label/metadata rather than the hash alone. Active-query failure leaves
  notifications in place and reports the operation failure rather than
  publishing over, or falsely claiming to clear, an ambiguous ID.

**Checks**

- Add focused tests for stable IDs/groups, account/topic/sublist separation,
  JavaScript-unsafe identity values, label/hash collision filtering, result
  correlation, exact cancel before local bookkeeping exists, and each scoped
  clear predicate.
- Run the available HAP type-check and focused identity/parser tests; defer the
  full Telegram Debug build to Phase 5. On device, verify same-topic grouping,
  cross-topic/account separation, exact read clears, history/session clears
  after ability restart, and body click in foreground/background/cold start.

**Dependency**

- Unit 1 protocol and lifecycle.

**Documentation**

- Record the authoritative metadata keys, retained-notification behavior, and
  grouping test results in the unit result log. Do not edit general Harmony
  build documentation.

## Unit 3: Privacy-Safe Avatars And Optional-Payload Downgrade

**Files**

- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`

**Implementation**

1. Use `Window::Notifications::GenerateUserpic` and the supplied
   `Ui::PeerUserpicView` only when `DisplayOptions.hideNameAndPhoto` is false.
   Render at a style-scaled or established notification-userpic size, encode
   PNG in memory, and base64 it only below conservative encoded and command
   limits. Never send an avatar for hidden identity.
2. Decode the bounded bytes with Image Kit into a PixelMap, verify
   `getPixelBytesNumber()` is at most the API 22 192 KB limit, and assign it as
   `largeIcon`. Always release image source/PixelMap resources after publish
   completion where the SDK contract allows.
3. Factor ArkTS request construction so an error classified to the decoded
   icon can retry exactly once as the same notification without `largeIcon`,
   preserving WantAgent, actions, and sound. Return a successful downgraded
   result distinct from first-attempt failure. A general publish/service error
   does not prove the icon is bad and must not trigger this retry.

**Degradation**

- Missing photo, PNG encode/base64 failure, decode failure, excessive pixel
  size, unsupported icon rendering, or retryable publish rejection omits the
  large icon. The system application icon remains the small-icon fallback and
  text publication continues.

**Checks**

- Test privacy gating and encoded-size boundaries in C++; test invalid base64,
  oversized image, decode failure, and single-retry behavior in ArkTS where
  feasible.
- On phone, tablet, and 2-in-1/PC targets, check a normal avatar, generated
  initials avatar, hidden-name mode, and a device that ignores `largeIcon`.

**Dependency**

- Unit 2 request builder and operation results.

**Documentation**

- Record the chosen encoded and decoded limits plus device rendering support in
  the result log. No localization or user documentation is needed.

## Unit 4: API 22 Sound And Silent Policy

**Files**

- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`

**Implementation**

1. Resolve `NotificationInfo.sound` only for audible notifications. Derive a
   bounded cache key from `LocalSound.id` plus a digest of the resolved WAV so
   changed/default-fallback bytes cannot reuse stale content. Send bounded WAV
   bytes until a successful materialization result or `bridge.ready` cache
   inventory acknowledges that exact key; subsequent notifications send the
   key only. Clear only in-memory acknowledgements when the bridge generation
   changes, while accepting the new bridge's validated persistent inventory.
2. In ArkTS, create a size/count-bounded notification-sound cache under the
   application EL1
   `filesDir`, sanitize/hash cache names, atomically materialize the bounded WAV,
   and convert its path with File URI Kit to the required `uri::` sound value.
   Reuse existing files only after validating the key, size, and format header;
   prune stale entries deterministically. Never log paths containing user data
   or sound bytes.
3. Publish audible notifications with `SOCIAL_COMMUNICATION` and the cached
   sound URI. Publish silent notifications with a low-alert API 22 slot such as
   `CONTENT_INFORMATION`, omit `sound`, and do not attempt to write the
   read-only API 22 `notificationFlags.soundEnabled`.
4. Keep `VolumeSupported()` false and leave Telegram's in-process sound
   callback unused for native OHOS notification sounds, avoiding duplicate
   playback.

**Degradation**

- If sound resolution, transfer, file creation, URI conversion, or a
  classified custom-sound validation/publication error occurs, retry once
  without custom sound using the selected slot's system behavior. Do not strip
  sound for permission, transport, rate-limit, or general service errors. API
  22 silent delivery may reduce banner prominence as well as sound; record this
  honestly and do not emulate a high-alert silent notification.

**Checks**

- Test empty/default/custom sound, cache-key separation, byte/path limits,
  repeated cache use, corrupt cache replacement, file failure, and silent
  request construction.
- Device-check audible default/custom ringtone, muted peer, silent message,
  Telegram sound toggle, system volume changes, and absence of duplicate
  playback. Confirm the code does not claim support for Telegram's ringtone
  volume sliders.

**Dependency**

- Unit 3 optional-field downgrade path.

**Documentation**

- Record that system volume controls native OHOS playback and the API 22
  low-alert silent compromise in the result log. Update a notification-specific
  user document only if one already exists; do not modify unrelated
  `scripts/harmony/README.md`.

## Unit 5: Inline Reply, Mark Read, And Bot Callback Actions

**Files**

- `Telegram/SourceFiles/window/notifications_manager.cpp`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
- `harmonyos/entry/src/main/ets/qability/QAbility.ets`

**Implementation**

1. Extend `AllowNotificationActions()` to permit OHOS while retaining the
   existing Telegram service-peer restriction for callback markup. Do not
   weaken shared `DisplayOptions` privacy/permission decisions or duplicate
   live-message validation.
2. In C++, select at most two actions deterministically from allowed
   capabilities: inline reply when `options.hideReplyButton` is false, mark as
   read when `options.hideMarkAsRead` is false, then callback buttons in stable
   row/column order. Preserve stable callback IDs and bounded localized button
   text; log only dropped action kinds/counts.
3. Build a distinct immutable `START_ABILITY` WantAgent per body/action using a
   stable unique Want URI containing a bounded digest of full identity,
   action kind, and action ID, plus a collision-resistant request-code
   derivation. Do not rely on request code or mutable parameters alone, and do
   not use `UPDATE_PRESENT_FLAG` in a way that can overwrite another
   notification's routing data. Carry full string identity, explicit action
   kind/ID, and a stable reply `inputKey`. Use API 22
   `NotificationActionButton.userInput`; never exceed two buttons.
4. Replace QAbility's body-only handler with one parser used by both
   `onCreate()` and `onNewWant()`. Extract the reply value only for the expected
   input key, distinguish body/action/reply events, and send them through the
   existing FIFO-safe N-API event path.
5. C++ validates the event, identity, action kind/ID, and bounded nonempty reply
   before calling `notificationReplied`,
   `notificationActionActivated`, or `notificationActivated` on the main
   thread. Missing reply input is a no-op, not the established empty-reply
   mark-read path. Shared Telegram code remains responsible for session,
   message, topic/sublist, permissions, markup coordinate, and callback-type
   revalidation.

**Degradation**

- If WantAgent or action construction fails, drop that action and keep the body
  click. If the device UI omits buttons or inline input, opening the chat
  remains fully functional. Malformed, stale, or unsupported action Wants are
  ignored and diagnosed without revealing input.

**Checks**

- Test deterministic two-action truncation, callback ID bounds, request-code
  uniqueness inputs, missing/wrong reply key, oversized/empty reply, malformed
  coordinates, and event dispatch kind.
- Device-check reply, mark read, callback, body click, foreground/background/
  cold activation, two simultaneous notifications, passcode lock, deleted
  message, and devices that do not render actions. Verify mark read cannot send
  an unintended empty chat message except through the existing intentional
  endpoint behavior.

**Dependency**

- Units 1-4, especially validated events and request downgrade.

**Documentation**

- Record actual PC/2-in-1 action and input support in the result log. No new
  localization is expected because action text comes from existing shared
  strings/message markup.

## Unit 6: Absolute Badge Synchronization

**Files**

- `Telegram/SourceFiles/platform/ohos/main_window_ohos.h`
- `Telegram/SourceFiles/platform/ohos/main_window_ohos.cpp`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.h`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
- `harmonyos/entry/src/main/ets/qability/QAbility.ets`

**Implementation**

1. Override `Platform::MainWindow::unreadCounterChangedHook()`, return
   immediately unless `isPrimary()`, and send the absolute, nonnegative
   `Core::App().unreadBadge()` value, including zero, through a platform
   `badge.set` helper. Rely on the base window's existing initial invocation
   and `unreadBadgeChanges()` subscription; do not add a second domain
   subscription or modify `core/application.cpp`.
2. Have ArkTS call `notificationManager.setBadgeNumber()` independently of
   toast preference and notification permission, emit operation results, and
   retain the latest failed absolute value for retry.
3. Store the latest desired badge value on the C++ owner, not only the
   destructible ability bridge. On `bridge.ready`/foreground re-send that
   absolute value after permission refresh. Coalesce obsolete pending badge
   operations by generation/sequence so older results cannot restore stale
   counts or clear a newer failure.

**Degradation**

- Treat API error 801/device non-support as an unsupported badge capability,
  not a reason to disable notifications. Other failures retry on the next
  unread change or foreground transition; Telegram's unread source of truth is
  unchanged.

**Checks**

- Test initial nonzero value, increment/decrement, zero clear, include-muted
  and count-messages policy changes, stale result ordering, failure/retry, and
  manager/ability recreation.
- Run the available HAP type-check and focused badge sequencing tests; defer
  the full Telegram Debug build to Phase 5. Device-check badge appearance/clear
  on all declared form factors.

**Dependency**

- Unit 1 operation protocol. Run after Unit 5 to avoid overlapping bridge edits.

**Documentation**

- Record device support and error-801 behavior in the result log. No settings
  or localization change is needed.

## Unit 7: Explicit Permission UX And Foreground Refresh

**Files**

- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.h`
- `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`
- `Telegram/SourceFiles/settings/sections/settings_notifications.cpp`
- `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
- `harmonyos/entry/src/main/ets/qability/QAbility.ets`
- `Telegram/Resources/langs/lang.strings` only if no existing string can
  truthfully describe the disabled system state

**Implementation**

1. Expose the current synchronous permission state plus an OHOS-only reactive
   change producer and platform helpers for explicit request, query, and Open
   Settings. Seed the reactive cache from
   `OH_Notification_IsNotificationEnabled()`, refresh it from validated
   `permission.state` events, and suppress duplicate emissions. Keep the
   producer's state/lifetime outside a settings widget so manager recreation
   cannot leave the UI subscribed to destroyed storage.
2. Keep permission requests only in the existing explicit user-toggle paths
   that enable desktop/native notifications. Serialize concurrent ArkTS
   requests, share one completion among concurrent callers, and emit the final
   enabled state; denial leaves Telegram settings enabled and truthful rather
   than automatically opening Settings. A request result must be associated
   with the current bridge generation before it changes cached state.
3. Remove `ensurePermission()` and all permission prompts from publish.
   Publishing while disabled returns a permission-disabled operation result.
4. In the native notifications settings subsection, reactively show a disabled
   system-permission state and an `lng_settings_open_system_settings` action
   when Telegram native notifications are selected but Kit permission is off.
   The action sends `notification.openSettings`; it must not toggle Telegram's
   preference or claim that permission was granted.
5. `QAbility.onForeground()` asks the bridge to emit a fresh permission query
   after the command handler is registered and signals C++ to resend the
   current badge. Because API 22 lacks
   `openNotificationSettingsWithResult`, the foreground query is the only
   success signal after Settings returns.

**Degradation**

- Denial, error 801, service failure, or an unavailable settings page keeps
  Telegram's preference intact, reports the actual disabled/unsupported state,
  and never loops a dialog. If the bridge is unavailable, synchronous state is
  false and the row remains actionable only when the platform helper can queue
  the command.

**Checks**

- Test first explicit enable, concurrent request coalescing, denial, repeated
  publish while denied with no prompt, Open Settings failure, foreground
  refresh, external permission revocation, and settings widget lifetime.
- Device-check both desktop and native toggle paths, deny/allow flows, return
  from system settings, and no message-arrival permission dialog.

**Dependency**

- Units 1, 2, and 6 event/result and foreground paths.

**Documentation**

- Prefer the existing `lng_settings_open_system_settings`. Add one narrowly
  scoped localization key only if a visible disabled-state label is required,
  then include generated localization outputs required by the normal build.
  Record API 22 foreground-refresh behavior in the result log.

## Unit 8: Limits, Diagnostics, Integrated Verification, And Scope Audit

**Files**

- Notification files changed by Units 1-7
- `.ai/harmony-notifications/a/` phase result/review artifacts
- `harmonyos/entry/src/main/cpp/CMakeLists.txt` only if a concrete required
  Notification/Image/File Kit native link is proven by the build
- `harmonyos/entry/src/main/module.json5` only if HAP validation proves a
  notification-specific declaration is required

**Implementation**

1. Consolidate named limits for command/event bytes, active/pending count,
   publish rate, title/body/action/reply lengths, avatar encoding/pixels, and
   sound bytes/cache files. Put transport limits in the N-API boundary and
   semantic limits in the parser/request builder; ensure every boundary fails
   predictably before unbounded allocation.
2. Standardize operation timing and content-free reason codes across enqueue,
   parse, permission, WantAgent, icon, sound, publish, downgrade, active query,
   cancel, action, badge, and settings stages. Distinguish queue acceptance,
   successful publication, successful downgraded publication, cancellation,
   permission rejection, unsupported 801, invalid payload, and service failure.
3. Audit privacy and lifecycle: hidden-name payloads contain no avatar or peer
   title, serialized identities remain strings, logs contain no routing or
   content data, `extraInfo` contains only the minimum Telegram routing/tag
   metadata needed for safe clearing and no title/body/reply/media data,
   callbacks/TSFNs are detached, and late results cannot access a destroyed
   manager or bridge.
4. Audit the final diff against the original dirty-worktree inventory. Revert
   none of the user's pre-existing changes; remove only notification code
   introduced by these units if it is obsolete. Do not normalize or rewrite
   unrelated dirty files.

**Degradation**

- Only errors classified to a specific optional field retry once with that
  field removed; preserve other valid optional fields where possible. Hard
  permission, transport, service, general payload, rate, and size failures are
  surfaced diagnostically without retry loops, blocking the UI, or claiming
  success.

**Checks**

1. Run focused parser/identity/limit tests added by the implementation.
2. Run the Harmony HAP type-check/build through the repository's available
   DevEco/Hvigor toolchain. First record the exact discovered command in the
   build result; this checkout has Hvigor project files but no checked-in
   `hvigorw`, so do not invent a wrapper command or edit build/signing files
   merely to obtain one.
3. Run the repository's WSL/Linux Debug Docker entry point
   `Telegram/build/docker/centos_env/build_debug.sh`, because the configured
   tree may not be valid for native Windows CMake. If the parent did not request
   a build, defer this command to the designated build-verification phase.
4. Run `git diff --check`, check all touched project text files are LF and
   UTF-8 without BOM, and inspect the scoped diff for content-bearing logs.
5. Execute the device matrix: phone, tablet, and 2-in-1/PC; permission
   allow/deny/revoke; app foreground/background/cold start; normal/private/
   silent/custom-sound notifications; avatar supported/ignored; grouping and
   every clear scope; reply/read/callback supported/ignored; badge set/clear;
   bridge/ability recreation; burst/limit behavior.
6. Do not claim runtime support for icon, grouping, inline input, buttons, or
   badges on a device class until that device check passes. Record untestable
   cases as residual runtime validation, with body-click/basic-text fallback
   verified separately.

**Phase acceptance**

- Each implementation unit must leave a short result log naming the exact
  touched files, checks actually run, device-only checks deferred, and any
  dirty hunks deliberately preserved. A unit is complete only when its
  protocol table/limits remain synchronized and its automated checks pass or a
  concrete external-tool/device blocker is recorded.
- Unit 8 performs integration/audit only. It may fix notification-scoped
  defects found by its checks, but it must not become the first implementation
  point for limits, lifecycle, collision handling, privacy redaction, or retry
  classification promised by Units 1-7.

**Dependency**

- Units 1-7 complete.

**Documentation**

- Update `.ai/harmony-notifications/about.md` only if implementation evidence
  changes the intended architecture, and record exact build/device results in
  the phase result and review artifacts. Do not modify unrelated Harmony
  scripts or signing documentation.

## Completion Gate

- All eight units are implemented in order and their checks/results are
  recorded.
- A queued command is never reported as a published notification.
- Retained notifications clear correctly without process-local authority.
- Message arrival never requests permission.
- Silent API 22 notifications use the documented low-alert degradation; native
  system volume remains outside Telegram's control.
- Every action is bounded, validated, main-thread dispatched, and has body-click
  fallback.
- Badge state is absolute and permission-independent.
- The final scoped diff preserves unrelated dirty work, passes available builds
  and static checks, and lists any device-only validation still outstanding.
