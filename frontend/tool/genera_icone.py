"""Genera le icone dell'app (Android, iPhone, PWA) da assets/icon/simbolo.png.

Il simbolo è bianco su trasparente; lo sfondo blu notte si disegna qui,
così resta nitido a ogni misura invece di essere ingrandito da un JPEG.

    cd frontend && python tool/genera_icone.py
"""

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

RADICE = Path(__file__).resolve().parent.parent
SIMBOLO = Image.open(RADICE / "assets/icon/simbolo.png").convert("RGBA")

# Colori campionati dall'immagine originale: più chiaro in alto a destra.
CHIARO = np.array([7, 27, 72], float)
SCURO = np.array([3, 10, 36], float)

# Quota del lato occupata dal simbolo. Nelle icone mascherabili il sistema
# può ritagliare un cerchio: il simbolo, che corre in diagonale, deve
# restare dentro la zona sicura (cerchio dell'80% per il web, 66dp su 108dp
# per Android) o le estremità della barra vengono tagliate.
QUOTA_PIENA = 0.66
QUOTA_MASCHERABILE = 0.54
QUOTA_ADATTIVA = 0.40

MASTER = 1024


def sfondo(lato):
    y, x = np.mgrid[0:lato, 0:lato] / (lato - 1)
    t = ((1 - x) + y) / 2  # 0 in alto a destra, 1 in basso a sinistra
    rgb = CHIARO + (SCURO - CHIARO) * t[..., None]
    return Image.fromarray(rgb.round().astype(np.uint8), "RGB").convert("RGBA")


def con_simbolo(base, quota):
    lato = base.width
    s = round(lato * quota)
    simbolo = SIMBOLO.resize((s, s), Image.LANCZOS)
    base.alpha_composite(simbolo, ((lato - s) // 2, (lato - s) // 2))
    return base


def arrotonda(img, raggio=0.225):
    maschera = Image.new("L", (img.width * 4, img.height * 4), 0)
    ImageDraw.Draw(maschera).rounded_rectangle(
        (0, 0, maschera.width - 1, maschera.height - 1),
        radius=round(maschera.width * raggio),
        fill=255,
    )
    img = img.copy()
    img.putalpha(maschera.resize(img.size, Image.LANCZOS))
    return img


def salva(img, percorso, lato, alfa=True):
    percorso = RADICE / percorso
    percorso.parent.mkdir(parents=True, exist_ok=True)
    img = img.resize((lato, lato), Image.LANCZOS)
    # iOS rifiuta le icone con canale alfa.
    (img if alfa else img.convert("RGB")).save(percorso, optimize=True)


piena = con_simbolo(sfondo(MASTER), QUOTA_PIENA)
arrotondata = arrotonda(piena)
mascherabile = con_simbolo(sfondo(MASTER), QUOTA_MASCHERABILE)
primo_piano = con_simbolo(Image.new("RGBA", (MASTER, MASTER)), QUOTA_ADATTIVA)

# --- iPhone / iPad: quadrate e opache, gli angoli li arrotonda iOS.
ios = RADICE / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for voce in json.loads((ios / "Contents.json").read_text())["images"]:
    lato = round(float(voce["size"].split("x")[0]) * int(voce["scale"][:-1]))
    salva(piena, ios.relative_to(RADICE) / voce["filename"], lato, alfa=False)

# --- PWA
salva(arrotondata, "web/icons/Icon-192.png", 192)
salva(arrotondata, "web/icons/Icon-512.png", 512)
salva(mascherabile, "web/icons/Icon-maskable-192.png", 192)
salva(mascherabile, "web/icons/Icon-maskable-512.png", 512)
salva(piena, "web/icons/apple-touch-icon.png", 180, alfa=False)
salva(arrotondata, "web/favicon.png", 64)

# --- Android. Le icone adattive (8.0+) separano sfondo e simbolo: il
# launcher applica la sua forma e il simbolo diventa anche l'icona a tema
# di Android 13. Le PNG classiche restano per i launcher che non le usano.
res = Path("android/app/src/main/res")
densita = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for nome, k in densita.items():
    salva(arrotondata, res / f"mipmap-{nome}/ic_launcher.png", round(48 * k))
    salva(primo_piano, res / f"mipmap-{nome}/ic_launcher_foreground.png", round(108 * k))

print("Icone generate.")
