# 🐰 Flutter Bunny CLI

A powerful CLI tool for creating and managing Flutter applications with best practices and consistent architecture.

[![Pub Version](https://img.shields.io/pub/v/flutter_bunny.svg)](https://pub.dev/packages/flutter_bunny)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![Docs](https://img.shields.io/badge/docs-available-blue.svg)](https://www.flutterbunny.xyz/)

![Example](https://github.com/demola234/flutter_bunny_cli/blob/main/doc/flutter_bunny.png?raw=true)
---

## 📚 Overview

Flutter Bunny is an opinionated CLI tool that helps you create, manage, and maintain Flutter applications with a focus on:

- **Best practices** — Follow Flutter community best practices
- **Consistent architecture** — Choose Clean Architecture, Feature-First or MVVM (MVC is deprecated)
- **Rapid development** — Generate components quickly
- **Testing support** — Templates for unit, widget, and integration tests
- **Project maintenance** — Keep your project organized and up-to-date

---

## 🚀 Installation

### Using Dart

```bash
dart pub global activate flutter_bunny 1.1.1

# Verify installation
flutter_bunny --version
```

Make sure the pub cache bin directory is in your PATH.

---

### Using Homebrew (macOS)

```bash
brew install demola234/tap/flutter_bunny
```

Homebrew installs a prebuilt binary for macOS (Apple Silicon and Intel) and Linux (x64), so Dart isn't needed.

---

## 🏗️ Available Commands

| Command | Description |
|:---|:---|
| `create` | Create a new Flutter app interactively |
| `generate` | Generate screens, widgets, models, and more |
| `analyze` | Run static analysis |
| `build` | Run `build_runner` |
| `update` | Update Flutter Bunny CLI |
| `config` | Manage configuration settings |
| `doctor` | Check Flutter project health |
| `flutter` | List supported Flutter versions and switch a project between them |

Run `flutter_bunny help <command>` for detailed usage.

---

## 🛠️ Creating a New Flutter Project

```bash
flutter_bunny create app
```

You'll be guided through selecting:

- Project name
- Flutter version (3.32 to 3.50)
- Architecture pattern (Clean Architecture, Feature-First, MVVM; MVC is deprecated)
- State management (Provider, Riverpod, Bloc, etc.)
- Routing (Navigator, go_router, auto_route, or GetX routing for GetX apps)
- Features and modules to include
- API client for the network layer (Dio, HTTP, Retrofit, Chopper, GraphQL)
- Build flavors (none, `dev, staging, prod`, `dev, prod`, `dev, qa, staging, prod`, or your own names)
- Tests: unit, widget, golden and end-to-end (Patrol or `integration_test`)

Every choice also has a flag, so the command can run without prompts (in CI or from an AI agent):

```bash
flutter_bunny create app --no-interactive --yes \
  --name my_awesome_app \
  --flutter-version 3.44 \
  --architecture clean_architecture \
  --state-management riverpod \
  --routing go_router \
  --features authentication,settings \
  --modules network_layer,theme_manager \
  --api-client retrofit \
  --flavors dev,staging,prod \
  --tests unit,widget,golden,e2e \
  --e2e patrol
```

| Option | Values |
|:---|:---|
| `--flutter-version` | `3.32` to `3.50` (minor line or full version). Versions other than the Flutter on your PATH are installed and pinned with [FVM](https://fvm.app) |
| `--architecture` | `clean_architecture`, `feature_first`, `mvvm`, `mvc` (deprecated) |
| `--state-management` | `provider`, `riverpod` (3.x with `@riverpod` code generation), `bloc`, `getx`, `mobx` (deprecated), `redux` (deprecated) |
| `--routing` | `navigator` (default), `go_router`, `auto_route`; GetX apps: `getx` (default) or `navigator` |
| `--features` | `authentication`, `user_profile`, `settings`, `dashboard` |
| `--modules` | `network_layer`, `localization`, `push_notifications`, `theme_manager` |
| `--api-client` | `dio`, `http`, `retrofit`, `chopper`, `graphql` |
| `--flavors` | Comma-separated names, first is the default, or `none` |
| `--tests` | Comma-separated: `unit`, `widget`, `golden`, `e2e`, or `none` (default `unit,widget`) |
| `--e2e` | `integration_test` (default) or `patrol` |
| `--yes`, `-y` | Skip the confirmation prompt |
| `--no-interactive` | Use flags and defaults, never prompt |

### Flavors

With flavors, each environment gets its own Android application ID suffix and iOS bundle ID (production has none), app name, Xcode scheme, and `.env.<flavor>` file. The first flavor is the default, so plain `flutter run` keeps working:

```bash
flutter run                      # default flavor
flutter run --flavor staging
flutter build appbundle --flavor prod
```

In Dart, `AppConfig.current` (in `lib/core/config/app_config.dart`) tells you the running flavor. Set `API_BASE_URL` in a flavor's `.env` file to point the network layer at that environment. VS Code launch configurations for each flavor are included.

### Routing

Every feature screen gets a route, and the home screen lists them in a Features menu. Paths live in `lib/core/routes/route_constants.dart` and the router in `lib/core/routes/app_router.dart`; screens navigate with `AppNavigator.open(context, path)`, so they don't depend on the routing package:

| Routing | What's generated |
|:---|:---|
| Navigator | `MaterialApp.onGenerateRoute` with named routes and a not-found page |
| go_router | A `GoRouter` used by `MaterialApp.router` |
| auto_route | `@RoutePage()` screens and an `@AutoRouterConfig()` router (`app_router.gr.dart` is generated by build_runner) |
| GetX | `GetPage`s for `GetMaterialApp` with `Get.toNamed` |

### Tests and static analysis

Every app gets Bunny's static analysis:

- `analysis_options.yaml` with the Bunny lint preset (flutter_lints plus rules that catch real bugs such as unawaited futures and unclosed streams).
- Architecture rules for the chosen architecture: features don't import each other, the domain layer stays pure, the data layer doesn't touch UI, view models and controllers don't import views, and HTTP clients stay in `lib/core/network/`. They run as a test (`test/architecture/`) on every Flutter version and, on Flutter 3.38+, as an analyzer plugin (`packages/bunny_lints/`) so violations show in your IDE and `flutter analyze`.

Then pick the tests to generate (unit and widget are selected by default):

| Tests | What you get |
|:---|:---|
| Unit | Models, repositories and use cases (with [mocktail](https://pub.dev/packages/mocktail) mocks), and each feature's view model, controller, provider, store or reducer |
| Widget | A test per page, with a `pumpApp` helper that applies the app's theme and localization |
| Golden | [Alchemist](https://pub.dev/packages/alchemist) goldens of every page in light and dark mode; the images are created during `create` |
| E2E | The real app on a device, with Flutter's `integration_test` or [Patrol](https://patrol.leancode.co). Patrol's native setup is done for you on Android (test runner, orchestrator) and iOS (a `RunnerUITests` target in the Xcode project) |

The generated tests pass on a new project, and the app's CI workflow runs analysis and tests. See `TESTING.md` in the app for the commands.

### Switching Flutter versions

```bash
flutter_bunny flutter list        # supported versions, installed and pinned
flutter_bunny flutter use 3.44    # install with FVM, pin in .fvmrc, update the Dart SDK constraint, pub get
```

---

## ✨ Generating Models

You can now generate models interactively, from JSON samples, or with specific serialization methods.

### Commands

```bash
# Start an interactive session
flutter_bunny generate model --name User

# Generate a model with specific serializer
flutter_bunny generate model --name Product --serializer json_serializable

# Generate a model from a JSON string
flutter_bunny generate model --name User --json '{"id": 1, "name": "John", "email": "john@example.com"}'

# Generate in non-interactive mode
flutter_bunny generate model --name Order --interactive false
```

---

### Options

| Option | Description |
|:---|:---|
| `--name` or `-n` | **(Required in non-interactive mode)** Model name |
| `--directory` or `-d` | Directory to create model (default: `lib/models`) |
| `--serializer` or `-s` | Serialization method: `freezed`, `json_serializable` (default), `manual`, or `equatable` |
| `--interactive` or `-i` | Use interactive mode (default: true) |
| `--json` | Provide a JSON sample or path to generate the model |

---

### Interactive Mode

When enabled (`--interactive true`):

- Prompt for model name
- Choose serialization method
- Enter JSON manually or load from file
- Detect nested models and generate them
- Suggest dependencies like `freezed_annotation`, `json_serializable`

---

### Examples

#### Generate Model with Interactive Configuration

```bash
flutter_bunny generate model
```

#### Generate Product Model Using Freezed

```bash
flutter_bunny generate model --name Product --serializer freezed
```

#### Generate Model from JSON File

```bash
flutter_bunny generate model --name ApiResponse --json path/to/sample.json
```

#### Generate Multiple Models from Complex JSON

```bash
flutter_bunny generate model --name Order --json '{"id": 123, "items": [{"productId": 1, "quantity": 2}], "customer": {"id": 456, "name": "John Doe"}}'
```

---

### Generated Output

- Model files created in `lib/models`
- Correct serialization setup
- Imports and part files generated if needed
- Dependency suggestions provided
- Build runner commands shared

---

## 📋 Project Structure Examples

### Clean Architecture

```
lib/
├── core/
│   ├── errors/
│   ├── network/
│   ├── utils/
│   └── theme/
├── data/
│   ├── datasources/
│   ├── models/
│   └── repositories/
├── domain/
│   ├── entities/
│   ├── repositories/
│   └── usecases/
├── presentation/
│   ├── blocs/
│   ├── pages/
│   └── widgets/
└── main.dart
```

### Feature-First

Each feature is a self-contained slice. There is no use-case layer; repositories are registered in get_it.

```
lib/
├── app/
├── core/
│   ├── di/injector.dart
│   ├── network/
│   └── utils/
├── features/
│   └── authentication/
│       ├── domain/models/authentication_model.dart
│       ├── data/authentication_repository.dart
│       └── presentation/
│           ├── pages/
│           ├── widgets/
│           └── bloc/ | providers/ | controllers/
└── main.dart
```

The architecture rules keep `domain/` free of Flutter, data and state-management imports, keep `data/` free of UI, and stop features from importing each other.

### MVVM

```
lib/
├── models/
├── services/
├── view_models/
├── views/
│   ├── screens/
│   └── widgets/
└── main.dart
```

### MVC (deprecated)

MVC, MobX and Redux still work but print a warning, and will be removed in Flutter Bunny 3.0.

```
lib/
├── models/
├── services/
├── views/
│   ├── controllers/
│   ├── models/
│   └── views/
└── main.dart
```

---

## 🧩 Supported State Management Options

- **Provider**
- **Riverpod**
- **Bloc/Cubit**
- **GetX**
- **MobX**
- **Redux**

---

## 🧪 Testing Utilities

Projects are scaffolded with testing support:

```bash
# Run all tests
flutter_bunny test

# Run unit tests only
flutter_bunny test --type unit
```

Includes:

- Unit Tests
- Widget Tests
- Integration Tests

---

## 🔧 Maintenance Commands

```bash
# Analyze the project
flutter_bunny analyze

# Check project health
flutter_bunny doctor

# Update CLI
flutter_bunny update
```

### 16 KB memory pages (Android)

From 1 February 2027, Google Play rejects app updates whose 64-bit native libraries don't support 16 KB memory pages. `flutter_bunny doctor` checks your newest release build in `build/app/outputs/` (or the file you pass) and names the plugin or dependency behind each library that isn't ready:

```bash
flutter build appbundle --release
flutter_bunny doctor --project-only
# or a specific file
flutter_bunny doctor --android-artifact build/app/outputs/flutter-apk/app-release.apk
```

It checks that every loadable ELF segment is aligned to 16 KB and, in APKs, that uncompressed libraries start at a 16 KB offset. 32-bit ABIs are exempt.

---

## 🎨 Configuration and Custom Templates

```bash
# Show current config
flutter_bunny config show

# Set defaults (e.g., architecture)
flutter_bunny config set default_architecture clean_architecture
```

You can also create custom templates under `~/.flutter_bunny/templates/`.

---

## 🤝 Contributing

Contributions are welcome! Please:

1. Fork the repo
2. Create a feature branch
3. Submit a Pull Request

Check the [CONTRIBUTING.md](CONTRIBUTING.md) for details.

---

## 📄 License

Licensed under the [MIT License](LICENSE).

---

## 📞 Support

- Open an [Issue](https://github.com/demola234/flutter_bunny/issues)
- View the [Official Documentation](https://www.flutterbunny.xyz/)
