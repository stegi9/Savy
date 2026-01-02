# Savy Backend - AI Financial Coach

FastAPI backend with LangGraph agent orchestration for intelligent financial coaching.

## 🏗️ Architecture

- **Framework**: FastAPI
- **Agent Framework**: LangGraph (LangChain)
- **Database**: Supabase (PostgreSQL)
- **AI**: OpenAI GPT-4o

## 📁 Project Structure

```
backend/
├── main.py                 # FastAPI app entry point
├── config.py               # Settings & environment variables
├── graph.py                # LangGraph StateGraph definition
├── schemas.py              # Pydantic models
├── nodes/                  # Graph node implementations
│   ├── fetch_data.py
│   ├── financial_analysis.py
│   ├── coach_reasoning.py
│   ├── optimizer_check.py
│   └── format_response.py
├── services/               # External service integrations
│   ├── supabase_client.py
│   └── llm_service.py
└── utils/                  # Business logic utilities
    ├── calculations.py
    └── logging_config.py
```

## 🚀 Setup

### 1. Create Virtual Environment

```bash
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
```

### 2. Install Dependencies

```bash
pip install -r requirements.txt
```

### 3. Configure Environment

Create a `.env` file based on `.env.example`:

```bash
cp .env.example .env
```

Edit `.env` with your credentials:
- Supabase URL and keys
- OpenAI API key
- JWT secret

### 4. Run the Server

```bash
uvicorn main:app --reload
```

The API will be available at `http://localhost:8000`

## 📚 API Documentation

Once running, visit:
- Swagger UI: `http://localhost:8000/docs`
- ReDoc: `http://localhost:8000/redoc`

## 🧪 Testing

Run tests with pytest:

```bash
pytest
```

With coverage:

```bash
pytest --cov=. --cov-report=html
```

## 🔑 Key Endpoints

- `GET /health` - Health check
- `POST /api/v1/chat` - Chat with AI coach
- `GET /api/v1/profile` - Get user profile
- `GET /api/v1/transactions` - List transactions
- `GET /api/v1/bills` - List recurring bills
- `GET /api/v1/optimizations` - Get optimization leads

## 🤖 LangGraph Agent Flow

```
START
  ↓
fetch_user_data (Retrieve balance, bills, transactions)
  ↓
financial_analysis (Calculate projections, risk assessment)
  ↓
coach_reasoning (LLM provides personalized advice)
  ↓
optimizer_check (Identify savings opportunities)
  ↓
format_response (Prepare final response)
  ↓
END
```

## 🔒 Security

- JWT-based authentication via Supabase
- Row Level Security (RLS) on all database tables
- CORS configuration for frontend
- Environment variables for sensitive data

## 📝 Development Notes

- All functions use type hints (PEP 484)
- Pydantic v2 for data validation
- Async/await for I/O operations
- Structured logging with structlog
- No placeholder/TODO code in production

## 🐛 Troubleshooting

### Import Errors
Ensure virtual environment is activated and dependencies are installed.

### Supabase Connection Issues
Verify `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `.env`.

### LLM Errors
Check `OPENAI_API_KEY` is valid and has sufficient credits.




