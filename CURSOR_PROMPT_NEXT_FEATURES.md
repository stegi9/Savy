# 🎯 CURSOR AI PROMPT - Implementazione Funzionalità Mancanti Savy

## CONTESTO
Hai appena completato il refactoring di **Savy**, un'app AI Personal Finance Coach. L'architettura è pulita e funzionante (Backend: FastAPI + MySQL + LangGraph, Frontend: Flutter + Riverpod).

**Documentazione Disponibile**:
- `README.md` - Overview progetto
- `ROADMAP.md` - Funzionalità mancanti e priorità
- `PROJECT_STRUCTURE.md` - Architettura dettagliata
- `.cursorrules` - Standard architetturali

---

## 🎯 OBIETTIVO FASE 1: MVP PRODUCTION-READY

Implementa le funzionalità critiche per il lancio beta seguendo **rigorosamente** gli standard in `.cursorrules`.

---

## 📋 TASK 1: Schermata Transazioni con Auto-Categorizzazione AI

### Backend
✅ **GIÀ FATTO**:
- `backend/api/routes/transaction_controller.py` - Endpoint completo
- `backend/repositories/transaction_repository.py` - CRUD transazioni
- `backend/nodes/categorize_transaction.py` - Nodo LangGraph AI
- `backend/services/llm_service.py` - Funzione `categorize_transaction_with_ai`

### Frontend - DA IMPLEMENTARE

**Percorso**: `frontend/lib/features/transactions/`

**Struttura** (Clean Architecture):
```
transactions/
├── data/
│   ├── models/
│   │   └── transaction_model.dart
│   └── repositories/
│       └── transaction_repository.dart
├── domain/
│   ├── entities/
│   │   └── transaction.dart
│   └── usecases/
│       └── create_transaction_usecase.dart
└── presentation/
    ├── screens/
    │   └── transactions_screen.dart
    ├── widgets/
    │   ├── transaction_card.dart
    │   └── category_review_dialog.dart
    └── providers/
        └── transactions_provider.dart
```

**Features**:
1. Lista transazioni con stato "needs_review" evidenziato
2. Badge AI confidence (es. "95%" in verde, "45%" in giallo)
3. Tap su transazione → mostra dialog con:
   - Categoria suggerita da AI
   - Confidence score
   - Bottone "Accetta" / "Cambia Categoria"
4. Swipe to accept/reject categoria
5. FAB per aggiungere transazione manuale

**API Client**:
```dart
// frontend/lib/core/services/api_client.dart
Future<Map<String, dynamic>> createTransaction({
  required String userId,
  required String merchant,
  required double amount,
  String? description,
  required String date,
  bool autoCategorize = true,
}) async {
  final response = await _dio.post(
    '/api/v1/transactions/',
    data: {
      'user_id': userId,
      'merchant': merchant,
      'amount': amount,
      'description': description,
      'date': date,
      'auto_categorize': autoCategorize,
    },
  );
  return response.data;
}

Future<List> getTransactions({
  required String userId,
  int limit = 50,
  bool? needsReview,
}) async {
  final response = await _dio.get(
    '/api/v1/transactions/',
    queryParameters: {
      'user_id': userId,
      'limit': limit,
      if (needsReview != null) 'needs_review': needsReview,
    },
  );
  return response.data['data']['transactions'];
}

Future<void> updateTransactionCategory({
  required String transactionId,
  required String categoryId,
}) async {
  await _dio.patch(
    '/api/v1/transactions/$transactionId/category',
    data: {'category_id': categoryId},
  );
}
```

**Aggiungi a Dashboard**:
```dart
// frontend/lib/features/dashboard/presentation/screens/dashboard_screen.dart
// Nuovo card "Transazioni da Rivedere" (se ci sono needs_review)
Card(
  child: ListTile(
    leading: Icon(Icons.warning_amber, color: Colors.orange),
    title: Text('3 transazioni da rivedere'),
    onTap: () => context.push('/transactions'),
  ),
)
```

**Aggiungi route**:
```dart
// frontend/lib/core/router/app_router.dart
GoRoute(
  path: '/transactions',
  name: 'transactions',
  builder: (context, state) => const TransactionsScreen(),
),
```

---

## 📋 TASK 2: Dashboard con Grafici

**Package**: Aggiungi a `pubspec.yaml`:
```yaml
dependencies:
  fl_chart: ^0.66.0
```

**Percorso**: `frontend/lib/features/dashboard/widgets/`

**Widget da creare**:

### 1. `spending_pie_chart.dart`
```dart
class SpendingPieChart extends StatelessWidget {
  final List<CategorySpending> categories;
  
  // Visualizza distribuzione spese per categoria
  // Colori: usa category.color
  // Tocco → mostra % e €
}
```

### 2. `monthly_trend_chart.dart`
```dart
class MonthlyTrendChart extends StatelessWidget {
  final List<MonthlyData> data; // ultimi 6 mesi
  
  // LineChart con:
  // - Linea spese (rosso)
  // - Linea entrate (verde)
  // - Budget (linea tratteggiata)
}
```

### 3. `budget_progress_widget.dart`
```dart
class BudgetProgressWidget extends StatelessWidget {
  final double spent;
  final double budget;
  
  // LinearProgressIndicator con:
  // - Verde se < 80%
  // - Giallo se 80-100%
  // - Rosso se > 100%
}
```

**Aggiorna Dashboard**:
```dart
// dashboard_screen.dart
Column(
  children: [
    SpendingPieChart(categories: reportData.categories),
    SizedBox(height: 16),
    MonthlyTrendChart(data: monthlyData),
    SizedBox(height: 16),
    ...categories.map((cat) => BudgetProgressWidget(
      spent: cat.totalSpent,
      budget: cat.budgetMonthly,
    )),
  ],
)
```

---

## 📋 TASK 3: Sistema Notifiche (Base)

**Package**: Aggiungi a `pubspec.yaml`:
```yaml
dependencies:
  flutter_local_notifications: ^16.3.0
```

**Percorso**: `frontend/lib/core/services/notification_service.dart`

**Features**:
1. Notifica locale quando budget al 80%
2. Notifica quando nuova ottimizzazione disponibile
3. Promemoria bollette (se implemented backend scheduler)

**Implementazione**:
```dart
class NotificationService {
  static final FlutterLocalNotificationsPlugin _notifications = ...;
  
  static Future<void> initialize() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _notifications.initialize(
      InitializationSettings(android: android, iOS: ios),
    );
  }
  
  static Future<void> showBudgetAlert({
    required String categoryName,
    required double percentage,
  }) async {
    await _notifications.show(
      0,
      'Budget Alert: $categoryName',
      'Hai raggiunto il ${percentage.toStringAsFixed(0)}% del budget!',
      NotificationDetails(...),
    );
  }
}
```

**Trigger**: Nel `SpendingReportScreen`, dopo il load:
```dart
for (var category in categories) {
  if (category.budgetPercentage >= 80 && category.budgetPercentage < 100) {
    NotificationService.showBudgetAlert(
      categoryName: category.categoryName,
      percentage: category.budgetPercentage,
    );
  }
}
```

---

## 📋 TASK 4: Onboarding Flow

**Package**: Aggiungi a `pubspec.yaml`:
```yaml
dependencies:
  introduction_screen: ^3.1.12
```

**Percorso**: `frontend/lib/features/onboarding/presentation/screens/onboarding_screen.dart`

**Pagine**:
1. **Welcome** - Logo + "Benvenuto in Savy"
2. **Features** - Cocktail Check, Ottimizzazione, Report
3. **Connect Bank** - "Connetti il tuo conto" (futuro)
4. **Categories** - "Personalizza le tue categorie"
5. **Ready** - "Inizia a risparmiare!"

**Flow**:
```dart
// main.dart
// Se primo avvio → /onboarding
// Altrimenti → /login o /dashboard

SharedPreferences prefs = await SharedPreferences.getInstance();
bool isFirstLaunch = prefs.getBool('first_launch') ?? true;

initialLocation: isFirstLaunch ? '/onboarding' : '/login',
```

**Alla fine onboarding**:
```dart
onDone: () async {
  await prefs.setBool('first_launch', false);
  context.go('/login');
}
```

---

## 📋 TASK 5: Impostazioni Utente

**Percorso**: `frontend/lib/features/settings/presentation/screens/settings_screen.dart`

**Features**:
```dart
class SettingsScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Impostazioni')),
      body: ListView(
        children: [
          // Profilo
          ListTile(
            title: Text('Nome Completo'),
            subtitle: Text(user.fullName),
            onTap: () => _editName(),
          ),
          
          // Budget Globale
          ListTile(
            title: Text('Budget Mensile Globale'),
            subtitle: Text('€${user.monthlyBudget}'),
            onTap: () => _editBudget(),
          ),
          
          Divider(),
          
          // Notifiche
          SwitchListTile(
            title: Text('Notifiche Budget'),
            value: settings.budgetNotifications,
            onChanged: (val) => _updateSetting('budget_notifications', val),
          ),
          
          SwitchListTile(
            title: Text('Consigli AI'),
            value: settings.aiTips,
            onChanged: (val) => _updateSetting('ai_tips', val),
          ),
          
          Divider(),
          
          // Premium (futuro)
          ListTile(
            title: Text('Passa a Premium'),
            subtitle: Text('€5.99/mese - Sblocca tutte le features'),
            trailing: Icon(Icons.star, color: Colors.amber),
            onTap: () => _showPremiumDialog(),
          ),
          
          Divider(),
          
          // Logout
          ListTile(
            title: Text('Esci', style: TextStyle(color: Colors.red)),
            onTap: () => _logout(),
          ),
        ],
      ),
    );
  }
}
```

**Aggiungi route**:
```dart
GoRoute(
  path: '/settings',
  name: 'settings',
  builder: (context, state) => const SettingsScreen(),
),
```

**Aggiungi a Dashboard**:
```dart
// AppBar actions
actions: [
  IconButton(
    icon: Icon(Icons.settings),
    onTap: () => context.push('/settings'),
  ),
]
```

---

## 🎨 STANDARD DA SEGUIRE

1. **Clean Architecture**: Sempre data/domain/presentation
2. **Riverpod**: Provider per state management
3. **Error Handling**: Try-catch con SnackBar user-friendly
4. **Loading States**: CircularProgressIndicator o Skeleton
5. **Material Design 3**: Usa componenti M3
6. **Responsive**: Test su mobile/tablet
7. **Accessibility**: Semantic labels
8. **Code Generation**: Run `dart run build_runner build` se usi @freezed/@riverpod

---

## 📝 CHECKLIST PRE-COMMIT

Prima di committare, verifica:

✅ Backend:
- [ ] `black backend/` (formatting)
- [ ] `ruff backend/` (linting)
- [ ] Testato endpoint con curl/Postman

✅ Frontend:
- [ ] `dart format lib/` (formatting)
- [ ] `dart analyze` (no errors)
- [ ] Testato su emulatore Android
- [ ] Screenshot per documentazione

---

## 🚀 ORDINE DI IMPLEMENTAZIONE

1. **Transactions Screen** (2-3h) - Feature più critica
2. **Dashboard Grafici** (2h) - Visual appeal
3. **Notifiche Locali** (1h) - Quick win
4. **Onboarding** (1h) - UX improvement
5. **Settings** (1-2h) - Nice to have

**Tempo Totale Stimato**: 7-9 ore

---

## 🎯 RISULTATO ATTESO

Al termine avrai un'app:
- ✅ Con auto-categorizzazione AI funzionante
- ✅ Dashboard visuale con grafici
- ✅ Notifiche per budget alerts
- ✅ Onboarding per nuovi utenti
- ✅ Impostazioni personalizzabili

**Pronta per beta testing con utenti reali!**

---

**Priorità**: 🔴 CRITICAL  
**Deadline Suggerita**: 3-4 giorni  
**Developer**: Full-Stack (Flutter + FastAPI)

---

## 💡 SUGGERIMENTI FINALI

- Testa ogni feature singolarmente prima di passare alla successiva
- Committa spesso con messaggi chiari: `feat: add transactions screen with AI categorization`
- Se blocchi, consulta `.cursorrules` e `ROADMAP.md`
- Per domande architetturali, vedi `PROJECT_STRUCTURE.md`

**Buon lavoro! 🚀**


