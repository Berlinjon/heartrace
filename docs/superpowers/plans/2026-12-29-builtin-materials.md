# Built-in CEFR A1–C2 Listening Materials Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add 6 original CEFR-graded (A1–C2) bilingual listening materials bundled in `assets/builtin/`, with a `BuiltinMaterialsPage` picker and entry points in `LibraryPage`.

**Architecture:** Six clean-room original MP3 + bilingual SRT pairs are generated via TTS into `assets/builtin/` and registered in `pubspec.yaml`. A new `builtin_materials.dart` defines `BuiltinMaterial`, `kBuiltinMaterials`, and `BuiltinMaterialsService` (reusing `AppDatabase.insertMediaWithLines` and `parseSubtitle`/`splitBilingual`, with no DB schema change). `BuiltinMaterialsPage` lets users add items individually or all at once, detecting already-installed items via the `builtin_<id>_` path prefix, and is reachable from both the `LibraryPage` AppBar and empty state.

**Tech Stack:** Flutter/Dart, Riverpod (`flutter_riverpod`), Drift (`AppDatabase` v2, no migration), Material 3 (`material_ui`), Python 3 (`edge-tts` + `ffmpeg` for asset generation).

**Spec:** [2026-12-29-builtin-materials-design.md](file:///home/antigravity/Berlinjon/tingjian/docs/superpowers/specs/2026-12-29-builtin-materials-design.md)

## Global Constraints
- 100% clean-room original: zero code, audio, SRT, or word-timestamp files copied from `Echo-Loop` (PolyForm Noncommercial 1.0.0).
- Offline-first: all 6 MP3 + bilingual SRT files bundled in `assets/builtin/`, total added audio size kept under ~2.5 MB (mono 64 kbps MP3).
- No database schema migration: keep `AppDatabase.schemaVersion == 2`; identify installed built-in items by `audioRelPath` containing `builtin_${item.id}_`.
- Preserve existing `assets/sample/sample_en.mp3`, `sample_bilingual.srt`, `SampleDataService`, and all existing tests (`load_sample_material_btn`).
- Bilingual SRT only (no `.words.json`), 7 cues per material, monotonically increasing timestamps, non-empty `en` and `zh` on every cue.

## Review Focus
- Duplicate tap on "添加" or "全部添加" while busy: should be ignored while in flight and skip items already installed.
- Partial/deleted reinstall: if a user deletes one built-in item from the library, `isInstalled` must flip back to false and allow re-adding only that item.
- Corrupt/missing asset during `install`: must clean up the created `media/builtin_<id>_<ts>/` directory and rethrow without inserting a DB row.
- Empty SRT or malformed subtitle asset: `install` must fail cleanly and clean up its temp directory rather than inserting 0 cues silently.
- Existing library items imported by the user with the same title as a built-in item: must NOT be misclassified as that built-in item (checked via `audioRelPath` prefix, not `title`).

---

### Task 1: Generate 6 original A1–C2 MP3 + bilingual SRT assets

**Files:**
- Create: `assets/builtin/a1_coffee_shop.mp3`, `assets/builtin/a1_coffee_shop.srt`
- Create: `assets/builtin/a2_weekend_trip.mp3`, `assets/builtin/a2_weekend_trip.srt`
- Create: `assets/builtin/b1_remote_work.mp3`, `assets/builtin/b1_remote_work.srt`
- Create: `assets/builtin/b2_team_feedback.mp3`, `assets/builtin/b2_team_feedback.srt`
- Create: `assets/builtin/c1_city_library.mp3`, `assets/builtin/c1_city_library.srt`
- Create: `assets/builtin/c2_digital_attention.mp3`, `assets/builtin/c2_digital_attention.srt`
- Modify: `pubspec.yaml` (register `assets/builtin/`)
- Test: `test/builtin_assets_test.dart`

**Interfaces:**
- Produces: 12 bundled asset files under `assets/builtin/` matching the 6 IDs in the spec (`a1_coffee_shop`, `a2_weekend_trip`, `b1_remote_work`, `b2_team_feedback`, `c1_city_library`, `c2_digital_attention`), each MP3 readable and each SRT parseable by `parseSubtitle` + `splitBilingual` into 7 valid bilingual cues.

- [ ] **Step 1: Write the failing asset validation test in `test/builtin_assets_test.dart`**

Assert that for each of the 6 IDs:
- `assets/builtin/<id>.mp3` exists and `lengthSync() > 10000`.
- Total size of all 6 MP3 files is `<= 2621440` bytes (2.5 MB).
- `assets/builtin/<id>.srt` exists, `splitBilingual(parseSubtitle(raw))` yields exactly 7 cues, each with non-empty `en` and `zh`, `startMs < endMs`, and `cue[i].startMs >= cue[i - 1].endMs`.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/builtin_assets_test.dart`
Expected: FAIL (asset files do not exist yet).

- [ ] **Step 3: Install/prepare TTS tooling and generate the 6 original scripts, MP3s, and aligned bilingual SRTs**

Check/install `edge-tts` and `ffmpeg` (if unavailable, report clearly and ask before substituting). Write a one-off generation script in the conversation scratch directory that:
- Synthesizes each of the 7 original English sentences per material with a clear natural English voice (varying voice/rate appropriately for A1–C2).
- Concatenates them with short natural silence pauses into mono 64 kbps MP3 under `assets/builtin/<id>.mp3`.
- Writes exact sentence-aligned bilingual SRT (`en\nzh` per block) to `assets/builtin/<id>.srt`.
- Add `- assets/builtin/` to `flutter.assets` in `pubspec.yaml`.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/builtin_assets_test.dart`
Expected: PASS.

---

### Task 2: Implement `BuiltinMaterial` catalog and `BuiltinMaterialsService`

**Files:**
- Create: `lib/features/library/builtin_materials.dart`
- Modify: `lib/features/library/library_providers.dart`
- Test: `test/builtin_materials_test.dart`

**Interfaces:**
- Consumes: `AppDatabase` (`insertMediaWithLines`, `MediaItem`, `SubtitleLinesCompanion`), `parseSubtitle`, `splitBilingual`, `BilingualCue`.
- Produces:
  - `class BuiltinMaterial` (`id`, `level`, `title`, `summary`, `audioAsset`, `subtitleAsset`, `durationSec`, `cueCount`)
  - `const List<BuiltinMaterial> kBuiltinMaterials` (6 items ordered A1 → C2, with `durationSec` matching generated MP3 durations)
  - `class BuiltinMaterialsService({required AppDatabase db, required Directory docsDir, AssetBundle? bundle})`
    - `bool isInstalled(BuiltinMaterial item, List<MediaItem> existing)` — checks `m.audioRelPath.contains('builtin_${item.id}_')`
    - `Future<int> install(BuiltinMaterial item)`
    - `Future<int> installAll(List<MediaItem> existing)` — returns count of newly installed items
  - `final builtinMaterialsServiceProvider = FutureProvider<BuiltinMaterialsService>(...)` in `library_providers.dart`

- [ ] **Step 1: Write the failing unit tests in `test/builtin_materials_test.dart`**

Tests to include:
- `kBuiltinMaterials` contains 6 items in order `['A1', 'A2', 'B1', 'B2', 'C1', 'C2']` with unique `id`s and `cueCount == 7`.
- `isInstalled` matches by `audioRelPath` containing `builtin_<id>_` and does NOT match an imported item with the same `title` and a non-builtin path.
- `install` copies audio into `<docsDir>/media/builtin_<id>_<ts>/audio.mp3`, parses bilingual SRT, inserts 1 `MediaItem` and 7 `SubtitleLines`.
- `install` cleans up its created directory and rethrows without inserting a DB row if asset loading fails or SRT parses to 0 cues.
- `installAll` skips already-installed items and returns the count of newly inserted items; re-adding works after a row is deleted.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/builtin_materials_test.dart`
Expected: FAIL (`builtin_materials.dart` does not exist).

- [ ] **Step 3: Implement `lib/features/library/builtin_materials.dart` and register `builtinMaterialsServiceProvider` in `lib/features/library/library_providers.dart`**

Follow the same style and error-cleanup pattern as `SampleDataService` in `lib/features/library/sample_data.dart`. Throw `StateError` if parsed subtitle cues are empty.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/builtin_materials_test.dart`
Expected: PASS.

---

### Task 3: Build `BuiltinMaterialsPage` and wire entry points in `LibraryPage`

**Files:**
- Create: `lib/features/library/builtin_materials_page.dart`
- Modify: `lib/features/library/library_page.dart`
- Test: `test/builtin_materials_page_test.dart`

**Interfaces:**
- Consumes: `kBuiltinMaterials`, `BuiltinMaterial`, `builtinMaterialsServiceProvider`, `mediaListProvider` from `library_providers.dart`.
- Produces:
  - `class BuiltinMaterialsPage extends ConsumerStatefulWidget`
  - AppBar action button on `LibraryPage` (tooltip `'内置素材'`, key `ValueKey('open_builtin_materials_btn')`)
  - Empty-state button on `LibraryPage` (`'浏览内置素材 (A1–C2)'`, key `ValueKey('empty_browse_builtin_btn')`), keeping `ValueKey('load_sample_material_btn')` intact.
  - Per-item button keys `ValueKey('builtin_add_${item.id}')` and AppBar batch button `ValueKey('builtin_add_all_btn')`.

- [ ] **Step 1: Write the failing widget tests in `test/builtin_materials_page_test.dart`**

Tests to include:
- `LibraryPage` empty state displays both `load_sample_material_btn` and `empty_browse_builtin_btn`; tapping `empty_browse_builtin_btn` or AppBar `open_builtin_materials_btn` navigates to `BuiltinMaterialsPage`.
- `BuiltinMaterialsPage` renders all 6 CEFR badges (`A1`–`C2`) and titles.
- Tapping `builtin_add_a1_coffee_shop` installs that item, shows SnackBar `'已添加到资料库'`, and updates the button state to `'已添加'`.
- Tapping `builtin_add_all_btn` installs only the remaining uninstalled items and disables itself with `'已全部添加'` once all 6 are installed.
- Repeated taps while busy are ignored.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/builtin_materials_page_test.dart`
Expected: FAIL (`BuiltinMaterialsPage` does not exist).

- [ ] **Step 3: Implement `lib/features/library/builtin_materials_page.dart` and update `lib/features/library/library_page.dart`**

Use Material 3 `Card`, color-coded CEFR level badge (`A1`/`A2` primary/teal, `B1`/`B2` secondary/amber, `C1`/`C2` tertiary/deep accent derived from `ColorScheme`), `ListView.separated`, SnackBar feedback, and `_busyIds` / `_addingAll` guards against double taps.

- [ ] **Step 4: Run widget tests and full repo verification**

Run: `flutter analyze && flutter test`
Expected: No analyzer issues and all tests PASS (including existing `m6_ui_flow_test.dart` and `sample_data_and_robustness_test.dart`).
