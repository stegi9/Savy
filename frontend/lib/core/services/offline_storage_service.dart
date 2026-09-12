import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter/foundation.dart';

/// Offline storage service using Hive for local caching.
/// Enables app to work offline and sync when connection is restored.
class OfflineStorageService {
  static const String _userBox = 'user_data';
  static const String _transactionsBox = 'transactions';
  static const String _categoriesBox = 'categories';
  static const String _billsBox = 'bills';
  static const String _cacheBox = 'api_cache';

  /// Initialize Hive
  static Future<void> init() async {
    try {
      await Hive.initFlutter();

      // Open boxes
      await Hive.openBox(_userBox);
      await Hive.openBox(_transactionsBox);
      await Hive.openBox(_categoriesBox);
      await Hive.openBox(_billsBox);
      await Hive.openBox(_cacheBox);

      if (kDebugMode) {
        print('Offline storage initialized');
      }
    } catch (e) {
      if (kDebugMode) {
        print('Offline storage init error: $e');
      }
    }
  }

  /// Save user data
  static Future<void> saveUserData(Map<String, dynamic> userData) async {
    try {
      final box = Hive.box(_userBox);
      await box.put('profile', userData);
    } catch (e) {
      if (kDebugMode) {
        print('Save user data error: $e');
      }
    }
  }

  /// Get user data
  static Map<String, dynamic>? getUserData() {
    try {
      final box = Hive.box(_userBox);
      final data = box.get('profile');
      return data != null ? Map<String, dynamic>.from(data) : null;
    } catch (e) {
      if (kDebugMode) {
        print('Get user data error: $e');
      }
      return null;
    }
  }

  /// Cache transactions
  static Future<void> cacheTransactions(
      List<Map<String, dynamic>> transactions) async {
    try {
      final box = Hive.box(_transactionsBox);
      await box.put('all_transactions', transactions);
      await box.put('cached_at', DateTime.now().toIso8601String());
    } catch (e) {
      if (kDebugMode) {
        print('Cache transactions error: $e');
      }
    }
  }

  /// Get cached transactions
  static List<Map<String, dynamic>>? getCachedTransactions() {
    try {
      final box = Hive.box(_transactionsBox);
      final data = box.get('all_transactions');
      if (data != null) {
        return List<Map<String, dynamic>>.from(data);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        print('Get cached transactions error: $e');
      }
      return null;
    }
  }

  /// Cache categories
  static Future<void> cacheCategories(
      List<Map<String, dynamic>> categories) async {
    try {
      final box = Hive.box(_categoriesBox);
      await box.put('all_categories', categories);
      await box.put('cached_at', DateTime.now().toIso8601String());
    } catch (e) {
      if (kDebugMode) {
        print('Cache categories error: $e');
      }
    }
  }

  /// Get cached categories
  static List<Map<String, dynamic>>? getCachedCategories() {
    try {
      final box = Hive.box(_categoriesBox);
      final data = box.get('all_categories');
      if (data != null) {
        return List<Map<String, dynamic>>.from(data);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        print('Get cached categories error: $e');
      }
      return null;
    }
  }

  /// Cache bills
  static Future<void> cacheBills(List<Map<String, dynamic>> bills) async {
    try {
      final box = Hive.box(_billsBox);
      await box.put('all_bills', bills);
      await box.put('cached_at', DateTime.now().toIso8601String());
    } catch (e) {
      if (kDebugMode) {
        print('Cache bills error: $e');
      }
    }
  }

  /// Get cached bills
  static List<Map<String, dynamic>>? getCachedBills() {
    try {
      final box = Hive.box(_billsBox);
      final data = box.get('all_bills');
      if (data != null) {
        return List<Map<String, dynamic>>.from(data);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        print('Get cached bills error: $e');
      }
      return null;
    }
  }

  /// Cache API response
  static Future<void> cacheAPIResponse(String key, dynamic data,
      {Duration? ttl}) async {
    try {
      final box = Hive.box(_cacheBox);
      await box.put(key, {
        'data': data,
        'cached_at': DateTime.now().toIso8601String(),
        'expires_at':
            ttl != null ? DateTime.now().add(ttl).toIso8601String() : null,
      });
    } catch (e) {
      if (kDebugMode) {
        print('Cache API response error: $e');
      }
    }
  }

  /// Get cached API response
  static dynamic getCachedAPIResponse(String key) {
    try {
      final box = Hive.box(_cacheBox);
      final cache = box.get(key);

      if (cache != null) {
        final expiresAt = cache['expires_at'];
        if (expiresAt != null) {
          final expiryDate = DateTime.parse(expiresAt);
          if (DateTime.now().isAfter(expiryDate)) {
            // Cache expired
            box.delete(key);
            return null;
          }
        }
        return cache['data'];
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        print('Get cached API response error: $e');
      }
      return null;
    }
  }

  /// Clear all cached data
  static Future<void> clearAll() async {
    try {
      await Hive.box(_userBox).clear();
      await Hive.box(_transactionsBox).clear();
      await Hive.box(_categoriesBox).clear();
      await Hive.box(_billsBox).clear();
      await Hive.box(_cacheBox).clear();
      if (kDebugMode) {
        print('All offline data cleared');
      }
    } catch (e) {
      if (kDebugMode) {
        print('Clear offline data error: $e');
      }
    }
  }

  /// Get cache size (in bytes)
  static Future<int> getCacheSize() async {
    try {
      int totalSize = 0;
      totalSize += Hive.box(_userBox).length;
      totalSize += Hive.box(_transactionsBox).length;
      totalSize += Hive.box(_categoriesBox).length;
      totalSize += Hive.box(_billsBox).length;
      totalSize += Hive.box(_cacheBox).length;
      return totalSize;
    } catch (e) {
      if (kDebugMode) {
        print('Get cache size error: $e');
      }
      return 0;
    }
  }
}
