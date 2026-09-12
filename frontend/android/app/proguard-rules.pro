# Flutter gestisce la propria offuscazione; queste regole servono a impedire
# che R8 rimuova classi raggiunte solo per riflessione.

# Flutter e i suoi plugin
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# flutter_secure_storage: usa il keystore di sistema tramite riflessione
-keep class androidx.security.crypto.** { *; }

# local_auth
-keep class androidx.biometric.** { *; }

# Le eccezioni conservano il nome della classe, altrimenti le segnalazioni
# di errore diventano illeggibili.
-keepattributes *Annotation*, Signature, Exception

# Flutter dichiara il supporto ai componenti differiti, che passa dalle
# librerie Google Play Core. Savy non le usa e non le include, ma R8 segnala
# comunque i riferimenti mancanti e interrompe la build. Queste righe gli
# dicono che l'assenza è voluta.
-dontwarn com.google.android.play.core.**
-keep class io.flutter.embedding.engine.deferredcomponents.** { *; }
