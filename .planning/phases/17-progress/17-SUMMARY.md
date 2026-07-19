---
phase: 17
plan: 01-03
subsystem: progress
tags: [nebula-refreshable, nebula-chat-banner, loading-barrier, animation]
requires: []
provides: [PROGRESS-01, PROGRESS-02, PROGRESS-03, A11Y-02]
affects: [chat_page, ai_assistant_page, smart_reply_panel, 6 caller files]
tech-stack:
  added: [NebulaRefreshable, NebulaChatBanner, LoadingBarrier]
  patterns: [Enum-driven dumb component, Stack overlay wrapper, Banner entrance animation]
key-files:
  created:
    - lib/core/widgets/nebula_refreshable.dart (git mv from nebula_list_view.dart)
    - lib/core/widgets/nebula_chat_banner.dart
    - lib/core/widgets/loading_barrier.dart
    - test/core/widgets/nebula_chat_banner_test.dart
    - test/core/widgets/loading_barrier_test.dart
  deleted:
    - lib/core/widgets/refreshable_list_view.dart
    - lib/features/ai/ui/oom_banner.dart
    - lib/features/ai_assistant/ui/widgets/model_loading_overlay.dart
  modified:
    - lib/core/widgets/app_refresh_indicator.dart (@Deprecated)
    - lib/core/widgets/nebula_group.dart (doc comment)
    - lib/features/chat/ui/chat_page.dart (import + banner replacement)
    - lib/features/group/ui/group_list_page.dart (import + class rename)
    - lib/features/conversation/ui/conversation_list_page.dart (import + class rename)
    - lib/features/contact/ui/friend_request_page.dart (import + class rename + isDesktop)
    - lib/features/group/ui/group_info_content.dart (import + class rename)
    - lib/features/contact/ui/add_friend_page.dart (import + class rename)
    - lib/features/group/ui/group_info_page.dart (isDesktop + import)
    - lib/features/ai_assistant/ui/ai_assistant_page.dart (LoadingBarrier)
    - lib/features/ai/ui/smart_reply_panel.dart (RefreshButton)
    - test/features/ai/ui/oom_banner_test.dart (migrated to NebulaChatBanner)
    - test/features/chat/ui/chat_page_test.dart (updated import + assertion)
decisions:
  - D-17-01: NebulaRefreshable = NebulaListView rename + emptyBuilder merge
  - D-17-02: ChatBannerType enum-driven dumb StatelessWidget
  - D-17-03: LoadingBarrier Stack wrapper replaces ModelLoadingOverlay
  - D-17-04: OomBanner Provider consumption stays at page level
  - D-17-05: SlideTransition(150ms) + FadeTransition(250ms) + AnimatedSize
  - D-17-06: RefreshButton directly, no extension needed
metrics:
  duration: ~30 min
  completed_date: 2026-07-19
---

# Phase 17 PROGRESS 进度与横幅 — Summary

**3 plans executed across 2 waves.** Wave 1 (17-01 + 17-02) parallel, Wave 2 (17-03) after 17-01.

## Wave 1: NebulaRefreshable + NebulaChatBanner

### Plan 17-01: NebulaRefreshable

`git mv` preserved history for `nebula_list_view.dart` → `nebula_refreshable.dart`. Class renamed from `NebulaListView` to `NebulaRefreshable`. Added `emptyBuilder` parameter with `LayoutBuilder` + `AlwaysScrollableScrollPhysics` + `SizedBox(height: constraints.maxHeight)` pattern to preserve pull-to-refresh on empty lists.

- `AppRefreshIndicator` annotated `@Deprecated('Use NebulaRefreshable instead')`
- `RefreshableListView` deleted (functionality merged)
- All 6 callers migrated (chat_page, group_list_page, conversation_list_page, friend_request_page, group_info_content, add_friend_page)
- `group_info_page.dart` `AppRefreshIndicator.isDesktop` → `NebulaRefreshable.isDesktop`
- `nebula_group.dart` doc comments updated

### Plan 17-02: NebulaChatBanner

Created `NebulaChatBanner` with `ChatBannerType` enum (syncError/loading/error/oom). Pure `StatelessWidget` (dumb) with `_BannerEntrance` animation wrapper:

- **syncError:** `errorContainer` + `cloud_off_outlined` + inline retry
- **loading:** `tertiaryContainer` + `CircularProgressIndicator`
- **error:** `errorContainer` + `error_outline` + retry
- **oom:** Delegates to `NoticeBox` (warning/critical sub-states)

**Animation (D-17-05):** `SlideTransition(from top, 150ms, fastOutSlowIn)` + `FadeTransition(250ms, easeIn)` + `AnimatedSize(150ms)`. `MediaQuery.disableAnimations` skips all animation.

Fixed: `MediaQuery.of(context)` moved from `initState` to `didChangeDependencies` to avoid Flutter assertion error.

Replaced 3 private chat_page banners (`_ChatSyncErrorBanner`, `_ChatHistoryLoadIndicator`, `_ChatHistoryLoadError`) and `OomBanner` with `NebulaChatBanner`. OOM Provider consumption stays at page level via `Consumer` + `oomMonitorProvider`.

9 widget tests (4 types + retry callback + reduced-motion + light/dark parity).

## Wave 2: LoadingBarrier + RefreshButton

### Plan 17-03: LoadingBarrier + smart_reply_panel

Created `LoadingBarrier` — `Stack` wrapper with conditional overlay:
- `colorScheme.surface.withValues(alpha: 0.85)` backdrop
- Loading state: `CircularProgressIndicator` + message
- Error state: `error_outline` icon + message + retry button

Deleted `ModelLoadingOverlay`; `ai_assistant_page.dart` uses `LoadingBarrier` wrapping the content `Stack`.

`smar‌t_reply_panel.dart`: replaced `_RefreshButton` + `_SpinningRefreshIcon` with `RefreshButton(onRefresh: ...)`.

5 widget tests (idle/loading/error/retry callback/no-retry).

## Deviations from Plan

### Rule 1 - Bug fix: MediaQuery in initState

**Found during:** Plan 17-02 Task 1
**Issue:** `MediaQuery.of(context)` called inside `_BannerEntranceState.initState()` throws Flutter assertion — inherited widgets can't be accessed before `initState` completes.
**Fix:** Moved animation initialization (disableAnimations check + controller.forward) to `didChangeDependencies()` with `_initialized` guard.
**Files modified:** `lib/core/widgets/nebula_chat_banner.dart`
**Commit:** f4f8823

### Rule 2 - Missing import for isDesktop

**Found during:** Plan 17-01 Task 4
**Issue:** `group_info_page.dart` used `NebulaRefreshable.isDesktop` without importing `nebula_refreshable.dart`.
**Fix:** Added `import '../../../core/widgets/nebula_refreshable.dart'` to the file.
**Files modified:** `lib/features/group/ui/group_info_page.dart`
**Commit:** 794ff46

## Self-Check: PASSED

- [x] 3 plans committed individually
- [x] `dart analyze` — 0 errors related to Phase 17 changes (7 pre-existing errors in unrelated test files)
- [x] `flutter test test/core/widgets/` — 141/141 passed
- [x] `flutter test test/core/widgets/nebula_chat_banner_test.dart` — 9/9 passed
- [x] `flutter test test/core/widgets/loading_barrier_test.dart` — 5/5 passed
- [x] `flutter test test/features/ai/ui/oom_banner_test.dart` — 3/3 passed
- [x] `grep -r "refreshable_list_view" lib/ --include="*.dart"` — 0 matches
- [x] `grep -r "oom_banner" lib/ --include="*.dart"` — 0 matches
- [x] `grep -r "model_loading_overlay" lib/ --include="*.dart"` — 0 matches
