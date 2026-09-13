"""
Sessioni: un refresh token per dispositivo.

Prima il refresh token era una colonna sull'utente: accedere dal web
disconnetteva il telefono, perché il nuovo token sostituiva il vecchio.
Ora ogni accesso crea una riga in refresh_tokens, e ognuna si può
revocare da sola.
"""
from datetime import datetime
from typing import List, Optional

from sqlalchemy.orm import Session

from models.refresh_token import RefreshToken
from models.user import User
from utils.security import create_refresh_token, decode_refresh_token


class SessionService:
    def __init__(self, db: Session):
        self.db = db

    def issue(self, user: User, device_name: Optional[str] = None) -> str:
        """Crea una sessione nuova e restituisce il suo refresh token."""
        token, expires = create_refresh_token(data={"sub": user.id})
        self.db.add(RefreshToken(
            token=token,
            user_id=user.id,
            expires_at=expires,
            device_name=(device_name or "").strip()[:100] or None,
        ))
        self.db.commit()
        return token

    def validate(self, token: str) -> Optional[RefreshToken]:
        """La sessione a cui appartiene il token, se è ancora valida."""
        user_id = decode_refresh_token(token)
        if not user_id:
            return None

        riga = self.db.query(RefreshToken).filter(RefreshToken.token == token).first()
        if riga is None:
            riga = self._adotta_token_legacy(user_id, token)
        if riga is None or not riga.is_valid():
            return None
        return riga

    def _adotta_token_legacy(self, user_id: str, token: str) -> Optional[RefreshToken]:
        """
        Chi aveva già effettuato l'accesso prima di questa versione ha il
        token nella vecchia colonna sull'utente: invece di buttarlo fuori,
        gli si crea la riga e da lì in poi vale come gli altri.
        """
        user = self.db.query(User).filter(User.id == user_id).first()
        if not user or user.refresh_token != token:
            return None
        if user.refresh_token_expires and user.refresh_token_expires < datetime.utcnow():
            return None
        riga = RefreshToken(
            token=token,
            user_id=user.id,
            expires_at=user.refresh_token_expires or datetime.utcnow(),
            device_name="Sessione precedente",
        )
        user.refresh_token = None
        user.refresh_token_expires = None
        self.db.add(riga)
        self.db.commit()
        return riga

    def revoke_token(self, user_id: str, token: str) -> bool:
        riga = self.db.query(RefreshToken).filter(
            RefreshToken.token == token, RefreshToken.user_id == user_id
        ).first()
        if riga is None:
            return False
        riga.revoke()
        self.db.commit()
        return True

    def revoke_by_id(self, user_id: str, session_id: str) -> bool:
        # Una sessione già chiusa è come se non esistesse: chiuderla di
        # nuovo non deve sembrare riuscito.
        riga = self.db.query(RefreshToken).filter(
            RefreshToken.id == session_id,
            RefreshToken.user_id == user_id,
            RefreshToken.is_revoked.is_(False),
        ).first()
        if riga is None:
            return False
        riga.revoke()
        self.db.commit()
        return True

    def revoke_others(self, user_id: str, keep_token: Optional[str]) -> int:
        """Chiude tutte le sessioni tranne quella indicata."""
        righe = self.db.query(RefreshToken).filter(
            RefreshToken.user_id == user_id,
            RefreshToken.is_revoked.is_(False),
        ).all()
        n = 0
        for r in righe:
            if r.token != keep_token:
                r.revoke()
                n += 1
        self.db.commit()
        return n

    def list_active(self, user_id: str) -> List[RefreshToken]:
        adesso = datetime.utcnow()
        return [
            r for r in self.db.query(RefreshToken)
            .filter(RefreshToken.user_id == user_id, RefreshToken.is_revoked.is_(False))
            .order_by(RefreshToken.created_at.desc())
            .all()
            if r.expires_at > adesso
        ]
