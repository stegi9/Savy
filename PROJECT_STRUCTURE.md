# SAVY - Project Structure

## Overview

Savy is organized as a **monorepo** with separate `backend/` and `frontend/` directories.

```
Savy/
├── backend/           # Python FastAPI + LangGraph + MySQL
├── frontend/          # Flutter + Riverpod
├── README.md          # Main project documentation
├── .cursorrules       # Architectural guidelines
└── .gitignore         # Git ignore rules
```

---

## Backend Structure

```
backend/
├── api/                           # API Layer
│   ├── __init__.py
│   └── routes/                    # FastAPI routers (controllers)
│       ├── __init__.py
│       ├── category_controller.py
│       ├── chat_controller.py
│       ├── optimization_controller.py
│       └── report_controller.py
│
├── db/                            # Database Layer
│   ├── __init__.py
│   ├── database.py                # SQLAlchemy connection & session
│   ├── mysql_schema.sql           # Complete database schema
│   └── migrations/                # SQL migration scripts
│       ├── add_category_id_to_transactions.sql
│       └── add_optimization_fields.sql
│
├── models/                        # SQLAlchemy Models (ORM)
│   ├── __init__.py
│   ├── user.py                    # User/Profile model
│   ├── category.py                # UserCategory model
│   ├── transaction.py             # Transaction model
│   ├── recurring_bill.py          # RecurringBill model
│   ├── optimization_lead.py       # OptimizationLead model
│   └── partner.py                 # Partner model
│
├── repositories/                  # Data Access Layer
│   ├── __init__.py
│   ├── base_repository.py         # Base repository class
│   ├── user_repository.py
│   ├── category_repository.py
│   ├── transaction_repository.py
│   ├── optimization_repository.py
│   └── report_repository.py
│
├── services/                      # Business Logic Layer
│   ├── __init__.py
│   ├── category_service.py
│   ├── chat_service.py
│   ├── llm_service.py             # Google Gemini integration
│   ├── optimization_service.py
│   └── report_service.py
│
├── nodes/                         # LangGraph Nodes
│   ├── __init__.py
│   ├── fetch_data.py              # Fetch user data
│   ├── financial_analysis.py     # Calculate projections
│   ├── coach_reasoning.py         # LLM-based advice
│   ├── optimizer_check.py         # Check optimization opportunities
│   ├── format_response.py         # Format final response
│   └── categorize_transaction.py  # AI categorization
│
├── utils/                         # Utilities
│   ├── __init__.py
│   ├── calculations.py            # Financial calculations
│   └── logging_config.py          # Structured logging
│
├── docs/                          # Documentation
│   └── SETUP.md                   # Backend setup guide
│
├── main.py                        # Application entry point
├── config.py                      # Configuration (environment variables)
├── graph.py                       # LangGraph StateGraph definition
├── schemas.py                     # Pydantic models (Request/Response)
├── requirements.txt               # Python dependencies
├── .env                           # Environment variables (not in git)
├── .gitignore                     # Python gitignore
└── README.md                      # Backend documentation
```

### Backend Architecture

**3-Layer Architecture:**

1. **API Layer** (`api/routes/`): FastAPI routers that handle HTTP requests/responses
2. **Service Layer** (`services/`): Business logic, calculations, LLM calls
3. **Data Layer** (`repositories/`): Database CRUD operations with SQLAlchemy

**Flow:**
```
Client Request → API Router → Service → Repository → Database
                     ↓           ↓
                  Validation  Business Logic
```

---

## Frontend Structure

```
frontend/
├── lib/
│   ├── main.dart                  # Application entry point
│   ├── app.dart                   # MaterialApp configuration
│   │
│   ├── core/                      # Core functionality
│   │   ├── constants/             # App-wide constants
│   │   │   ├── api_constants.dart
│   │   │   └── env.dart           # Environment config
│   │   ├── router/                # Navigation
│   │   │   └── app_router.dart    # GoRouter configuration
│   │   ├── services/              # Core services
│   │   │   └── api_client.dart    # HTTP client (Dio)
│   │   └── theme/                 # UI Theme
│   │       ├── app_colors.dart
│   │       └── app_theme.dart
│   │
│   ├── features/                  # Feature modules
│   │   ├── auth/                  # Authentication
│   │   │   └── presentation/
│   │   │       └── screens/
│   │   │           └── login_screen.dart
│   │   │
│   │   ├── dashboard/             # Dashboard/Home
│   │   │   └── presentation/
│   │   │       └── screens/
│   │   │           └── dashboard_screen.dart
│   │   │
│   │   ├── chat/                  # AI Chat (Cocktail Check)
│   │   │   └── presentation/
│   │   │       └── screens/
│   │   │           └── chat_screen.dart
│   │   │
│   │   ├── categories/            # Custom Categories
│   │   │   └── presentation/
│   │   │       └── screens/
│   │   │           └── categories_screen.dart
│   │   │
│   │   ├── reports/               # Spending Reports
│   │   │   └── presentation/
│   │   │       └── screens/
│   │   │           └── spending_report_screen.dart
│   │   │
│   │   └── optimization/          # Optimization Leads
│   │       └── presentation/
│   │           └── screens/
│   │               └── optimization_screen.dart
│   │
│   └── shared/                    # Shared widgets & utilities
│       ├── widgets/               # Reusable UI components
│       │   ├── error_widget.dart
│       │   └── loading_widget.dart
│       └── utils/                 # Helper functions
│           └── formatters.dart
│
├── docs/                          # Documentation
│   └── STRUCTURE.md               # Frontend structure guide
│
├── pubspec.yaml                   # Flutter dependencies
├── analysis_options.yaml          # Linting rules
├── .gitignore                     # Flutter gitignore
└── README.md                      # Frontend documentation
```

### Frontend Architecture

**Clean Architecture + Feature-First:**

Each feature should have:
- `data/`: Repositories, DTOs
- `domain/`: Entities, use cases
- `presentation/`: UI (screens, widgets, providers)

**State Management:** Riverpod  
**Navigation:** GoRouter  
**HTTP Client:** Dio

---

## Key Technologies

### Backend
- **Framework:** FastAPI (Python 3.10+)
- **Database:** MySQL 8.0+ with SQLAlchemy ORM
- **AI:** Google Gemini via LangChain + LangGraph
- **Logging:** structlog

### Frontend
- **Framework:** Flutter 3.x (Dart)
- **State Management:** Riverpod
- **HTTP:** Dio
- **Navigation:** GoRouter

---

## Environment Configuration

### Backend (`.env`)
```env
ENVIRONMENT=development
MYSQL_HOST=localhost
MYSQL_PORT=3306
MYSQL_USER=root
MYSQL_PASSWORD=your_password
MYSQL_DATABASE=savy_db
GEMINI_API_KEY=your_api_key
LOG_LEVEL=INFO
```

### Frontend (`lib/core/constants/env.dart`)
```dart
static const String apiBaseUrl = 'http://10.0.2.2:8000'; // Android
// static const String apiBaseUrl = 'http://localhost:8000'; // iOS
```

---

## Development Commands

### Backend
```bash
cd backend

# Activate venv
.\venv\Scripts\activate   # Windows
source venv/bin/activate  # Linux/Mac

# Run server
uvicorn main:app --reload

# Run tests
pytest

# Code quality
black .
ruff .
mypy .
```

### Frontend
```bash
cd frontend

# Install dependencies
flutter pub get

# Run app
flutter run

# Run tests
flutter test

# Code quality
dart format lib/
dart analyze
```

---

## Documentation

- **Main README:** `/README.md`
- **Backend Setup:** `/backend/docs/SETUP.md`
- **Frontend Structure:** `/frontend/docs/STRUCTURE.md`
- **Architecture Rules:** `/.cursorrules`

---

**Last Updated:** 2026-01-02  
**Version:** 2.0.0


