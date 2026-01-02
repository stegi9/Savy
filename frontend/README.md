# Savy Frontend - AI Financial Coach

Flutter cross-platform application for the Savy AI Personal Finance Coach.

## 🏗️ Architecture

- **Framework**: Flutter (Dart)
- **State Management**: Riverpod with code generation
- **Architecture**: Clean Architecture + Feature-First
- **Navigation**: GoRouter
- **API Client**: Dio + Retrofit
- **Backend**: Supabase

## 📁 Project Structure

```
lib/
├── main.dart                   # App entry point
├── app.dart                    # MaterialApp configuration
├── core/
│   ├── theme/                  # App theme, colors, typography
│   ├── router/                 # GoRouter navigation config
│   └── constants/              # API endpoints, constants
├── features/
│   ├── auth/                   # Authentication
│   │   ├── data/               # Repositories, API clients
│   │   ├── domain/             # Entities, use cases
│   │   └── presentation/       # Screens, widgets, providers
│   ├── chat/                   # Chat interface (Cocktail Check)
│   ├── dashboard/              # Home screen with balance
│   ├── transactions/           # Transaction management
│   └── optimization/           # Optimization leads UI
└── shared/
    ├── widgets/                # Reusable UI components
    └── utils/                  # Helper functions, extensions
```

## 🚀 Setup

### 1. Install Dependencies

```bash
flutter pub get
```

### 2. Generate Code

Run code generation for Riverpod, Freezed, and JSON serialization:

```bash
flutter pub run build_runner build --delete-conflicting-outputs
```

### 3. Configure Environment

Create `lib/core/constants/env.dart`:

```dart
class Env {
  static const String supabaseUrl = 'YOUR_SUPABASE_URL';
  static const String supabaseAnonKey = 'YOUR_ANON_KEY';
  static const String apiBaseUrl = 'http://localhost:8000';
}
```

### 4. Run the App

```bash
flutter run
```

## 🧪 Testing

Run tests:

```bash
flutter test
```

Run with coverage:

```bash
flutter test --coverage
```

## 📱 Features

### ✅ Implemented
- Project scaffolding
- Clean architecture structure

### 🚧 In Progress
- Authentication (Supabase Auth)
- Dashboard with balance
- Chat interface with AI coach
- Transaction management
- Optimization leads

## 🎨 Design System

- **Material Design 3**: Using latest Material Design guidelines
- **Responsive**: Supports mobile, tablet, and desktop
- **Theme**: Custom theme with brand colors

## 🔑 Key Screens

1. **Auth Screen**: Login/Register with Supabase
2. **Dashboard**: Current balance, upcoming bills, quick actions
3. **Chat**: "Cocktail Check" conversation with AI
4. **Transactions**: List and manage transactions
5. **Optimizations**: View and accept optimization leads

## 📝 Development Guidelines

### State Management
- Use Riverpod with code generation
- Providers at top level (global scope)
- Naming: `userDataProvider`, `chatNotifierProvider`

### Code Style
- Follow `analysis_options.yaml` rules
- Use `const` constructors where possible
- Prefer `final` for local variables
- Use freezed for immutable data classes

### API Integration
- Use Retrofit for type-safe API calls
- Dio interceptors for JWT injection
- Error handling with proper user messages

### Code Generation
After modifying files with `@riverpod`, `@freezed`, or `@JsonSerializable`:

```bash
flutter pub run build_runner watch
```

## 🔒 Security

- JWT tokens stored in flutter_secure_storage
- API keys in gitignored env.dart
- Supabase RLS for data access control

## 🐛 Troubleshooting

### Build Runner Issues
```bash
flutter pub run build_runner clean
flutter pub run build_runner build --delete-conflicting-outputs
```

### Dependency Issues
```bash
flutter clean
flutter pub get
```

### iOS Specific
```bash
cd ios
pod install
cd ..
```

## 📦 Build

### Android APK
```bash
flutter build apk --release
```

### iOS
```bash
flutter build ios --release
```

## 🌐 Supported Platforms

- ✅ Android (minSdkVersion 21)
- ✅ iOS (iOS 12+)
- 🚧 Web (Future)
- 🚧 Desktop (Future)




