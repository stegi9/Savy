"""
Configurazione dell'applicazione, letta dalle variabili d'ambiente.

Principio di questo file: il backend deve potersi avviare senza alcuna
variabile impostata. In sviluppo tutto ha un default sensato; in produzione
le poche cose che non possono avere un default (il segreto JWT) vengono
richieste esplicitamente all'avvio, con un errore che spiega cosa fare.
"""
import secrets
from datetime import date
from typing import List, Optional

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Impostazioni lette dall'ambiente e dal file .env."""

    # ------------------------------------------------------------------
    # Ambiente
    # ------------------------------------------------------------------
    environment: str = "development"
    debug: bool = True
    log_level: str = "INFO"

    # ------------------------------------------------------------------
    # Database
    # ------------------------------------------------------------------
    # Un unico URL, nel formato SQLAlchemy, così lo stesso codice gira su
    # Postgres in produzione, SQLite in sviluppo e nei test, MySQL se serve:
    #   postgresql+psycopg://utente:password@host/nome
    #   sqlite:///./savy.db
    #   mysql+pymysql://utente:password@host:3306/nome
    database_url: str = ""

    # Parametri MySQL legacy: usati solo se database_url non è impostato,
    # per non rompere le installazioni locali preesistenti.
    mysql_host: str = "localhost"
    mysql_port: int = 3306
    mysql_user: str = "root"
    mysql_password: str = ""
    mysql_database: str = "savy_db"

    # ------------------------------------------------------------------
    # Autenticazione
    # ------------------------------------------------------------------
    # Vuoto in sviluppo: ne viene generato uno a ogni avvio. In produzione
    # è obbligatorio, altrimenti a ogni riavvio tutti verrebbero disconnessi.
    jwt_secret_key: str = ""
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 1440  # 24 ore
    refresh_token_expire_days: int = 30

    # ------------------------------------------------------------------
    # API e origini consentite
    # ------------------------------------------------------------------
    api_v1_prefix: str = "/api/v1"

    # Limite di richieste per client. Disattivato nei test, dove tutte le
    # chiamate arrivano dallo stesso indirizzo e saturerebbero la finestra.
    rate_limit_calls: int = 100
    rate_limit_period: int = 60
    rate_limit_enabled: bool = True

    # Limite a parte per accesso, registrazione e reimpostazione della
    # password: dieci tentativi ogni cinque minuti. Il limite generale è
    # tarato su quante richieste fa una schermata, non su quante password
    # si possono provare, e per il secondo scopo è larghissimo.
    auth_rate_limit_calls: int = 10
    auth_rate_limit_period: int = 300

    # Quanti reverse proxy ci sono fra il client e l'applicazione. Serve a
    # capire quale voce di X-Forwarded-For è quella scritta da noi e non
    # dal chiamante: vedi utils/rate_limit.py, dove è spiegato perché
    # sbagliare questo numero rende il limite aggirabile. Su Render, che
    # sta davanti da solo, è 1. In locale, senza proxy, va messo a 0.
    trusted_proxy_count: int = 1
    cors_origins: str = (
        "http://localhost:3000,http://localhost:8080,"
        "http://localhost:5000,http://10.0.2.2:8000"
    )
    frontend_url: str = "http://localhost:3000"

    # ------------------------------------------------------------------
    # Intelligenza artificiale
    # ------------------------------------------------------------------
    # Nessuna chiave lato server: ogni utente porta la propria, inviata in
    # un header a ogni richiesta e mai salvata. Questa impostazione resta
    # solo come comodità per lo sviluppo locale.
    gemini_api_key: str = ""

    # ------------------------------------------------------------------
    # Accesso con Google (opzionale, spento se non configurato)
    # ------------------------------------------------------------------
    # Qui, a differenza della banca, le credenziali sono del server e non
    # dell'utente: Google le lega al dominio da cui arriva il ritorno, e
    # quel dominio è il backend, uguale per tutti. Senza queste due voci il
    # pulsante «Continua con Google» non compare nemmeno nell'app, invece
    # di comparire e fallire.
    google_client_id: str = ""
    google_client_secret: str = ""

    # ------------------------------------------------------------------
    # Email (opzionale: senza SMTP le mail vengono solo registrate nei log)
    # ------------------------------------------------------------------
    email_from: str = "noreply@savy.app"
    email_from_name: str = "Savy"
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_use_tls: bool = True

    # ------------------------------------------------------------------
    # Monitoraggio (opzionale, spento se non configurato)
    # ------------------------------------------------------------------
    sentry_dsn: str = ""

    # ------------------------------------------------------------------
    # Movimenti
    # ------------------------------------------------------------------
    # Il giorno da cui Savy tiene i movimenti. Prima di questa data non
    # entra niente: né dalla banca, né dagli estratti conto, né a mano. I
    # movimenti più vecchi già presenti li ha tolti la migrazione
    # a3c5e7f9b1d2, spostandone l'effetto nel saldo di partenza dei conti.
    movimenti_dal: date = date(2026, 8, 1)

    # ------------------------------------------------------------------
    # Risveglio
    # ------------------------------------------------------------------
    # Render ferma il servizio gratuito dopo 15 minuti senza richieste, e
    # chi apre l'app dopo aspetta mezzo minuto. Il backend chiama da sé il
    # proprio /health a intervalli più brevi. Vuoto significa: l'indirizzo
    # pubblico che Render mette in RENDER_EXTERNAL_URL, se c'è.
    keep_alive_url: str = ""
    keep_alive_minutes: int = 10

    model_config = SettingsConfigDict(
        env_file=".env",
        case_sensitive=False,
        extra="ignore",
    )

    # ------------------------------------------------------------------
    # Valori derivati
    # ------------------------------------------------------------------
    @property
    def is_production(self) -> bool:
        return self.environment.lower() == "production"

    @property
    def resolved_database_url(self) -> str:
        """
        URL del database effettivamente usato.

        Ordine di precedenza:
        1. DATABASE_URL, se impostato (è la via normale in produzione);
        2. i parametri MYSQL_*, se è stata data una password, per le
           installazioni locali che già esistono;
        3. un file SQLite nella cartella del backend, così un clone fresco
           parte senza installare né configurare nulla.
        """
        if self.database_url:
            return _normalize_database_url(self.database_url)
        if self.mysql_password:
            from urllib.parse import quote_plus

            user = quote_plus(self.mysql_user)
            password = quote_plus(self.mysql_password)
            return (
                f"mysql+pymysql://{user}:{password}"
                f"@{self.mysql_host}:{self.mysql_port}/{self.mysql_database}"
            )
        return "sqlite:///./savy.db"

    @property
    def cors_origins_list(self) -> List[str]:
        """Origini consentite, come lista."""
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    @property
    def google_login_enabled(self) -> bool:
        """L'accesso con Google è attivo solo se ha entrambe le credenziali."""
        return bool(self.google_client_id and self.google_client_secret)

    @property
    def email_enabled(self) -> bool:
        """L'invio email è attivo solo se è stato configurato un server SMTP."""
        return bool(self.smtp_host and self.smtp_user)


def _normalize_database_url(url: str) -> str:
    """
    Adatta l'URL al driver installato.

    Neon, Render e in generale i servizi gestiti forniscono URL che iniziano
    con `postgres://`, forma che SQLAlchemy non riconosce più. Si traduce
    nella forma esplicita con il driver, invece di lasciare fallire la
    connessione con un errore oscuro.
    """
    if url.startswith("postgres://"):
        return "postgresql+psycopg://" + url[len("postgres://"):]
    if url.startswith("postgresql://"):
        return "postgresql+psycopg://" + url[len("postgresql://"):]
    return url


def _resolve_jwt_secret(settings: "Settings") -> str:
    """
    Restituisce il segreto per firmare i token.

    In produzione deve arrivare dall'ambiente: generarlo a ogni avvio
    invaliderebbe tutte le sessioni a ogni deploy o riavvio del servizio.
    In sviluppo un segreto casuale è preferibile a uno cablato nel codice.
    """
    if settings.jwt_secret_key:
        return settings.jwt_secret_key
    if settings.is_production:
        raise RuntimeError(
            "JWT_SECRET_KEY non impostata. In produzione è obbligatoria: "
            "senza, ogni riavvio disconnetterebbe tutti gli utenti. "
            "Generane una con: python -c \"import secrets; print(secrets.token_urlsafe(48))\""
        )
    return secrets.token_urlsafe(48)


settings = Settings()

# Risolto una volta sola all'avvio, così in sviluppo il segreto resta stabile
# per tutta la vita del processo.
settings.jwt_secret_key = _resolve_jwt_secret(settings)
