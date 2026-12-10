"""
Controller (API Router) for transactions.
"""
from fastapi import APIRouter, Body, Depends, File, HTTPException, UploadFile
from sqlalchemy.orm import Session
from pydantic import BaseModel, Field
from typing import Optional, List
from datetime import date as DateType, datetime
from decimal import Decimal
import structlog

from config import settings

from db.database import get_db
from repositories.transaction_repository import TransactionRepository
from repositories.user_repository import UserRepository
from repositories.category_repository import CategoryRepository
from repositories.merchant_rule_repository import MerchantRuleRepository
from services.llm_service import categorize_with_ai
from services.ai.credentials import AiCredentials, ai_credentials
from services.account_service import AccountService
from services.import_service import ImportService, origine_movimento
from services.statement_ai import (
    ai_guess_mapping,
    ai_rows_from_text,
    categorize_rows,
)
from services.statement_parser import (
    StatementError,
    apply_mapping,
    guess_mapping,
    parse_file,
    rows_from_text,
)
from utils.exceptions import SavyException
from schemas import StandardResponse
from api.dependencies.auth import get_current_user
from models.user import User

logger = structlog.get_logger()

router = APIRouter(prefix="/transactions", tags=["transactions"])


class TransactionCreateRequest(BaseModel):
    """Request to create a transaction."""
    merchant: str = Field(..., description="Merchant/store name")
    amount: float = Field(..., description="Transaction amount")
    transaction_type: str = Field(
        "expense", description="'expense', 'income' oppure 'transfer'"
    )
    description: Optional[str] = Field(None, description="Transaction description")
    date: DateType = Field(..., description="Transaction date (YYYY-MM-DD)")
    auto_categorize: bool = Field(True, description="Auto-categorize with AI")

    # Conto su cui registrare. Se assente si usa il primo conto dell'utente,
    # così le app non aggiornate continuano a funzionare.
    account_id: Optional[str] = Field(None, description="Conto di addebito o accredito")

    # Solo per i trasferimenti: dove arrivano i soldi.
    transfer_account_id: Optional[str] = Field(
        None, description="Conto di destinazione, richiesto per i trasferimenti"
    )


TIPI_MOVIMENTO = ("expense", "income", "transfer")

MESI = (
    "gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno",
    "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre",
)


def _controlla_data(giorno: DateType) -> None:
    """Rifiuta le date precedenti al giorno da cui Savy tiene i movimenti."""
    dal = settings.movimenti_dal
    if giorno < dal:
        raise SavyException(
            status_code=400,
            detail=(
                f"Savy tiene i movimenti dal {dal.day} {MESI[dal.month - 1]} "
                f"{dal.year}: scegli una data da lì in poi."
            ),
        )


def _messaggio_categoria(aggiornati: int) -> str:
    if aggiornati == 1:
        return "Categoria aggiornata, anche per un altro movimento dello stesso esercente."
    if aggiornati:
        return (
            f"Categoria aggiornata, anche per altri {aggiornati} movimenti "
            "dello stesso esercente."
        )
    return "Categoria aggiornata. Varrà anche per i prossimi movimenti di questo esercente."


def _movimento(t) -> dict:
    """Un movimento come lo legge l'app."""
    return {
        "id": t.id,
        "user_id": t.user_id,
        "merchant": t.merchant,
        "amount": float(t.amount),
        "transaction_type": t.transaction_type or "expense",
        "category_id": t.category_id,
        "category": t.category,
        "category_name": t.category,  # Alias for Flutter compatibility
        "description": t.description,
        "date": t.transaction_date.isoformat(),
        "ai_confidence": t.ai_confidence,
        "needs_review": t.needs_review,
        # L'utente l'ha guardato e gli va bene: esce da «Da rivedere».
        "reviewed": t.reviewed_at is not None,
        "created_at": t.created_at.isoformat() if t.created_at else None,
        # L'app mostra su quale conto è registrato ogni movimento.
        "account_id": t.account_id,
        "transfer_account_id": t.transfer_account_id,
        # «bank», «file» o «manual»: da dove è arrivato.
        "source": origine_movimento(t.provider_transaction_id),
    }


class TransactionResponse(BaseModel):
    """Transaction with category."""
    id: str
    user_id: str
    merchant: str
    amount: float
    category_id: Optional[str]
    category_name: Optional[str]
    description: Optional[str]
    date: str
    ai_confidence: Optional[float]
    needs_review: bool
    created_at: str


@router.post("/", response_model=StandardResponse)
async def create_transaction(
    request: TransactionCreateRequest = Body(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: AiCredentials | None = Depends(ai_credentials),
):
    """
    Create a new transaction with optional AI categorization.
    
    - **merchant**: Merchant/store name
    - **amount**: Transaction amount
    - **auto_categorize**: Whether to use AI to categorize (default: true)
    """
    try:
        logger.info(
            "create_transaction_request",
            user_id=current_user.id,
            merchant=request.merchant,
            amount=request.amount
        )
        
        transaction_repo = TransactionRepository(db)
        account_service = AccountService(db)

        tx_type = request.transaction_type.lower()
        if tx_type not in TIPI_MOVIMENTO:
            tx_type = "expense"

        _controlla_data(request.date)

        # ============================================================
        # Conto di addebito
        # ============================================================
        if request.account_id:
            account = account_service.repo.get(request.account_id, current_user.id)
            if not account:
                raise SavyException(
                    status_code=403,
                    detail="Questo conto non esiste o non ti appartiene",
                )
            account_id = account.id
        else:
            # Nessun conto indicato: si usa il primo dell'utente, creandone
            # uno se è la prima volta. Così le app non ancora aggiornate
            # continuano a registrare spese invece di ricevere un errore.
            account_id = account_service.ensure_default(
                current_user.id, currency=current_user.currency or "EUR"
            ).id

        # ============================================================
        # Trasferimenti
        # ============================================================
        transfer_account_id = None
        if tx_type == "transfer":
            account_service.validate_transfer(
                current_user.id, account_id, request.transfer_account_id
            )
            transfer_account_id = request.transfer_account_id
            # Spostare soldi fra conti propri non è una spesa: non ha
            # categoria, e i report lo escludono per non gonfiare i totali.
            request.auto_categorize = False
        
        # Initialize categorization variables
        category_id = None
        category_name = None
        ai_confidence = None
        needs_review = False
        
        # Get repositories
        category_repo = CategoryRepository(db)
        user_categories = category_repo.get_user_categories(current_user.id)
        merchant_rule_repo = MerchantRuleRepository(db)
        
        # ============================================================
        # Filter categories by transaction type
        # ============================================================
        filtered_categories = [
            cat for cat in user_categories
            if (cat.category_type or "expense") == tx_type
        ]
        
        logger.info(
            "categorization_start",
            user_id=current_user.id,
            tx_type=tx_type,
            total_categories=len(user_categories),
            filtered_categories=len(filtered_categories),
            all_category_types=[{"name": c.name, "type": c.category_type} for c in user_categories]
        )
        
        # ============================================================
        # NO categories of this type? Mark for review (but allow creation)
        # ============================================================
        if not filtered_categories:
            needs_review = True
            logger.info(
                "transaction_needs_review_no_matching_categories",
                merchant=request.merchant,
                tx_type=tx_type,
                user_id=current_user.id
            )
        else:
            # STEP 1: Check if we have a learned rule for this merchant
            merchant_rule = merchant_rule_repo.find_rule(current_user.id, request.merchant)
            
            if merchant_rule:
                # Verify the rule's category matches the transaction type
                rule_category = next(
                    (cat for cat in filtered_categories if cat.id == merchant_rule.category_id),
                    None
                )
                if rule_category:
                    # Use the learned rule - user taught us this before!
                    category_id = merchant_rule.category_id
                    category_name = rule_category.name
                    ai_confidence = 1.0  # User-defined = 100% confidence
                    needs_review = False
                    
                    logger.info(
                        "transaction_categorized_by_merchant_rule",
                        merchant=request.merchant,
                        category=category_name,
                        category_id=category_id
                    )
                else:
                    # Rule exists but category type doesn't match - use AI instead
                    merchant_rule = None
            
            # STEP 2: If no rule and auto_categorize enabled, use AI
            if not merchant_rule and request.auto_categorize:
                try:
                    # Pass filtered categories to AI
                    user_categories_for_ai = [
                        {"id": cat.id, "name": cat.name}
                        for cat in filtered_categories
                    ]
                    
                    # Prima le regole sui nomi degli esercenti, poi il
                    # modello dell'utente se ne ha configurato uno. Senza
                    # chiave la transazione resta da categorizzare a mano,
                    # senza che nulla fallisca.
                    nomi = {cat.id: cat.name for cat in filtered_categories}
                    ai_result = await categorize_with_ai(
                        merchant=request.merchant,
                        amount=request.amount,
                        user_categories=user_categories_for_ai,
                        description=request.description or "",
                        credentials=credentials,
                        esempi=[
                            (esercente, nomi[cid])
                            for esercente, cid in merchant_rule_repo.examples(current_user.id)
                            if cid in nomi
                        ],
                    )
                    
                    # AI now returns category_id and category_name directly
                    category_id = ai_result.get('category_id')
                    category_name = ai_result.get('category_name')
                    ai_confidence = ai_result.get('confidence', 0.0)
                    needs_review = ai_result.get('needs_review', ai_confidence < 0.7)
                    
                    logger.info(
                        "transaction_categorized_by_ai",
                        merchant=request.merchant,
                        category_id=category_id,
                        category_name=category_name,
                        confidence=ai_confidence,
                        needs_review=needs_review
                    )
                    
                except Exception as e:
                    logger.warning(
                        "ai_categorization_failed",
                        error=str(e),
                        merchant=request.merchant
                    )
                    # Continue without categorization
                    needs_review = True
            elif not merchant_rule:
                # No rule and no auto-categorize
                needs_review = True
        
        # Create transaction
        transaction = transaction_repo.create_transaction(
            user_id=current_user.id,
            merchant=request.merchant,
            amount=request.amount,
            transaction_type=tx_type,
            category_id=category_id,
            category=category_name,
            description=request.description,
            date=request.date,
            ai_confidence=ai_confidence,
            needs_review=needs_review,
            account_id=account_id,
            transfer_account_id=transfer_account_id,
        )
        
        # Il saldo non viene più aggiornato qui: si ricava dai movimenti a
        # ogni lettura. Un contatore mantenuto a mano si disallinea al primo
        # errore e da lì resta sbagliato senza che nessuno se ne accorga.
        logger.info(
            "transaction_created",
            transaction_id=transaction.id,
            user_id=current_user.id,
            account_id=transaction.account_id,
            transaction_type=tx_type,
        )
        
        return {
            "success": True,
            "data": {
                "id": transaction.id,
                "user_id": transaction.user_id,
                "merchant": transaction.merchant,
                "amount": float(transaction.amount),
                "transaction_type": transaction.transaction_type or tx_type,
                "category_id": transaction.category_id,
                "category_name": transaction.category or category_name,
                "description": transaction.description,
                "date": transaction.transaction_date.isoformat(),
                "ai_confidence": transaction.ai_confidence,
                "needs_review": transaction.needs_review,
                "created_at": transaction.created_at.isoformat()
            },
            "message": "Transazione creata con successo"
        }
        
    except SavyException:
        # Ha già il proprio codice di stato e un messaggio pensato per
        # l'utente: intercettarla qui la trasformerebbe in un 500 muto.
        raise
    except Exception as e:
        logger.error(
            "create_transaction_failed",
            error=str(e),
            user_id=current_user.id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nella creazione della transazione: {str(e)}"
        )


class ImportRow(BaseModel):
    """Una riga dell'estratto conto, già tradotta dall'app."""
    date: DateType
    # Negativo è un'uscita, positivo un'entrata.
    amount: float
    merchant: str = Field(..., max_length=255)
    description: Optional[str] = Field(None, max_length=1000)
    # Scelta in fase di analisi, eventualmente corretta dall'utente.
    category_id: Optional[str] = None


class ImportRequest(BaseModel):
    account_id: str
    rows: List[ImportRow] = Field(..., min_length=1, max_length=5000)


@router.get("/imported", response_model=StandardResponse)
async def count_imported(
    account_id: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Quanti movimenti arrivano da un import di estratto conto."""
    n = ImportService(db).count_imported(current_user.id, account_id)
    return {"success": True, "data": {"count": n}}


@router.delete("/imported", response_model=StandardResponse)
async def delete_imported(
    account_id: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Cancella i movimenti arrivati da un import.

    Serve quando un file è stato letto male, o si è importato il conto
    sbagliato: senza, l'unica strada sarebbe cancellarli uno per uno. I
    movimenti scritti a mano non vengono toccati.
    """
    n = ImportService(db).delete_imported(current_user.id, account_id)
    logger.info("imported_transactions_deleted", user_id=current_user.id, count=n)
    return {"success": True, "data": {"deleted": n}}


@router.post("/import/analyze", response_model=StandardResponse)
async def analyze_statement(
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: AiCredentials | None = Depends(ai_credentials),
):
    """
    Legge un estratto conto (CSV, Excel o PDF) e restituisce i movimenti
    che contiene, già categorizzati dove possibile.

    L'utente non deve dire quale colonna è cosa: si prova a capirlo dalle
    intestazioni, e quando non bastano — o quando il file è un PDF — se ne
    occupa il modello dell'utente, se ne ha configurato uno.
    """
    contenuto = await file.read()

    try:
        parsed = parse_file(file.filename or "", contenuto)
    except StatementError as e:
        raise HTTPException(status_code=400, detail=str(e))

    righe: list = []
    scarti: list[str] = []
    ai_usata = False
    metodo = "intestazioni"

    if parsed.has_table:
        mapping = guess_mapping(parsed)
        if mapping is None and credentials is not None:
            mapping = await ai_guess_mapping(parsed, credentials)
            ai_usata = mapping is not None
            metodo = "ai" if mapping else metodo
        if mapping is None:
            # Dire quali colonne si sono viste aiuta a capire se il file è
            # quello sbagliato o se manca davvero qualcosa.
            viste = ", ".join(h for h in parsed.headers[:8] if h) or "nessuna"
            raise HTTPException(
                status_code=422,
                detail=(
                    "In questo file non trovo insieme data, descrizione e "
                    f"importo: le colonne che leggo sono {viste}. Serve un "
                    "estratto conto con una riga per movimento. Con una "
                    "chiave AI in Impostazioni ci prova il modello."
                ),
            )
        righe, scarti = apply_mapping(parsed, mapping)
    else:
        # PDF: prima il tentativo a regole, che è gratuito; se non trova
        # abbastanza, ci prova il modello.
        righe, scarti = rows_from_text(parsed.text)
        if len(righe) < 3 and credentials is not None:
            ai_righe, ai_scarti = await ai_rows_from_text(parsed.text, credentials)
            if len(ai_righe) > len(righe):
                righe, scarti = ai_righe, ai_scarti
                ai_usata = True
                metodo = "ai"
        elif not righe:
            raise HTTPException(
                status_code=422,
                detail=(
                    "Non riesco a leggere i movimenti da questo PDF. "
                    "Configura una chiave AI in Impostazioni, oppure scarica "
                    "dalla banca la versione CSV o Excel."
                ),
            )

    if not righe:
        raise HTTPException(
            status_code=422,
            detail="Non ho trovato movimenti in questo file.",
        )

    categorie = CategoryRepository(db).get_user_categories(current_user.id)
    assegnate = await categorize_rows(
        righe,
        categorie,
        rules=MerchantRuleRepository(db),
        user_id=current_user.id,
        credentials=credentials,
    )
    if credentials is not None and any(assegnate):
        ai_usata = True

    per_id = {c.id: c for c in categorie}
    dati = []
    for riga, categoria_id in zip(righe, assegnate):
        voce = riga.as_dict()
        categoria = per_id.get(categoria_id) if categoria_id else None
        voce["category_id"] = categoria.id if categoria else None
        voce["category_name"] = categoria.name if categoria else None
        voce["category_color"] = categoria.color if categoria else None
        voce["category_icon"] = categoria.icon if categoria else None
        dati.append(voce)

    logger.info(
        "statement_analyzed",
        user_id=current_user.id,
        kind=parsed.kind,
        rows=len(dati),
        method=metodo,
        ai=ai_usata,
    )

    return {
        "success": True,
        "data": {
            "kind": parsed.kind,
            "method": metodo,
            "ai_used": ai_usata,
            "rows": dati,
            "skipped": scarti[:10],
            "categorized": sum(1 for d in dati if d["category_id"]),
        },
    }


@router.post("/import", response_model=StandardResponse)
async def import_transactions(
    request: ImportRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Importa movimenti da un estratto conto.

    Le righe già presenti (stessa data, importo ed esercente sullo stesso
    conto) vengono saltate: reimportare lo stesso file non raddoppia
    niente. Le regole di categorizzazione si applicano subito; il resto
    resta da categorizzare, senza chiamare l'AI riga per riga.
    """
    account = AccountService(db).repo.get(request.account_id, current_user.id)
    if not account:
        raise HTTPException(status_code=404, detail="Conto non trovato")

    risultato = ImportService(db).import_rows(current_user.id, account.id, request.rows)
    logger.info("transactions_imported", user_id=current_user.id, **risultato)
    return {"success": True, "data": risultato}


@router.get("/", response_model=StandardResponse)
async def get_user_transactions(
    limit: int = 50,
    needs_review: Optional[bool] = None,
    start_date: Optional[DateType] = None,
    end_date: Optional[DateType] = None,
    account_id: Optional[str] = None,
    category_id: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Get user's transactions.
    
    - **limit**: Maximum number of transactions to return
    - **needs_review**: Filter by transactions that need manual review
    - **start_date**: Filter params for date range (YYYY-MM-DD)
    - **end_date**: Filter params for date range (YYYY-MM-DD)
    """
    try:
        # Un tetto, perché l'app chiede tutto il periodo: con la banca
        # collegata sono centinaia di movimenti, non più una manciata.
        limit = max(1, min(limit, 5000))
        logger.info(
            "get_transactions_request",
            user_id=current_user.id,
            start_date=start_date,
            end_date=end_date
        )
        
        transaction_repo = TransactionRepository(db)
        transactions = transaction_repo.get_user_transactions(
            user_id=current_user.id,
            limit=limit,
            needs_review=needs_review,
            start_date=start_date,
            end_date=end_date,
            account_id=account_id,
            # «none» per i movimenti senza categoria.
            category_id=category_id,
        )

        result = [_movimento(t) for t in transactions]
        
        logger.info(
            "transactions_retrieved",
            user_id=current_user.id,
            count=len(result)
        )
        
        return {
            "success": True,
            "data": {
                "transactions": result,
                "count": len(result)
            }
        }
        
    except Exception as e:
        logger.error(
            "get_transactions_failed",
            error=str(e),
            user_id=current_user.id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nel recupero delle transazioni: {str(e)}"
        )


@router.patch("/{transaction_id}/category", response_model=StandardResponse)
async def update_transaction_category(
    transaction_id: str,
    category_id: str = Body(..., embed=True),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Update transaction category (manual override after AI suggestion).
    Also saves a merchant rule so the AI learns for next time.
    
    - **transaction_id**: The transaction ID
    - **category_id**: The new category ID
    """
    try:
        logger.info(
            "update_transaction_category_request",
            transaction_id=transaction_id,
            category_id=category_id,
            user_id=current_user.id
        )
        
        transaction_repo = TransactionRepository(db)
        
        # Get transaction first to access merchant name
        existing_transaction = transaction_repo.get_by_id(transaction_id)
        if not existing_transaction:
            raise HTTPException(status_code=404, detail="Transazione non trovata")
        
        if existing_transaction.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Non autorizzato")
        
        categoria = CategoryRepository(db).get_by_id_and_user(category_id, current_user.id)
        if not categoria:
            raise HTTPException(status_code=404, detail="Categoria non trovata")
        precedente = existing_transaction.category_id

        # Update the transaction category
        transaction = transaction_repo.update_transaction_category(
            transaction_id=transaction_id,
            category_id=category_id
        )
        # Scegliere la categoria è averlo guardato.
        transaction.reviewed_at = datetime.utcnow()
        db.commit()
        
        # La scelta vale per i prossimi movimenti dello stesso esercente, e
        # per quelli già presenti classificati allo stesso modo.
        aggiornati = 0
        if existing_transaction.merchant:
            merchant_rule_repo = MerchantRuleRepository(db)
            regola = merchant_rule_repo.learn_rule(
                user_id=current_user.id,
                merchant=existing_transaction.merchant,
                category_id=category_id
            )
            # Un nome generico («BONIFICO DISPOSTO A») non diventa regola:
            # la scelta vale solo per questo movimento.
            if regola is not None:
                aggiornati = merchant_rule_repo.apply_to_similar(
                    current_user.id, regola, categoria, precedente, transaction_id
                )
                logger.info(
                    "merchant_rule_saved",
                    pattern=regola.merchant_pattern,
                    category_id=category_id,
                    user_id=current_user.id,
                    updated=aggiornati,
                )
        
        logger.info(
            "transaction_category_updated",
            transaction_id=transaction_id
        )
        
        return {
            "success": True,
            "data": {
                "id": transaction.id,
                "category_id": transaction.category_id,
                "similar_updated": aggiornati,
            },
            "message": _messaggio_categoria(aggiornati),
        }
        
    except HTTPException:
        raise
    except Exception as e:
        logger.error(
            "update_transaction_category_failed",
            error=str(e),
            transaction_id=transaction_id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nell'aggiornamento della categoria: {str(e)}"
        )


class TransactionUpdateRequest(BaseModel):
    """
    Modifica di un movimento. Si mandano solo i campi che cambiano.

    category_id mandato nullo toglie la categoria; assente la lascia com'è,
    salvo che non sia più adatta al tipo del movimento.
    """
    merchant: Optional[str] = Field(None, max_length=255)
    amount: Optional[float] = Field(None, gt=0)
    transaction_type: Optional[str] = None
    date: Optional[DateType] = None
    description: Optional[str] = Field(None, max_length=1000)
    account_id: Optional[str] = None
    transfer_account_id: Optional[str] = None
    category_id: Optional[str] = None


@router.put("/{transaction_id}", response_model=StandardResponse)
async def update_transaction(
    transaction_id: str,
    request: TransactionUpdateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Modifica un movimento: tipo, importo, esercente, data, conto, categoria.

    Serve soprattutto ai movimenti arrivati dalla banca o da un file, che
    non sempre sono come l'utente li vuole: un bonifico al proprio conto di
    risparmio è un trasferimento, non una spesa. Il movimento conserva la
    propria impronta, quindi la banca non lo riscarica.
    """
    t = TransactionRepository(db).get_by_id(transaction_id)
    # 404 anche per il movimento di un altro: dire che esiste sarebbe già
    # un'informazione.
    if not t or t.user_id != current_user.id:
        raise HTTPException(status_code=404, detail="Movimento non trovato")

    campi = request.model_dump(exclude_unset=True)
    account_service = AccountService(db)
    regole = MerchantRuleRepository(db)

    tipo = (campi.get("transaction_type") or t.transaction_type or "expense").lower()
    if tipo not in TIPI_MOVIMENTO:
        raise SavyException(
            status_code=400,
            detail="Il tipo deve essere entrata, uscita o trasferimento.",
        )

    if campi.get("date") is not None:
        _controlla_data(campi["date"])
        t.transaction_date = campi["date"]
    if campi.get("merchant") is not None:
        nome = campi["merchant"].strip()
        if not nome:
            raise SavyException(status_code=400, detail="Il nome non può essere vuoto.")
        t.merchant = nome
    if campi.get("amount") is not None:
        t.amount = Decimal(str(campi["amount"]))
    if "description" in campi:
        t.description = (campi["description"] or "").strip() or None
    if campi.get("account_id"):
        if not account_service.repo.get(campi["account_id"], current_user.id):
            raise SavyException(
                status_code=403, detail="Questo conto non esiste o non ti appartiene"
            )
        t.account_id = campi["account_id"]

    categoria_scelta = None
    categoria_precedente = t.category_id
    if tipo == "transfer":
        verso = campi.get("transfer_account_id", t.transfer_account_id)
        account_service.validate_transfer(current_user.id, t.account_id, verso)
        t.transfer_account_id = verso
        # Spostare soldi fra conti propri non ha categoria e non va rivisto.
        t.category_id = None
        t.category = None
        t.needs_review = False
    else:
        t.transfer_account_id = None
        categorie = {
            c.id: c for c in CategoryRepository(db).get_user_categories(current_user.id)
        }

        def adatta(categoria) -> bool:
            return categoria is not None and (categoria.category_type or "expense") == tipo

        if "category_id" in campi:
            if campi["category_id"]:
                categoria_scelta = categorie.get(campi["category_id"])
                if categoria_scelta is None:
                    raise HTTPException(status_code=404, detail="Categoria non trovata")
                if not adatta(categoria_scelta):
                    raise SavyException(
                        status_code=400,
                        detail=(
                            f"«{categoria_scelta.name}» non è una categoria di "
                            f"{'entrata' if tipo == 'income' else 'spesa'}."
                        ),
                    )
                t.category_id = categoria_scelta.id
                t.category = categoria_scelta.name
                t.needs_review = False
            else:
                t.category_id = None
                t.category = None
                t.needs_review = True
        elif not adatta(categorie.get(t.category_id)):
            # Il tipo è cambiato, o la categoria non c'è: una spesa diventata
            # entrata non può restare in «Spesa». Prima si prova la regola
            # dell'esercente, come alla creazione.
            regola = regole.find_rule(current_user.id, t.merchant or "")
            categoria = categorie.get(regola.category_id) if regola else None
            if adatta(categoria):
                t.category_id = categoria.id
                t.category = categoria.name
                t.needs_review = False
            else:
                t.category_id = None
                t.category = None
                t.needs_review = True

    t.transaction_type = tipo
    # Chi salva un movimento l'ha guardato: esce da «Da rivedere», anche se
    # non ha cambiato niente.
    t.reviewed_at = datetime.utcnow()
    db.commit()
    db.refresh(t)

    # Come la correzione della sola categoria: la scelta vale anche per i
    # prossimi movimenti dello stesso esercente.
    aggiornati = 0
    if categoria_scelta is not None and t.merchant:
        regola = regole.learn_rule(
            user_id=current_user.id, merchant=t.merchant, category_id=categoria_scelta.id
        )
        if regola is not None:
            aggiornati = regole.apply_to_similar(
                current_user.id, regola, categoria_scelta, categoria_precedente, t.id
            )

    logger.info(
        "transaction_updated",
        transaction_id=t.id,
        user_id=current_user.id,
        fields=sorted(campi),
    )
    return {
        "success": True,
        "data": {**_movimento(t), "similar_updated": aggiornati},
        "message": (
            "Movimento aggiornato" if not aggiornati else _messaggio_categoria(aggiornati)
        ),
    }


class ReviewRequest(BaseModel):
    """Movimenti da segnare come visti, o da rimettere fra quelli da vedere."""
    ids: List[str] = Field(..., min_length=1, max_length=5000)
    reviewed: bool = True


@router.post("/reviewed", response_model=StandardResponse)
async def mark_reviewed(
    request: ReviewRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Segna come visti i movimenti che l'utente ha controllato.

    L'AI categorizza da sola, ma l'utente vuole comunque guardare quello che
    arriva: senza un segno, rivedendo «gli ultimi arrivati» ripassava ogni
    volta anche quelli già controllati. reviewed=false li rimette fra quelli
    da vedere, per annullare.
    """
    cambiati = TransactionRepository(db).mark_reviewed(
        current_user.id, request.ids, request.reviewed
    )
    logger.info(
        "transactions_reviewed",
        user_id=current_user.id,
        reviewed=request.reviewed,
        count=cambiati,
    )
    return {"success": True, "data": {"updated": cambiati}}


@router.get("/{transaction_id}/bank-data", response_model=StandardResponse)
async def get_transaction_bank_data(
    transaction_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Il movimento così come l'ha mandato la banca, con tutti i campi.

    Serve a vedere cosa scrive davvero la banca quando la descrizione
    sembra incompleta. None se il movimento non arriva dalla banca o è
    stato salvato prima che Savy conservasse questi dati, e la banca non
    l'ha più rimandato.
    """
    t = TransactionRepository(db).get_by_id(transaction_id)
    if not t or t.user_id != current_user.id:
        raise HTTPException(status_code=404, detail="Movimento non trovato")
    extra = t.extra_data or {}
    return {
        "success": True,
        "data": {
            "bank": extra.get("bank"),
            "bank_data": extra.get("dati_banca"),
        },
    }


@router.delete("/{transaction_id}", response_model=StandardResponse)
async def delete_transaction(
    transaction_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Delete a transaction and restore the balance.
    
    - **transaction_id**: The transaction ID to delete
    """
    try:
        logger.info(
            "delete_transaction_request",
            transaction_id=transaction_id,
            user_id=current_user.id
        )
        
        transaction_repo = TransactionRepository(db)
        
        # Get transaction to restore balance
        transaction = transaction_repo.get_by_id(transaction_id)
        
        if not transaction:
            raise HTTPException(
                status_code=404,
                detail="Transazione non trovata"
            )
        
        if transaction.user_id != current_user.id:
            raise HTTPException(
                status_code=403,
                detail="Non autorizzato a eliminare questa transazione"
            )
        
        # Restore balance based on transaction type
        user_repo = UserRepository(db)
        # Nessun saldo da correggere: si ricava dai movimenti, e togliendo il
        # movimento il saldo cambia da sé. La creazione aveva già smesso di
        # aggiornarlo; lasciare la correzione solo qui avrebbe scalato due
        # volte ogni transazione cancellata.
        
        # Delete transaction
        transaction_repo.delete(transaction_id)
        
        logger.info(
            "transaction_deleted",
            transaction_id=transaction_id,
            user_id=current_user.id,
        )
        
        return {
            "success": True,
            "message": "Transazione eliminata con successo"
        }
        
    except HTTPException:
        raise
    except Exception as e:
        logger.error(
            "delete_transaction_failed",
            error=str(e),
            transaction_id=transaction_id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nell'eliminazione della transazione: {str(e)}"
        )


