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
- **Consistent architecture** — Choose Clean Architecture, MVVM, or MVC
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
brew tap demola234/homebrew-tap
brew install flutter_bunny
```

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
- Architecture pattern (Clean Architecture, MVVM, MVC)
- State management (Provider, Riverpod, Bloc, etc.)
- Features and modules to include
- API client for the network layer (Dio, HTTP, Retrofit, Chopper, GraphQL)
- Build flavors (none, `dev, staging, prod`, `dev, prod`, `dev, qa, staging, prod`, or your own names)

Every choice also has a flag, so the command can run without prompts (in CI or from an AI agent):

```bash
flutter_bunny create app --no-interactive --yes \
  --name my_awesome_app \
  --flutter-version 3.44 \
  --architecture clean_architecture \
  --state-management riverpod \
  --features authentication,settings \
  --modules network_layer,theme_manager \
  --api-client retrofit \
  --flavors dev,staging,prod
```

| Option | Values |
|:---|:---|
| `--flutter-version` | `3.32` to `3.50` (minor line or full version). Versions other than the Flutter on your PATH are installed and pinned with [FVM](https://fvm.app) |
| `--architecture` | `clean_architecture`, `mvvm`, `mvc` |
| `--state-management` | `provider`, `riverpod`, `bloc`, `getx`, `mobx`, `redux` |
| `--features` | `authentication`, `user_profile`, `settings`, `dashboard` |
| `--modules` | `network_layer`, `localization`, `push_notifications`, `theme_manager` |
| `--api-client` | `dio`, `http`, `retrofit`, `chopper`, `graphql` |
| `--flavors` | Comma-separated names, first is the default, or `none` |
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

### MVC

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
