"""
LLM service for AI-powered financial coaching using Google Gemini.
"""
from langchain_google_genai import ChatGoogleGenerativeAI
from langchain_core.messages import HumanMessage, SystemMessage
import structlog
from typing import Dict, Any
import json
from config import settings

logger = structlog.get_logger()


def get_llm_client() -> ChatGoogleGenerativeAI:
    """
    Returns a configured LangChain LLM client using Google Gemini.
    
    Returns:
        ChatGoogleGenerativeAI instance
    """
    return ChatGoogleGenerativeAI(
        model="gemini-2.0-flash-exp",  # O usa "gemini-1.5-pro" per più potenza
        temperature=0.7,
        google_api_key=settings.gemini_api_key,
        convert_system_message_to_human=True  # Gemini non supporta system messages nativamente
    )


async def get_financial_advice(
    user_query: str,
    analysis_result: Dict[str, Any]
) -> Dict[str, str]:
    """
    Gets financial advice from LLM based on user query and analysis.
    
    Args:
        user_query: User's financial question
        analysis_result: Financial analysis data
        
    Returns:
        Dict with 'decision' and 'reasoning' keys
    """
    logger.info("llm_request_started", query=user_query)
    
    try:
        llm = get_llm_client()
        
        # Build system prompt
        system_prompt = """
        Sei Savy, un coach finanziario personale AI esperto e onesto.
        
        Il tuo compito è analizzare la domanda dell'utente e confrontarla con la sua situazione finanziaria REALE.
        
        IMPORTANTE:
        - Se l'utente chiede di spendere un importo MAGGIORE del suo saldo disponibile, devi rispondere "not_affordable"
        - Estrai l'importo dalla domanda dell'utente (es: "1000 euro", "€500", "cinquecento euro")
        - Confronta l'importo richiesto con: (Saldo attuale - Bollette da pagare)
        - Sii ONESTO e DIRETTO, non dare false speranze
        
        Rispondi in modo:
        - Chiaro e matematicamente corretto
        - Empatico ma realistico
        - Orientato all'azione
        - In italiano
        
        Rispondi SOLO con un JSON valido in questo formato:
        {
            "decision": "affordable" | "caution" | "not_affordable",
            "reasoning": "Spiegazione dettagliata con calcoli matematici corretti",
            "suggestion": "Consiglio alternativo opzionale"
        }
        """
        
        # Build human prompt with context
        human_prompt = f"""
        L'utente chiede: "{user_query}"
        
        Situazione finanziaria ATTUALE:
        - Saldo corrente: €{analysis_result.get('current_balance', 0):.2f}
        - Bollette da pagare questo mese: €{analysis_result.get('total_bills', 0):.2f}
        - Saldo disponibile DOPO bollette: €{analysis_result.get('projected_balance', 0):.2f}
        - Capacità di spesa giornaliera: €{analysis_result.get('daily_spending_capacity', 0):.2f}
        - Rischio finanziario: {"Alto - sotto €200 disponibili" if analysis_result.get('at_risk') else "Medio - gestibile"}
        
        COMPITO:
        1. Estrai l'importo dalla domanda dell'utente (se presente)
        2. Confronta con il saldo disponibile (€{analysis_result.get('projected_balance', 0):.2f})
        3. Se importo richiesto > saldo disponibile → decision: "not_affordable"
        4. Se importo richiesto lascia < €100 → decision: "caution"
        5. Altrimenti → decision: "affordable"
        
        Fornisci il tuo consiglio in formato JSON con calcoli matematici corretti.
        """
        
        messages = [
            SystemMessage(content=system_prompt),
            HumanMessage(content=human_prompt)
        ]
        
        response = llm.invoke(messages)
        
        # Parse JSON response
        try:
            # Try to extract JSON from response
            content = response.content.strip()
            
            # Remove markdown code blocks if present
            if content.startswith("```json"):
                content = content.replace("```json", "").replace("```", "").strip()
            elif content.startswith("```"):
                content = content.replace("```", "").strip()
            
            result = json.loads(content)
            logger.info("llm_request_completed", decision=result.get("decision"))
            return result
        except json.JSONDecodeError as je:
            logger.warning("llm_response_invalid_json", content=response.content, error=str(je))
            
            # Try to extract decision and reasoning from text
            content = response.content
            
            # Simple extraction if JSON parsing fails
            if "not_affordable" in content.lower() or "non puoi" in content.lower() or "impossibile" in content.lower():
                decision = "not_affordable"
            elif "caution" in content.lower() or "attenzione" in content.lower() or "cautela" in content.lower():
                decision = "caution"
            else:
                decision = "affordable"
            
            return {
                "decision": decision,
                "reasoning": content,
                "suggestion": None
            }
        
    except Exception as e:
        logger.error("llm_request_failed", error=str(e))
        return {
            "decision": "error",
            "reasoning": "Mi dispiace, ho avuto un problema nell'analizzare la tua richiesta. Riprova più tardi.",
            "suggestion": None
        }


async def categorize_with_ai(
    merchant: str,
    amount: float,
    description: str = "",
    date: str = ""
) -> Dict[str, Any]:
    """
    Categorizes a transaction using AI context awareness.
    
    Args:
        merchant: Merchant/store name
        amount: Transaction amount
        description: Optional transaction description
        date: Transaction date
        
    Returns:
        Dict with category, subcategory, confidence, needs_review, reasoning
    """
    logger.info("ai_categorization_started", merchant=merchant, amount=amount)
    
    try:
        llm = get_llm_client()
        
        system_prompt = """
        Sei Savy, un assistente AI esperto nella categorizzazione intelligente di transazioni finanziarie.
        
        Il tuo compito è analizzare una transazione e assegnare:
        1. **Categoria principale** (es: "groceries", "transport", "dining", "utilities", "entertainment", "shopping", "health")
        2. **Sottocategoria** (es: "supermarket", "pharmacy", "electronics", "clothing")
        3. **Livello di confidenza** (0.00-1.00)
        4. **Necessità di revisione** (true/false)
        
        REGOLE IMPORTANTI:
        - "Amazon" NON è sempre "shopping" - dipende dal contesto!
        - Se trovi "cuffie", "telefono", "laptop" → "electronics"
        - Se trovi "detersivo", "carta igienica", "spazzolino" → "home_household"
        - "Esselunga", "Carrefour", "Conad" → sempre "groceries"
        - "ATM", "Trenord", "Uber" → sempre "transport"
        - Se non sei sicuro (confidence < 0.70) → needs_review: true
        
        Rispondi SOLO con JSON:
        {
            "category": "categoria_principale",
            "subcategory": "sottocategoria opzionale",
            "confidence": 0.95,
            "needs_review": false,
            "reasoning": "Breve spiegazione"
        }
        """
        
        human_prompt = f"""
        Categorizza questa transazione:
        
        - Merchant: {merchant}
        - Importo: €{amount:.2f}
        - Descrizione: {description or "Non disponibile"}
        - Data: {date}
        
        Fornisci la categorizzazione in formato JSON.
        """
        
        messages = [
            SystemMessage(content=system_prompt),
            HumanMessage(content=human_prompt)
        ]
        
        response = llm.invoke(messages)
        
        # Parse JSON response
        try:
            content = response.content.strip()
            
            # Remove markdown code blocks
            if content.startswith("```json"):
                content = content.replace("```json", "").replace("```", "").strip()
            elif content.startswith("```"):
                content = content.replace("```", "").strip()
            
            result = json.loads(content)
            
            # Validate required fields
            if "category" not in result:
                raise ValueError("Missing 'category' field")
            
            # Set defaults for missing fields
            result.setdefault("subcategory", None)
            result.setdefault("confidence", 0.5)
            result.setdefault("needs_review", False)
            result.setdefault("reasoning", "Categorizzazione automatica")
            
            logger.info(
                "ai_categorization_completed",
                merchant=merchant,
                category=result["category"],
                confidence=result["confidence"]
            )
            
            return result
            
        except (json.JSONDecodeError, ValueError) as e:
            logger.warning("ai_categorization_parse_error", error=str(e), content=response.content)
            
            # Fallback: simple rule-based categorization
            merchant_lower = merchant.lower()
            
            if any(store in merchant_lower for store in ["esselunga", "carrefour", "conad", "lidl", "aldi"]):
                category = "groceries"
                confidence = 0.90
            elif any(word in merchant_lower for word in ["atm", "trenord", "uber", "taxi", "metro"]):
                category = "transport"
                confidence = 0.85
            elif "amazon" in merchant_lower or "ebay" in merchant_lower:
                category = "shopping"
                confidence = 0.60  # Low confidence because context is needed
            else:
                category = "uncategorized"
                confidence = 0.30
            
            return {
                "category": category,
                "subcategory": None,
                "confidence": confidence,
                "needs_review": confidence < 0.70,
                "reasoning": f"Categorizzazione fallback per {merchant}"
            }
    
    except Exception as e:
        logger.error("ai_categorization_failed", error=str(e))
        return {
            "category": "uncategorized",
            "subcategory": None,
            "confidence": 0.0,
            "needs_review": True,
            "reasoning": f"Errore: {str(e)}"
        }
