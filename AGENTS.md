# AGENTS.md

Single-package Flutter app (Dart package name `tasks`, so imports are `package:tasks/...`). Android is the main shipping target; desktop runs via `sqflite_common_ffi`.

## Commands
- `flutter pub get` — note `pubspec.lock` is **not tracked** (`.gitignore` ignores `*.lock`).
- `flutter analyze` — baseline is ~9 `info` lints (`use_build_context_synchronously`, deprecated `Share`); it exits non-zero even on infos, so compare against the baseline instead of expecting a clean run.
- `flutter test` — unit tests for period math (`test/date_utils_test.dart`) and a real-SQLite test (`test/db_migration_test.dart`, via `sqflite_common_ffi`) that upgrades a v14 DB and exercises comments/completions services. The DB test writes to `.dart_tool/sqflite_common_ffi/databases/tasks.db`.
- Desktop smoke run: `flutter run -d windows`.

## Architecture
- `lib/main.dart` does everything at startup: it registers all services as `get_it` singletons (`locator`), inits notifications/timezones/localization, seeds default collections, and holds **all named routes** in `onGenerateRoute`. Route names have no leading slash (`'tasks/new'`, `'templates/edit'`), and arguments are passed as a `Map` (`collectionId`, `templateId`, `importData`, `recurrenceInterval`).
- Services (`lib/services/`) get dependencies from `locator<...>()` (import `package:tasks/main.dart`). A new service must be registered in `setupLocator()`.
- `lib/repository/sqllitedb.dart` is the only SQLite layer, a generic table/map API (`getItems`, `addItem`, `getItemsByFilter`, ...) that services call with a table name. **Every write method there fires `UpdateProvider.notifyListeners()`** (debounced ~60 ms). Screens that show data subscribe to `UpdateProvider` in `initState`, reload all their futures in the listener, and unsubscribe in `dispose`; don't rely on `Navigator.pop(context, true)` results for refreshing. Never write to the DB bypassing `SQLLiteDB`, and never write from inside a listener (it would loop).
- On reload, keep old data visible: FutureBuilders check `waiting && !snapshot.hasData`, and pages show a spinner only on the first load. Guard `setState` after `await` with `if (!mounted) return;`.
- SQLite foreign keys are **not** enabled, so `ON DELETE CASCADE` does nothing; deletes cascade manually (`TasksService.deleteItemById`, `SubTasksService.deleteItemById`, `CollectionsService.deleteCollection`).
- Recurring tasks: `tasks.recurrence_rule` is `daily|weekly|monthly|yearly`; a task is done for a period (day / ISO week from Monday / month / year) if any `task_completions.completion_date` (`yyyy-MM-dd`) falls inside it. Use `periodFor`/`currentPeriod`/`addDays` from `lib/utils/date_utils.dart` (calendar arithmetic, DST-safe) — not `add(Duration(days: n))` — and `TaskCompletionsService.setCompletedInCurrentPeriod` for toggles.
- Comments live in the `task_comments` table (`subtask_id` NULL = task comment), via `CommentsService` and `widgets/comments_section.dart`. The legacy `tasks.comments`/`subtasks.comments` columns are kept only for old backups; don't use them.
- Android share/open-file intents come through the MethodChannel `app.channel.shared.data` (`MainActivity.kt`) → `ShareService.importTaskFromJson` → the `tasks/import` route.
- AI feature (`ai_service.dart`): the user supplies an OpenAI-compatible endpoint and model (stored in SharedPreferences) and an API key (stored in `flutter_secure_storage`). There are no keys in the repo.

## Database changes
- Schema version is `SQLLiteDB.schemaVersion` (currently 15). For a schema change: bump it, add an `if (oldVersion < N)` block in `_onUpgrade` (wrapped in try/catch like the existing ones), **and** update `_onCreate` so fresh installs match.
- `database_migration_service.dart` is a one-off `test.db` → `tasks.db` file migration, not schema migrations.
- `backup_service.dart` copies the raw `tasks.db` file, and it also validates the expected tables. `share_service.dart` builds the task JSON field by field, so new task or subtask fields must be added to the export and import there by hand.

## Localization
- Custom JSON system, not `gen-l10n`/ARB. Strings live in `assets/intl/{en_US,ru_RU,de_DE,uk_UA,es_ES,fr_FR}.json` as nested objects and are looked up by dotted key (`'tasks.one_time_tasks'`). Missing keys silently render the key itself.
- Every new key must be added to **all 6** files. They are currently in parity (274 keys each); keep it that way.
- In widgets, use `Provider`/`Consumer<LocalizationService>` → `translate(...)`, `locator<LocalizationService>()`, the `LocalizedText` widget, or `context.tr(key)` (from `widgets/localized_text.dart`). **Don't use the `context.t` / `context.loc` extension**: it builds a fresh, empty `LocalizationService` and always returns the raw key.
- Adding a language means adding it to `supportedLocales` and `languageNames` in `localization_service.dart` plus an asset entry in `pubspec.yaml`.

## Release / CI
- `.github/workflows/build-apk.yml` runs only on manual `workflow_dispatch`. It builds a signed APK + AAB with `--no-shrink --build-number=<run_number>` and publishes a GitHub release `build-N`. There is no PR CI.
- Release signing reads `android/app/key.properties` (or `android/key.properties`). Without it, `build.gradle` falls back to debug signing. Never commit keystores or `key.properties`.

## Repo noise
- The many root `*.md` files (`BUG_FIXES.md`, `FINAL_SOLUTION.md`, `QUICK_FIX.md`, ...) are old per-feature change notes and may be stale; trust code over them. `docs/` is the GitHub Pages site, not developer docs.
- `android/app/.cxx/` and `.idea/` are committed build/IDE artifacts; don't edit them or include them in diffs.
