"""
Node: Fetch User Data
Retrieves user financial data from Supabase (balance, bills, transactions).
"""
from typing import Dict, Any
import structlog
from decimal import Decimal

logger = structlog.get_logger()


async def fetch_user_data(state: Dict[str, Any]) -> Dict[str, Any]:
    """
    Fetches user financial data from Supabase.
    
    Retrieves:
    - Current balance from profiles table
    - Active recurring bills
    - Recent transactions (last 30 days)
    
    Args:
        state: Current agent state
        
    Returns:
        Updated state with balance and upcoming_bills
    """
    user_id = state["user_id"]
    
    logger.info("fetch_data_started", user_id=user_id)
    
    try:
        # TODO: Implement actual Supabase queries
        # from services.supabase_client import get_supabase_client
        # supabase = get_supabase_client()
        
        # Mock data for now (will be replaced with real queries)
        state["balance"] = 1500.00  # Mock balance
        state["upcoming_bills"] = [
            {
                "id": "bill-1",
                "name": "Energia Elettrica",
                "amount": 120.00,
                "due_day": 15,
                "category": "energy",
                "provider": "Enel"
            },
            {
                "id": "bill-2",
                "name": "Internet/Telefono",
                "amount": 45.00,
                "due_day": 20,
                "category": "telco",
                "provider": "TIM"
            }
        ]
        
        logger.info(
            "fetch_data_completed",
            user_id=user_id,
            balance=state["balance"],
            bills_count=len(state["upcoming_bills"])
        )
        
        return state
        
    except Exception as e:
        logger.error("fetch_data_failed", user_id=user_id, error=str(e))
        # Return state with default values on error
        state["balance"] = 0.0
        state["upcoming_bills"] = []
        return state





