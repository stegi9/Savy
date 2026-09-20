"""
Service layer for spending reports.
"""
from datetime import datetime, timedelta
from typing import Any, Dict, List, Optional
import structlog

from repositories.report_repository import ReportRepository
from repositories.user_repository import UserRepository

logger = structlog.get_logger()


class ReportService:
    """Business logic for spending reports."""
    
    def __init__(self, report_repository: ReportRepository, user_repository: UserRepository = None):
        self.report_repository = report_repository
        self.user_repository = user_repository
    
    def generate_spending_report(
        self,
        user_id: str,
        period: str = "monthly",
        start_date: datetime = None,
        end_date: datetime = None,
        account_id: Optional[str] = None,
        category_ids: Optional[List[str]] = None,
    ) -> Dict[str, Any]:
        """
        Generate a spending report for the user.
        
        Args:
            user_id: User ID
            period: Report period ('weekly', 'monthly', 'yearly', 'custom')
            start_date: Optional start date for custom period
            end_date: Optional end date for custom period
            account_id: Limita il report a un conto solo
            category_ids: Limita le uscite a queste categorie ("none" per
                quelle senza). Le entrate restano intere: le categorie di
                entrata sono altre, e filtrarle insieme farebbe sparire lo
                stipendio appena si guarda una spesa.
            
        Returns:
            Dict with report data including categories, totals, and budget info
        """
        try:
            # Calculate date range based on period
            if not end_date:
                end_date = datetime.now()
            
            if period == "custom" and start_date:
                # Use provided dates
                pass
            elif period == "weekly":
                start_date = end_date - timedelta(days=7)
            elif period == "yearly":
                # L'anno solare, non gli ultimi 365 giorni: «il 2026» vuol
                # dire da gennaio, e a metà anno le due cose danno numeri
                # diversi.
                start_date = end_date.replace(month=1, day=1)
            else:  # monthly (default)
                start_date = end_date.replace(day=1)
            
            # Get spending by category (only expenses)
            categories = self.report_repository.get_spending_by_category(
                account_id=account_id,
                category_ids=category_ids,
                user_id=user_id,
                start_date=start_date,
                end_date=end_date
            )
            
            # Get total income for the period
            total_income = self.report_repository.get_total_income(
                account_id=account_id,
                user_id=user_id,
                start_date=start_date,
                end_date=end_date
            )
            
            # Calculate totals
            total_spent = sum(cat['total_spent'] for cat in categories)
            
            # Il budget globale dell'utente, dalle impostazioni. Con un
            # filtro per categoria non vale: confrontare la spesa di due
            # categorie con il budget di tutto il mese direbbe sempre che
            # si sta larghi. Allora si somma il budget delle categorie che
            # si stanno guardando.
            total_budget = 0.0
            if self.user_repository and not category_ids:
                user = self.user_repository.get_by_id(user_id)
                if user and user.monthly_budget:
                    total_budget = float(user.monthly_budget)
            
            # Fallback to sum of category budgets if no global budget set
            if total_budget == 0:
                total_budget = sum(cat['budget_monthly'] for cat in categories)
            
            # Calculate percentages and budget status
            for category in categories:
                if category['budget_monthly'] > 0:
                    category['budget_percentage'] = (
                        category['total_spent'] / category['budget_monthly']
                    ) * 100
                    category['remaining_budget'] = (
                        category['budget_monthly'] - category['total_spent']
                    )
                    category['is_over_budget'] = category['total_spent'] > category['budget_monthly']
                else:
                    category['budget_percentage'] = 0.0
                    category['remaining_budget'] = 0.0
                    category['is_over_budget'] = False
                
                # Calculate percentage of total spending
                if total_spent > 0:
                    category['percentage_of_total'] = (
                        category['total_spent'] / total_spent
                    ) * 100
                else:
                    category['percentage_of_total'] = 0.0
            
            # Sort by total spent (descending)
            categories.sort(key=lambda x: x['total_spent'], reverse=True)
            
            report = {
                'period': period,
                'category_ids': list(category_ids) if category_ids else None,
                'start_date': start_date.isoformat(),
                'end_date': end_date.isoformat(),
                'total_spent': total_spent,
                'total_income': total_income,
                'net_balance': total_income - total_spent,  # Entrate - Uscite
                'total_budget': total_budget,
                'budget_remaining': total_budget - total_spent,
                'budget_percentage': (total_spent / total_budget * 100) if total_budget > 0 else 0.0,
                'is_over_budget': total_spent > total_budget if total_budget > 0 else False,
                'categories': categories,
                'generated_at': datetime.now().isoformat()
            }
            
            logger.info(
                "spending_report_generated",
                user_id=user_id,
                period=period,
                total_spent=total_spent,
                total_budget=total_budget,
                categories_count=len(categories)
            )
            
            return report
            
        except Exception as e:
            logger.error("generate_spending_report_failed", error=str(e), user_id=user_id)
            raise




