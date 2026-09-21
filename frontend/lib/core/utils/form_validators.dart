import 'package:flutter/services.dart';

/// Form validators for common input fields
class FormValidators {
  /// Validate email format
  static String? email(String? value) {
    if (value == null || value.isEmpty) {
      return 'Email è obbligatoria';
    }

    final emailRegex = RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    );

    if (!emailRegex.hasMatch(value)) {
      return 'Email non valida';
    }

    return null;
  }

  /// I requisiti della password, come li chiede il server.
  ///
  /// Devono restare identici a `validate_password_strength` nel backend:
  /// se l'app ne chiede meno, l'utente scopre il requisito mancante solo
  /// dopo aver inviato il modulo; se ne chiede di più, rifiuta password
  /// che il server accetterebbe.
  static String? password(String? value) {
    if (value == null || value.isEmpty) {
      return 'Scegli una password.';
    }

    if (value.length < 8) {
      return 'La password deve avere almeno 8 caratteri.';
    }

    if (!value.contains(RegExp(r'[A-Z]'))) {
      return 'La password deve contenere almeno una lettera maiuscola.';
    }

    if (!value.contains(RegExp(r'[a-z]'))) {
      return 'La password deve contenere almeno una lettera minuscola.';
    }

    if (!value.contains(RegExp(r'[0-9]'))) {
      return 'La password deve contenere almeno un numero.';
    }

    // Qualunque simbolo, come sul server: «€» e «'» contano.
    if (!value.contains(RegExp(r'[^A-Za-z0-9\s]'))) {
      return 'La password deve contenere almeno un simbolo, come ! ? € o #.';
    }

    return null;
  }

  /// Validate required field
  static String? required(String? value, {String fieldName = 'Campo'}) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName è obbligatorio';
    }
    return null;
  }

  /// Validate monetary amount
  static String? amount(String? value, {double? min, double? max}) {
    if (value == null || value.isEmpty) {
      return 'Importo è obbligatorio';
    }

    final amount = double.tryParse(value);
    if (amount == null) {
      return 'Importo non valido';
    }

    if (min != null && amount < min) {
      return 'Importo minimo: €${min.toStringAsFixed(2)}';
    }

    if (max != null && amount > max) {
      return 'Importo massimo: €${max.toStringAsFixed(2)}';
    }

    // Check decimal places
    if (value.contains('.') && value.split('.')[1].length > 2) {
      return 'Massimo 2 decimali';
    }

    return null;
  }

  /// Validate category name
  static String? categoryName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Nome categoria è obbligatorio';
    }

    if (value.length > 50) {
      return 'Nome troppo lungo (max 50 caratteri)';
    }

    final nameRegex = RegExp(r"^[a-zA-Z0-9\sàèéìòùÀÈÉÌÒÙ_\-&'.]+$");
    if (!nameRegex.hasMatch(value)) {
      return 'Nome contiene caratteri non validi';
    }

    return null;
  }

  /// Validate hex color
  static String? hexColor(String? value) {
    if (value == null || value.isEmpty) {
      return null; // Color is optional
    }

    final colorRegex = RegExp(r'^#[0-9A-Fa-f]{6}$');
    if (!colorRegex.hasMatch(value)) {
      return 'Colore non valido (es: #FF5733)';
    }

    return null;
  }

  /// Validate description/text length
  static String? description(String? value, {int maxLength = 200}) {
    if (value == null || value.trim().isEmpty) {
      return 'Descrizione è obbligatoria';
    }

    if (value.length > maxLength) {
      return 'Descrizione troppo lunga (max $maxLength caratteri)';
    }

    return null;
  }

  /// Validate full name
  static String? fullName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Nome completo è obbligatorio';
    }

    if (value.trim().length < 2) {
      return 'Nome deve essere di almeno 2 caratteri';
    }

    if (value.length > 100) {
      return 'Nome troppo lungo (max 100 caratteri)';
    }

    return null;
  }

  /// Validate due day (1-31)
  static String? dueDay(String? value) {
    if (value == null || value.isEmpty) {
      return 'Giorno è obbligatorio';
    }

    final day = int.tryParse(value);
    if (day == null) {
      return 'Giorno non valido';
    }

    if (day < 1 || day > 31) {
      return 'Giorno deve essere tra 1 e 31';
    }

    return null;
  }

  /// Validate budget amount
  static String? budget(String? value) {
    if (value == null || value.isEmpty) {
      return null; // Budget is optional
    }

    final budget = double.tryParse(value);
    if (budget == null) {
      return 'Budget non valido';
    }

    if (budget < 0) {
      return 'Budget non può essere negativo';
    }

    if (budget > 1000000) {
      return 'Budget troppo alto';
    }

    return null;
  }

  /// Combine multiple validators
  static String? Function(String?) combine(
    List<String? Function(String?)> validators,
  ) {
    return (String? value) {
      for (final validator in validators) {
        final error = validator(value);
        if (error != null) {
          return error;
        }
      }
      return null;
    };
  }
}

/// Text input formatters for specific use cases
class FormInputFormatters {
  /// Format monetary input (only numbers and decimal point)
  static List<TextInputFormatter> monetary() {
    return [
      FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
    ];
  }

  /// Format integers only
  static List<TextInputFormatter> integerOnly() {
    return [
      FilteringTextInputFormatter.digitsOnly,
    ];
  }
}
