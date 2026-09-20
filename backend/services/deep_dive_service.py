"""
Service for deep dive analytics and AI insights.
"""
from datetime import datetime, timedelta
from typing import Any, Dict, List, Optional, Tuple
import structlog
from dateutil.relativedelta import relativedelta

from repositories.report_repository import ReportRepository
from repositories.category_repository import CategoryRepository

logger = structlog.get_logger()


def _euro(valore: float) -> str:
    """
    «1.234,56 €», come lo scrive l'app.

    Questi messaggi arrivano all'utente così come sono, dentro schede che
    stanno accanto a importi formattati dall'app: un «€1234.56» in mezzo
    si vedrebbe subito.
    """
    intero, _, decimali = f"{abs(valore):,.2f}".partition(".")
    segno = "-" if valore < 0 else ""
    return f"{segno}{intero.replace(',', '.')},{decimali} €"


def _giorni(dal: datetime, al: datetime) -> int:
    """Quanti giorni copre un periodo, estremi compresi. Mai meno di uno."""
    return max(1, (al.date() - dal.date()).days + 1)


class DeepDiveService:
    """Service for advanced spending analytics."""
    
    def __init__(self, report_repository: ReportRepository, category_repository: CategoryRepository):
        self.report_repo = report_repository
        self.category_repo = category_repository
    
    def generate_deep_dive(
        self,
        user_id: str,
        period: str = "monthly",
        account_id: Optional[str] = None,
        start_date: Optional[datetime] = None,
        end_date: Optional[datetime] = None,
        category_ids: Optional[List[str]] = None,
    ) -> Dict[str, Any]:
        """
        Generate deep dive analytics with AI insights.
        
        Args:
            user_id: User ID
            period: 'monthly', '3months', 'yearly'
            account_id: Limita l'analisi a un conto solo
            start_date, end_date: Un periodo preciso, che ha la precedenza
                su `period`. È così che si guarda un anno passato o un
                intervallo scelto a mano, con lo stesso filtro del report.
            category_ids: Limita le uscite a queste categorie
            
        Returns:
            Deep dive analytics data
        """
        try:
            start_date, end_date, previous_start, previous_end = self._periodi(
                period, start_date, end_date
            )
            
            # Get current period spending by category
            current_categories = self.report_repo.get_spending_by_category(
                account_id=account_id,
                category_ids=category_ids,
                user_id=user_id,
                start_date=start_date,
                end_date=end_date
            )
            
            # Get previous period spending by category
            previous_categories = self.report_repo.get_spending_by_category(
                account_id=account_id,
                category_ids=category_ids,
                user_id=user_id,
                start_date=previous_start,
                end_date=previous_end
            )
            
            # Create lookup for previous spending
            previous_lookup = {
                cat['category_id']: cat['total_spent']
                for cat in previous_categories
            }
            
            # Get total spent
            total_spent = sum(cat['total_spent'] for cat in current_categories)
            previous_total = sum(cat['total_spent'] for cat in previous_categories)
            
            # Get income
            total_income = self.report_repo.get_total_income(
                account_id=account_id,
                user_id=user_id,
                start_date=start_date,
                end_date=end_date
            )
            
            # Il ritmo di spesa e la proiezione.
            #
            # I giorni si contano su ciascun periodo con la propria durata:
            # confrontare la spesa al giorno di questo mese con quella del
            # mese scorso divisa per i giorni di questo darebbe uno scarto
            # inventato, fino al 10% fra un mese di 28 giorni e uno di 31.
            # E i giorni trascorsi si fermano a oggi: su un periodo già
            # finito valgono tutti, e la proiezione coincide con il totale
            # invece di moltiplicarlo per il tempo passato da allora.
            giorni_totali = _giorni(start_date, end_date)
            giorni_trascorsi = _giorni(start_date, min(end_date, datetime.now()))
            giorni_precedenti = _giorni(previous_start, previous_end)

            ritmo = total_spent / giorni_trascorsi
            ritmo_precedente = previous_total / giorni_precedenti
            spending_velocity = (
                ritmo / ritmo_precedente if ritmo_precedente > 0 else 1.0
            )
            projected_end_of_month = ritmo * giorni_totali
            
            # Build category comparisons with trends
            categories_comparison = []
            anomalies_detected = []
            
            for cat in current_categories:
                cat_id = cat['category_id']
                current_amount = cat['total_spent']
                previous_amount = previous_lookup.get(cat_id, 0.0)
                
                # Calculate change
                if previous_amount > 0:
                    change_percentage = ((current_amount - previous_amount) / previous_amount) * 100
                else:
                    change_percentage = 100.0 if current_amount > 0 else 0.0
                
                # Detect anomalies (>30% increase or >50% decrease)
                is_anomaly = (
                    (change_percentage > 30 and current_amount > 50) or
                    (change_percentage < -50 and previous_amount > 50)
                )
                
                if is_anomaly:
                    anomalies_detected.append({
                        'category_name': cat['category_name'],
                        'category_id': cat_id,
                        'change': change_percentage,
                        'current': current_amount,
                        'previous': previous_amount
                    })
                
                # Get trend data (last 30 days for monthly, or proportional)
                trend_start = max(start_date, end_date - timedelta(days=30))
                trend_data = self.report_repo.get_category_trend(
                    account_id=account_id,
                    user_id=user_id,
                    category_id=cat_id,
                    start_date=trend_start,
                    end_date=end_date
                )
                
                categories_comparison.append({
                    'category_id': cat_id,
                    'category_name': cat['category_name'],
                    'icon': cat.get('icon'),
                    'color': cat.get('color'),
                    'current_amount': current_amount,
                    'previous_amount': previous_amount,
                    'change_percentage': change_percentage,
                    'is_anomaly': is_anomaly,
                    'trend_data': trend_data
                })
            
            # Get cumulative spending data for current period
            current_cumulative = self.report_repo.get_daily_cumulative_spending(
                account_id=account_id,
                category_ids=category_ids,
                user_id=user_id,
                start_date=start_date,
                end_date=end_date
            )
            
            # Get cumulative spending data for previous period (for comparison)
            previous_cumulative = self.report_repo.get_daily_cumulative_spending(
                account_id=account_id,
                category_ids=category_ids,
                user_id=user_id,
                start_date=previous_start,
                end_date=previous_end
            )
            
            # Generate AI Insights
            ai_insights = self._generate_ai_insights(
                total_spent=total_spent,
                previous_total=previous_total,
                spending_velocity=spending_velocity,
                projected_end_of_month=projected_end_of_month,
                anomalies=anomalies_detected,
                net_balance=total_income - total_spent
            )
            
            return {
                'period': period,
                'start_date': start_date.isoformat(),
                'end_date': end_date.isoformat(),
                # Il periodo di confronto, che con un intervallo scelto a
                # mano non si può indovinare dal nome: l'app lo scrive
                # accanto ai numeri del confronto.
                'previous_start_date': previous_start.isoformat(),
                'previous_end_date': previous_end.isoformat(),
                'total_spent': total_spent,
                'total_income': total_income,
                'net_balance': total_income - total_spent,
                'previous_total_spent': previous_total,
                'spending_velocity': (spending_velocity - 1.0) * 100,  # Convert to percentage
                'projected_end_of_month': projected_end_of_month,
                'current_cumulative': current_cumulative,
                'previous_cumulative': previous_cumulative,
                'categories_comparison': categories_comparison,
                'ai_insights': ai_insights,
                'generated_at': datetime.now().isoformat()
            }
            
        except Exception as e:
            logger.error("generate_deep_dive_failed", error=str(e), user_id=user_id)
            raise
    
    @staticmethod
    def _periodi(
        period: str,
        start_date: Optional[datetime],
        end_date: Optional[datetime],
    ) -> Tuple[datetime, datetime, datetime, datetime]:
        """
        Il periodo da analizzare e quello con cui confrontarlo.

        Con un intervallo esplicito il confronto è con la finestra di pari
        durata che finisce il giorno prima: è l'unico paragone sensato per
        un periodo scelto a mano, dove «il mese scorso» non vuol dire
        niente. Senza intervallo restano le tre scorciatoie di sempre.
        """
        if start_date and end_date:
            precedente_fine = start_date - timedelta(days=1)
            durata = timedelta(days=_giorni(start_date, end_date) - 1)
            return start_date, end_date, precedente_fine - durata, precedente_fine

        end_date = datetime.now()
        if period == "monthly":
            start_date = end_date.replace(day=1)
            previous_start = start_date - relativedelta(months=1)
        elif period == "3months":
            start_date = end_date - relativedelta(months=3)
            previous_start = start_date - relativedelta(months=3)
        else:  # yearly
            start_date = end_date.replace(month=1, day=1)
            previous_start = start_date - relativedelta(years=1)
        return start_date, end_date, previous_start, start_date - timedelta(days=1)

    def _generate_ai_insights(
        self,
        total_spent: float,
        previous_total: float,
        spending_velocity: float,
        projected_end_of_month: float,
        anomalies: List[Dict[str, Any]],
        net_balance: float
    ) -> List[Dict[str, Any]]:
        """
        Generate AI insights based on spending patterns.
        
        Returns:
            List of AI insight dictionaries
        """
        insights = []
        
        # Insight 1: Spending velocity
        velocity_change = (spending_velocity - 1.0) * 100
        if abs(velocity_change) > 10:
            insight_type = 'warning' if velocity_change > 0 else 'success'
            direction = 'più velocemente' if velocity_change > 0 else 'più lentamente'
            insights.append({
                'insight_type': insight_type,
                'title': f'Ritmo di spesa {"elevato" if velocity_change > 0 else "rallentato"}',
                'message': f'Stai spendendo il {abs(velocity_change):.1f}% {direction} rispetto al periodo precedente.',
                'category_id': None
            })
        
        # Insight 2: Projection warning
        if projected_end_of_month > total_spent * 1.2:
            insights.append({
                'insight_type': 'warning',
                'title': 'Proiezione spesa elevata',
                'message': f'Al ritmo attuale, la spesa proiettata è di {_euro(projected_end_of_month)}.',
                'category_id': None
            })
        
        # Insight 3: Category anomalies
        for anomaly in anomalies[:3]:  # Top 3 anomalies
            if anomaly['change'] > 0:
                insights.append({
                    'insight_type': 'warning',
                    'title': f'{anomaly["category_name"]}: spesa aumentata',
                    'message': f'Hai speso {_euro(anomaly["current"])} (+{anomaly["change"]:.1f}% rispetto al periodo precedente).',
                    'category_id': anomaly['category_id']
                })
            else:
                insights.append({
                    'insight_type': 'success',
                    'title': f'{anomaly["category_name"]}: spesa ridotta',
                    'message': f'Hai risparmiato {_euro(anomaly["previous"] - anomaly["current"])} ({abs(anomaly["change"]):.1f}% in meno).',
                    'category_id': anomaly['category_id']
                })
        
        # Insight 4: Net balance
        if net_balance > 0:
            insights.append({
                'insight_type': 'success',
                'title': 'Bilancio positivo',
                'message': f'Il bilancio del periodo è positivo di {_euro(net_balance)}.',
                'category_id': None
            })
        elif net_balance < -100:
            insights.append({
                'insight_type': 'warning',
                'title': 'Attenzione al bilancio',
                'message': f'Le uscite superano le entrate di {_euro(abs(net_balance))}.',
                'category_id': None
            })
        
        # If no insights, add a positive one
        if not insights:
            insights.append({
                'insight_type': 'info',
                'title': 'Tutto sotto controllo',
                'message': 'Le tue spese sono stabili rispetto al periodo precedente.',
                'category_id': None
            })
        
        return insights

