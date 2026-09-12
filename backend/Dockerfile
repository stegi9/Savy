# Immagine del backend Savy.
# Usata sia in locale con docker compose sia in produzione su Render.
FROM python:3.13-slim

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app \
    PORT=8000

# Dipendenze di sistema necessarie a compilare argon2 e psycopg.
RUN apt-get update && apt-get install -y --no-install-recommends \
        gcc \
        libffi-dev \
        libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# I requisiti per primi: cambiano di rado, così il livello resta in cache
# e ricostruire dopo una modifica al codice è immediato.
COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir -r requirements.txt

COPY . .

# Le migrazioni vengono applicate all'avvio, prima di servire richieste: su
# Render non esiste un passo di rilascio separato dove eseguirle.
# `exec` fa sì che uvicorn diventi il processo 1 e riceva i segnali di stop,
# altrimenti il container impiegherebbe il timeout intero per fermarsi.
RUN printf '%s\n' \
    '#!/bin/sh' \
    'set -e' \
    'echo "Applico le migrazioni del database..."' \
    'alembic upgrade head' \
    'echo "Avvio il server sulla porta ${PORT}"' \
    'exec uvicorn main:app --host 0.0.0.0 --port "${PORT}" --proxy-headers --forwarded-allow-ips="*"' \
    > /app/entrypoint.sh && chmod +x /app/entrypoint.sh

RUN useradd --create-home --shell /bin/bash appuser && \
    chown -R appuser:appuser /app
USER appuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=10s --start-period=20s --retries=3 \
    CMD python -c "import os,urllib.request; urllib.request.urlopen(f\"http://localhost:{os.environ.get('PORT','8000')}/health\")"

CMD ["/app/entrypoint.sh"]
