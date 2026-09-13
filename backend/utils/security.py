"""
Security utilities for JWT authentication, password reset, and email verification.
"""
import uuid
from datetime import datetime, timedelta
from typing import Optional, Tuple
import jwt
import secrets
from passlib.context import CryptContext
from config import settings

# Password hashing context - using argon2 (more modern and reliable than bcrypt)
pwd_context = CryptContext(schemes=["argon2"], deprecated="auto")


def hash_password(password: str) -> str:
    """Hash a password using argon2."""
    return pwd_context.hash(password)


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify a password against a hash."""
    return pwd_context.verify(plain_password, hashed_password)


def create_access_token(data: dict, expires_delta: Optional[timedelta] = None) -> str:
    """
    Create a JWT access token (short-lived).
    
    Args:
        data: Data to encode in the token (typically {"sub": user_id})
        expires_delta: Token expiration time (defaults to 15 minutes)
        
    Returns:
        Encoded JWT token
    """
    to_encode = data.copy()
    
    if expires_delta:
        expire = datetime.utcnow() + expires_delta
    else:
        # Short-lived access token (15 minutes)
        expire = datetime.utcnow() + timedelta(minutes=15)
    
    to_encode.update({"exp": expire, "type": "access"})
    
    encoded_jwt = jwt.encode(
        to_encode,
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm
    )
    
    return encoded_jwt


def create_refresh_token(data: dict) -> Tuple[str, datetime]:
    """
    Create a JWT refresh token (long-lived).
    
    Args:
        data: Data to encode in the token (typically {"sub": user_id})
        
    Returns:
        Tuple of (encoded JWT token, expiration datetime)
    """
    to_encode = data.copy()
    
    # Long-lived refresh token (30 days)
    expire = datetime.utcnow() + timedelta(days=30)
    
    # Il jti rende unico ogni token: due accessi dello stesso utente nello
    # stesso secondo produrrebbero altrimenti la stessa stringa, e le due
    # sessioni sarebbero indistinguibili.
    to_encode.update({"exp": expire, "type": "refresh", "jti": uuid.uuid4().hex})
    
    encoded_jwt = jwt.encode(
        to_encode,
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm
    )
    
    return encoded_jwt, expire


class TokenError(Exception):
    """
    Perché un token non è stato accettato.

    Le cause vanno tenute distinte perché richiedono reazioni opposte: un
    token scaduto va rinnovato in silenzio, una firma non valida significa
    che il segreto del server è cambiato e l'utente deve riautenticarsi.
    Schiacciarle entrambe in "non valido" rende impossibile capire, dai log,
    quale delle due stia accadendo.
    """

    def __init__(self, reason: str, message: str):
        super().__init__(message)
        self.reason = reason
        self.message = message


def decode_access_token(token: str) -> Optional[str]:
    """
    Verifica un token di accesso e restituisce l'identificativo dell'utente.

    Restituisce None se il token non è valido, per qualunque motivo. Chi ha
    bisogno di sapere il motivo usa `decode_access_token_verbose`.
    """
    try:
        return decode_access_token_verbose(token)
    except TokenError:
        return None


def decode_access_token_verbose(token: str) -> str:
    """
    Come sopra, ma solleva TokenError spiegando cosa non andava.
    """
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
        )
    except jwt.ExpiredSignatureError:
        raise TokenError(
            "expired",
            "Sessione scaduta. Il client dovrebbe rinnovarla con il refresh token.",
        )
    except jwt.InvalidSignatureError:
        raise TokenError(
            "bad_signature",
            "Firma non valida: il token è stato emesso con un segreto diverso "
            "da quello attuale. Succede quando JWT_SECRET_KEY cambia, per "
            "esempio ricreando il servizio. Chi ha token vecchi deve rientrare.",
        )
    except jwt.DecodeError:
        raise TokenError("malformed", "Token malformato o troncato.")
    except jwt.PyJWTError as exc:
        raise TokenError("invalid", f"Token rifiutato: {type(exc).__name__}")

    if payload.get("type") != "access":
        raise TokenError(
            "wrong_type",
            f"Atteso un token di accesso, ricevuto '{payload.get('type')}'.",
        )

    user_id = payload.get("sub")
    if not user_id:
        raise TokenError("no_subject", "Il token non indica a quale utente appartiene.")

    return user_id


def decode_refresh_token(token: str) -> Optional[str]:
    """
    Decode and verify a JWT refresh token.
    
    Args:
        token: JWT token to decode
        
    Returns:
        User ID from token subject, or None if invalid
    """
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm]
        )
        
        # Verify it's a refresh token
        if payload.get("type") != "refresh":
            return None
            
        user_id: str = payload.get("sub")
        return user_id
    except jwt.PyJWTError:
        return None


def generate_verification_token() -> str:
    """
    Generate a secure random token for email verification or password reset.
    
    Returns:
        32-character random token
    """
    return secrets.token_urlsafe(32)


def create_password_reset_token() -> Tuple[str, datetime]:
    """
    Create a password reset token.
    
    Returns:
        Tuple of (token, expiration datetime)
    """
    token = generate_verification_token()
    expires = datetime.utcnow() + timedelta(hours=1)  # 1 hour expiry
    return token, expires


def create_email_verification_token() -> Tuple[str, datetime]:
    """
    Create an email verification token.
    
    Returns:
        Tuple of (token, expiration datetime)
    """
    token = generate_verification_token()
    expires = datetime.utcnow() + timedelta(days=7)  # 7 days expiry
    return token, expires

