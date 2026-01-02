# SAVY - Product Roadmap & Missing Features

## 🎯 Vision Originale
Trasformare la gestione del denaro da un compito passivo a un'azione attiva, risparmiando in tempo reale.

---

## ✅ Funzionalità Implementate (MVP)

### 1. **Cocktail Check (Financial Coach)** ✅
- Chat AI in linguaggio naturale
- Analisi saldo e bollette in arrivo
- Consigli finanziari personalizzati
- **Status**: Completamente funzionante

### 2. **Motore di Ottimizzazione Ricorrente** ✅
- Scansione bollette e abbonamenti
- Identificazione opportunità di risparmio
- Proposta partner convenzionati
- Calcolo risparmi mensili/annuali
- **Status**: Funzionante con dati mock partner

### 3. **Categorie Personalizzate** ✅
- Creazione categorie custom
- Budget mensile per categoria
- CRUD completo
- **Status**: Completamente funzionante

### 4. **Report Spese** ✅
- Visualizzazione spese per categoria
- Budget tracking
- Report mensili/settimanali/annuali
- **Status**: Funzionante (dati da transactions table)

### 5. **Categorizzazione AI** ⚠️ PARZIALE
- Nodo LangGraph creato
- Endpoint API pronto
- **Manca**: Integrazione automatica e UI per review
- **Status**: 60% completo

---

## ❌ Funzionalità Mancanti (Critical Path to Production)

### **PHASE 1: Core Features (Settimane 1-2)**

#### 1.1 **Integrazione Bancaria Reale** 🔴 CRITICAL
**Problema**: Attualmente usa dati mock, non c'è connessione a conti bancari.

**Soluzione**:
- **Italia**: Integrazione con [Fabrick](https://www.fabrick.com/) o [Yapily](https://www.yapily.com/)
- **Europa**: Open Banking API (PSD2)
- **Alternative**: [Plaid](https://plaid.com/), [Tink](https://tink.com/), [Salt Edge](https://www.saltedge.com/)

**Implementazione**:
```python
# backend/services/banking_service.py
class BankingService:
    async def connect_bank_account(user_id: str, bank_id: str):
        # OAuth flow to bank
        # Get access token
        # Sync transactions
        pass
    
    async def sync_transactions(user_id: str):
        # Fetch last 90 days
        # Auto-categorize with AI
        # Save to database
        pass
```

**Complessità**: ALTA (3-5 giorni)  
**Priorità**: 🔴 CRITICAL

---

#### 1.2 **Auto-Categorizzazione AI delle Transazioni** 🟡 HIGH
**Problema**: L'AI non categorizza automaticamente le transazioni in arrivo.

**Soluzione**:
- ✅ Backend pronto (`transaction_controller.py`)
- ✅ Repository aggiornato
- ❌ **Manca**: 
  - UI per transazioni "needs_review"
  - Background job per auto-sync
  - Feedback loop per migliorare AI

**Implementazione**:
```dart
// frontend/lib/features/transactions/presentation/screens/transactions_screen.dart
// Lista transazioni con badge "Needs Review"
// Tap → mostra suggerimento AI
// Swipe → accetta/rifiuta categoria
```

**Complessità**: MEDIA (2 giorni)  
**Priorità**: 🟡 HIGH

---

#### 1.3 **Dashboard con Grafici** 🟡 HIGH
**Problema**: Solo report testuali, mancano grafici visuali.

**Soluzione**:
- **Package**: [fl_chart](https://pub.dev/packages/fl_chart)
- Grafici: Torta (categorie), Linea (trend), Barre (mensile)

**Implementazione**:
```dart
// frontend/lib/features/dashboard/widgets/
// - spending_pie_chart.dart
// - monthly_trend_chart.dart
// - budget_progress_bars.dart
```

**Complessità**: MEDIA (2 giorni)  
**Priorità**: 🟡 HIGH

---

### **PHASE 2: Business Model (Settimane 3-4)**

#### 2.1 **Sistema Freemium/Premium** 🟠 MEDIUM
**Problema**: Nessun sistema di abbonamenti o monetizzazione.

**Freemium (€0)**:
- 1 conto bancario
- Categorizzazione AI base
- Report mensili

**Premium (€5.99/mese)**:
- Conti illimitati
- Ottimizzazione avanzata
- Analisi predittiva
- Export dati

**Soluzione**:
- **Payment**: [Stripe](https://stripe.com/), [RevenueCat](https://www.revenuecat.com/)
- **Backend**: Tabella `subscriptions`, middleware per check premium

**Implementazione**:
```python
# backend/services/subscription_service.py
class SubscriptionService:
    def check_user_tier(user_id: str) -> Literal["free", "premium"]:
        pass
    
    def create_checkout_session(user_id: str):
        # Stripe checkout
        pass
```

**Complessità**: ALTA (4-5 giorni)  
**Priorità**: 🟠 MEDIUM

---

#### 2.2 **Commissioni Affiliazione (B2B)** 🟢 LOW
**Problema**: Partner mock, nessun tracking conversioni reali.

**Soluzione**:
- Affiliate links con UTM params
- Tracking conversioni (backend + partner API)
- Dashboard commissioni admin

**Complessità**: ALTA (5 giorni)  
**Priorità**: 🟢 LOW (post-launch)

---

### **PHASE 3: User Experience (Settimane 5-6)**

#### 3.1 **Autenticazione Reale** 🟡 HIGH
**Problema**: Login semplificato senza JWT/OAuth.

**Soluzione**:
- **Backend**: JWT tokens con FastAPI-Users
- **Frontend**: Secure storage (flutter_secure_storage)
- **Social Login**: Google, Apple

**Implementazione**:
```python
# backend/services/auth_service.py
from fastapi_users import FastAPIUsers
from fastapi_users.authentication import JWTAuthentication
```

**Complessità**: MEDIA (3 giorni)  
**Priorità**: 🟡 HIGH

---

#### 3.2 **Notifiche Push** 🟠 MEDIUM
**Problema**: Nessuna notifica per bollette, consigli AI.

**Soluzione**:
- **Firebase Cloud Messaging (FCM)**
- Backend: Scheduled jobs (Celery/APScheduler)
- Frontend: firebase_messaging

**Notifiche**:
- Bolletta in scadenza (3 giorni prima)
- Budget superato (80%, 100%)
- Nuova opportunità ottimizzazione
- Consigli AI personalizzati

**Complessità**: MEDIA (2-3 giorni)  
**Priorità**: 🟠 MEDIUM

---

#### 3.3 **Onboarding** 🟢 LOW
**Problema**: Nessun tutorial per nuovi utenti.

**Soluzione**:
- **Package**: [introduction_screen](https://pub.dev/packages/introduction_screen)
- 5 schermate:
  1. Benvenuto
  2. Connetti banca
  3. Imposta categorie
  4. Cocktail Check demo
  5. Ottimizzazione demo

**Complessità**: BASSA (1 giorno)  
**Priorità**: 🟢 MEDIUM

---

#### 3.4 **Impostazioni Utente** 🟢 LOW
**Problema**: Nessuna personalizzazione (budget globale, obiettivi, preferenze).

**Soluzione**:
```dart
// Settings screen con:
// - Budget mensile globale
// - Obiettivi di risparmio
// - Notifiche on/off
// - Lingua/valuta
// - Privacy settings
```

**Complessità**: BASSA (1-2 giorni)  
**Priorità**: 🟢 LOW

---

### **PHASE 4: Advanced Features (Post-Launch)**

#### 4.1 **Lettura Email per Categorizzazione** 🟢 NICE-TO-HAVE
**Problema**: L'AI non legge email di conferma (Amazon, ecc.).

**Soluzione**:
- Gmail API integration
- Email parsing con regex/LLM
- Privacy: solo email transazionali

**Complessità**: MOLTO ALTA (7+ giorni)  
**Priorità**: 🟢 NICE-TO-HAVE

---

#### 4.2 **Analisi Predittiva** 🟢 NICE-TO-HAVE
**Problema**: L'AI non predice spese future.

**Soluzione**:
- ML model per previsioni
- Trends storici
- Alert preventivi

**Complessità**: MOLTO ALTA (10+ giorni)  
**Priorità**: 🟢 NICE-TO-HAVE

---

#### 4.3 **Multi-Currency** 🟢 NICE-TO-HAVE
**Problema**: Solo EUR supportato.

**Soluzione**:
- Exchange rates API
- Conversione automatica
- Multi-currency dashboard

**Complessità**: MEDIA (3 giorni)  
**Priorità**: 🟢 LOW

---

## 📊 **Timeline Suggerita (MVP → Production)**

```
Week 1-2:  Integrazione Bancaria + Auto-Categorizzazione + Dashboard Grafici
Week 3-4:  Sistema Freemium/Premium + Autenticazione
Week 5-6:  Notifiche Push + Onboarding + Impostazioni
Week 7-8:  Testing, Bug Fixing, Performance Optimization
Week 9:    Beta Launch
Week 10+:  Affiliazione B2B + Features Avanzate
```

---

## 🎯 **MVP Minimo per Launch**

Per lanciare una versione beta funzionale, serve:

✅ 1. Cocktail Check (AI Chat)  
✅ 2. Categorie Personalizzate  
✅ 3. Report Spese  
🔴 4. **Integrazione Bancaria** (CRITICAL)  
🟡 5. **Dashboard con Grafici** (HIGH)  
🟡 6. **Autenticazione JWT** (HIGH)  
🟠 7. **Sistema Freemium** (MEDIUM)  
🟠 8. **Notifiche Push** (MEDIUM)

**Timeline MVP**: ~6 settimane  
**Team**: 1 Full-Stack Dev  

---

## 🚀 **Next Actions**

1. ✅ **COMPLETATO**: Riorganizzazione codice + documentazione
2. 🔄 **IN PROGRESS**: Auto-categorizzazione AI backend
3. ⏭️ **NEXT**: 
   - Integrare transaction controller in main.py
   - Creare UI transactions_screen.dart
   - Implementare integrazione bancaria (Fabrick/Yapily)
   - Dashboard con grafici (fl_chart)

---

**Documento aggiornato**: 2026-01-02  
**Versione Attuale**: 2.0.0-beta  
**Prossima Release**: 2.1.0 (con banking integration)


