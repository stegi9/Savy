# Frontend Structure Guide

## Architecture

The frontend follows **Clean Architecture** principles with a **feature-first** approach.

## Directory Structure

```
lib/
├── main.dart                  # Application entry point
├── app.dart                   # MaterialApp configuration
│
├── core/                      # Core functionality (shared across features)
│   ├── constants/             # App-wide constants
│   │   ├── api_constants.dart # API endpoints
│   │   └── env.dart           # Environment variables
│   ├── router/                # Navigation
│   │   └── app_router.dart    # GoRouter configuration
│   ├── services/              # Core services
│   │   └── api_client.dart    # HTTP client (Dio)
│   └── theme/                 # UI Theme
│       ├── app_colors.dart    # Color palette
│       └── app_theme.dart     # Material theme
│
├── features/                  # Feature modules
│   ├── auth/                  # Authentication
│   │   ├── data/              # Data layer (repositories, DTOs)
│   │   ├── domain/            # Domain layer (entities, use cases)
│   │   └── presentation/      # Presentation layer (UI)
│   │       └── screens/
│   │
│   ├── dashboard/             # Dashboard/Home
│   ├── chat/                  # AI Chat (Cocktail Check)
│   ├── categories/            # Custom Categories
│   ├── reports/               # Spending Reports
│   └── optimization/          # Optimization Leads
│
└── shared/                    # Shared widgets & utilities
    ├── widgets/               # Reusable UI components
    └── utils/                 # Helper functions
```

## Feature Module Structure

Each feature should follow this structure:

```
feature/
├── data/                      # Data layer
│   ├── repositories/          # Data sources implementation
│   └── models/                # DTOs (Data Transfer Objects)
│
├── domain/                    # Business logic
│   ├── entities/              # Domain models
│   └── usecases/              # Business use cases
│
└── presentation/              # UI layer
    ├── screens/               # Full-screen pages
    ├── widgets/               # Feature-specific widgets
    └── providers/             # Riverpod providers (state)
```

## Best Practices

### 1. State Management (Riverpod)

```dart
// Provider example
@riverpod
Future<UserProfile> userProfile(UserProfileRef ref) async {
  final apiClient = ref.read(apiClientProvider);
  return await apiClient.getUserProfile();
}
```

### 2. Models (Freezed)

```dart
@freezed
class Transaction with _$Transaction {
  const factory Transaction({
    required String id,
    required double amount,
    required String category,
  }) = _Transaction;

  factory Transaction.fromJson(Map<String, dynamic> json) =>
      _$TransactionFromJson(json);
}
```

### 3. API Communication (Dio)

```dart
class ApiClient {
  final Dio _dio;

  Future<List<Transaction>> getTransactions() async {
    final response = await _dio.get('/api/v1/transactions');
    return (response.data as List)
        .map((json) => Transaction.fromJson(json))
        .toList();
  }
}
```

### 4. Navigation (GoRouter)

```dart
// Navigate to a route
context.push('/dashboard');

// Navigate with replacement
context.go('/login');

// Go back
context.pop();
```

## Adding a New Feature

1. Create feature directory:
```
lib/features/new_feature/
├── data/
├── domain/
└── presentation/
```

2. Implement layers:
   - **Data**: API calls, models
   - **Domain**: Business logic, entities
   - **Presentation**: UI screens, widgets, providers

3. Register routes in `app_router.dart`

4. Add API endpoints in `api_constants.dart`

## Testing

```
test/
├── unit/                      # Unit tests (business logic)
├── widget/                    # Widget tests (UI components)
└── integration/               # Integration tests (user flows)
```

## Code Generation

Run code generation after creating/modifying:
- `@riverpod` providers
- `@freezed` models
- `@JsonSerializable` models

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Styling Guidelines

- Use Material Design 3 components
- Follow app theme (defined in `core/theme/`)
- Use semantic colors from `app_colors.dart`
- Ensure responsive design (mobile, tablet, desktop)
- Add accessibility labels for screen readers


