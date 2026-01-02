# Backend Setup Guide

## Prerequisites

- Python 3.10+
- MySQL 8.0+
- Google Gemini API Key

## Installation

### 1. Clone the repository

```bash
git clone <repository_url>
cd Savy/backend
```

### 2. Create virtual environment

```bash
python -m venv venv

# Windows
.\venv\Scripts\activate

# Linux/Mac
source venv/bin/activate
```

### 3. Install dependencies

```bash
pip install -r requirements.txt
```

### 4. Configure environment variables

Create a `.env` file in the `backend` directory:

```env
# Environment
ENVIRONMENT=development

# MySQL
MYSQL_HOST=localhost
MYSQL_PORT=3306
MYSQL_USER=root
MYSQL_PASSWORD=your_password
MYSQL_DATABASE=savy_db

# Google Gemini AI
GEMINI_API_KEY=your_gemini_api_key

# Logging
LOG_LEVEL=INFO
```

### 5. Create MySQL database

```bash
mysql -u root -p -e "CREATE DATABASE savy_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
```

### 6. Run database schema

```bash
mysql -u root -p savy_db < db/mysql_schema.sql
```

### 7. Run migrations

```bash
# Add category_id to transactions
mysql -u root -p savy_db < db/migrations/add_category_id_to_transactions.sql

# Add optimization fields
mysql -u root -p savy_db < db/migrations/add_optimization_fields.sql
```

### 8. Start the server

```bash
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

The API will be available at `http://localhost:8000`

## API Documentation

Once the server is running, access the interactive API documentation:

- Swagger UI: `http://localhost:8000/docs`
- ReDoc: `http://localhost:8000/redoc`

## Project Structure

```
backend/
├── api/
│   └── routes/              # API endpoints (controllers)
├── db/
│   ├── database.py          # Database connection
│   ├── migrations/          # SQL migrations
│   └── mysql_schema.sql     # Database schema
├── models/                  # SQLAlchemy models
├── repositories/            # Data access layer
├── services/                # Business logic
├── nodes/                   # LangGraph nodes
├── utils/                   # Utilities
├── docs/                    # Documentation
├── main.py                  # Application entry point
├── config.py                # Configuration
├── schemas.py               # Pydantic schemas
└── requirements.txt         # Python dependencies
```

## Development

### Running tests

```bash
pytest
```

### Code formatting

```bash
black .
```

### Linting

```bash
ruff .
```

### Type checking

```bash
mypy .
```

## Troubleshooting

### MySQL Connection Error

If you get a connection error, check:
1. MySQL server is running
2. Credentials in `.env` are correct
3. Database `savy_db` exists
4. User has proper permissions

### Import Errors

Make sure your virtual environment is activated:

```bash
# Windows
.\venv\Scripts\activate

# Linux/Mac
source venv/bin/activate
```

### Missing Dependencies

Reinstall dependencies:

```bash
pip install -r requirements.txt --force-reinstall
```


