# SAVY - AI Personal Finance Coach

![Version](https://img.shields.io/badge/version-2.0.0-blue)
![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter)
![Python](https://img.shields.io/badge/Python-3.10+-3776AB?logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-0.109+-009688?logo=fastapi)

**Savy** è un'applicazione AI-Native per la gestione delle finanze personali che trasforma la gestione del denaro da un compito passivo a un'azione attiva, consentendo agli utenti di risparmiare in tempo reale.

## ✨ Funzionalità Principali

### 🤖 Cocktail Check (AI Financial Coach)
Interroga l'assistente AI in linguaggio naturale per decisioni di spesa informate.
- **Esempio**: "Posso permettermi un cocktail da 10€ stasera?"
- **Risposta AI**: Analisi in tempo reale considerando saldo, bollette in arrivo e proiezioni finanziarie

### 📊 Categorizzazione AI Dinamica
L'AI analizza automaticamente le transazioni basandosi sul contesto:
- Suddivide acquisti complessi (es. Amazon) in categorie appropriate
- Richiede conferma per transazioni ambigue
- Apprende dalle tue abitudini di spesa

### 💡 Ottimizzazione 1-Click
Il sistema scansiona automaticamente bollette e abbonamenti:
- Identifica rincari e offerte migliori sul mercato
- Propone passaggio a fornitori convenzionati
- Calcola risparmi mensili e annuali

### 📈 Report e Categorie Personalizzate
- Creazione di categorie di spesa personalizzate
- Report dettagliati con grafici
- Monitoraggio budget per categoria
- Analisi mensile/settimanale/annuale

## 🏗️ Architettura

### Stack Tecnologico

**Frontend:**
- Flutter 3.x (Dart)
- Riverpod (State Management)
- GoRouter (Navigation)
- Dio (HTTP Client)

**Backend:**
- Python 3.10+
- FastAPI (REST API)
- LangGraph + LangChain (AI Agent Framework)
- Google Gemini (LLM)
- SQLAlchemy (ORM)
- MySQL (Database)

### Architettura Backend

Il backend segue una **3-layer architecture**:

```
backend/
├── controllers/      # API Endpoints (FastAPI Routers)
├── services/         # Business Logic
├── repositories/     # Data Access Layer (SQLAlchemy)
├── models/           # Database Models
├── nodes/            # LangGraph Nodes
└── utils/            # Utilities
```

### Flusso AI Agent (LangGraph)

```
User Query → fetch_data → financial_analysis → coach_reasoning → optimizer_check → format_response
```

## 🚀 Quick Start

### Prerequisiti

- **Flutter SDK** 3.x o superiore
- **Python** 3.10 o superiore
- **MySQL** 8.0 o superiore
- **Google Gemini API Key** ([ottienila qui](https://ai.google.dev/))

### Setup Backend

```bash
cd backend

# Crea virtual environment
python -m venv venv

# Attiva virtual environment (Windows)
.\venv\Scripts\activate

# Installa dipendenze
pip install -r requirements.txt

# Configura variabili d'ambiente
cp .env.example .env
# Modifica .env con le tue credenziali MySQL e Gemini API Key

# Crea database MySQL e esegui lo schema
mysql -u root -p < mysql_schema.sql

# Esegui le migrazioni
mysql -u root -p savy_db < migrations/add_category_id_to_transactions.sql
mysql -u root -p savy_db < migrations/add_optimization_fields.sql

# Avvia il server
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

### Setup Frontend

```bash
cd frontend

# Installa dipendenze
flutter pub get

# Configura API endpoint
# Modifica lib/core/constants/env.dart con l'URL del backend

# Avvia l'app
flutter run
```

## 📦 Database Schema

Il progetto utilizza MySQL con le seguenti tabelle principali:

- `profiles` - Profili utenti
- `user_categories` - Categorie di spesa personalizzate
- `transactions` - Transazioni finanziarie
- `recurring_bills` - Bollette ricorrenti
- `optimization_leads` - Opportunità di risparmio identificate
- `partners` - Partner convenzionati

## 🔑 Variabili d'Ambiente

### Backend (`.env`)

```env
# Environment
ENVIRONMENT=development

# MySQL
MYSQL_HOST=localhost
MYSQL_PORT=3306
MYSQL_USER=root
MYSQL_PASSWORD=your_password
MYSQL_DATABASE=savy_db

# Google Gemini
GEMINI_API_KEY=your_gemini_api_key

# Logging
LOG_LEVEL=INFO
```

### Frontend (`lib/core/constants/env.dart`)

```dart
static const String apiBaseUrl = 'http://10.0.2.2:8000'; // Android Emulator
// static const String apiBaseUrl = 'http://localhost:8000'; // iOS Simulator
```

## 🧪 Testing

### Backend

```bash
cd backend
pytest tests/
```

### Frontend

```bash
cd frontend
flutter test
```

## 📱 Build & Deploy

### Backend (Docker)

```bash
cd backend
docker build -t savy-backend .
docker run -p 8000:8000 savy-backend
```

### Frontend (Android APK)

```bash
cd frontend
flutter build apk --release
```

### Frontend (iOS)

```bash
cd frontend
flutter build ios --release
```

## 🛠️ Sviluppo

### Code Quality (Backend)

```bash
# Formattazione
black backend/

# Linting
ruff backend/

# Type checking
mypy backend/
```

### Code Quality (Frontend)

```bash
# Formattazione
dart format lib/

# Analisi
dart analyze
```

## 📄 Licenza

Questo progetto è distribuito sotto licenza MIT.

## 🤝 Contribuire

Le pull request sono benvenute. Per modifiche importanti, apri prima un issue per discutere cosa vorresti cambiare.

## 📧 Contatti

- **GitHub Issues**: Per bug report e feature request
- **Email**: [Il tuo indirizzo email]

---

**Made with ❤️ using Flutter, FastAPI, and Google Gemini**
