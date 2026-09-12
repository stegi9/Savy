#!/usr/bin/env bash
#
# Compila Savy per la distribuzione.
#
#   ./build_release.sh https://savy-api.onrender.com
#
# L'indirizzo del backend va passato ogni volta: è l'unica cosa che cambia
# fra una build di prova e una che finisce sui telefoni dei tuoi amici, ed è
# anche l'errore più facile da fare, perché un'app compilata contro
# localhost sembra funzionare finché non la si apre su un altro dispositivo.

set -euo pipefail

API_BASE_URL="${1:-}"

if [ -z "$API_BASE_URL" ]; then
    echo "Uso: ./build_release.sh <indirizzo-del-backend>"
    echo "Esempio: ./build_release.sh https://savy-api.onrender.com"
    exit 1
fi

case "$API_BASE_URL" in
    https://*) ;;
    *)
        echo "ATTENZIONE: l'indirizzo non usa HTTPS."
        echo "Android e iOS bloccano il traffico in chiaro: l'app non riuscirà"
        echo "a contattare il backend."
        read -r -p "Continuare comunque? [s/N] " risposta
        [ "$risposta" = "s" ] || exit 1
        ;;
esac

echo "Backend: $API_BASE_URL"
echo

echo "→ Controllo statico"
flutter analyze

echo
echo "→ Test"
flutter test

echo
echo "→ PWA (iPhone, Android, desktop)"
# --no-web-resources-cdn include CanvasKit nel pacchetto invece di
# scaricarlo da gstatic.com a ogni avvio a freddo: serve perché l'app si
# apra offline, ed evita una dipendenza di rete nel percorso critico.
flutter build web --release \
    --no-web-resources-cdn \
    --dart-define=API_BASE_URL="$API_BASE_URL"

echo
echo "→ APK Android, uno per architettura"
# Senza --split-per-abi si ottiene un unico file da oltre 50 MB che contiene
# il codice nativo per tutte le architetture. Diviso, ogni telefono scarica
# circa 18 MB.
flutter build apk --release \
    --split-per-abi \
    --dart-define=API_BASE_URL="$API_BASE_URL"

echo
echo "Fatto."
echo
echo "  PWA da pubblicare:  frontend/build/web/"
echo "  APK per gli amici:  frontend/build/app/outputs/flutter-apk/"
echo "                      app-arm64-v8a-release.apk va bene per quasi tutti"
echo "                      i telefoni recenti; armeabi-v7a per quelli vecchi."
