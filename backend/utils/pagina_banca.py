"""
Lo stile delle pagine del ritorno dalla banca, e la sua impronta.

Le due cose stanno insieme di proposito. La CSP di quelle pagine non dice
«fidati di qualunque stile in linea» ma «fidati esattamente di questo», e
lo fa con l'impronta SHA-256 del blocco qui sotto: cambiare il CSS senza
ricalcolarla lascerebbe la pagina senza stile, e ricalcolarla senza
guardare il CSS vanificherebbe il controllo. Tenendoli nello stesso file e
derivando l'una dall'altro, non possono allontanarsi.

Il colore del cerchio era interpolato nel CSS — verde per il consenso
riuscito, rosso per il rifiuto — e questo rendeva il blocco diverso a ogni
esito, quindi con due impronte. Ora sono due classi e a cambiare è
l'attributo `class` dell'elemento: il foglio di stile è sempre lo stesso.
"""
import base64
import hashlib

STILE = """
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;
background:#F5F5F7;color:#1D1D1F;padding:24px;box-sizing:border-box}
main{max-width:380px;text-align:center}
.s{width:64px;height:64px;border-radius:50%;margin:0 auto 18px;display:flex;
align-items:center;justify-content:center;font-size:30px;color:#fff}
.s.ok{background:#068559}
.s.ko{background:#C0392B}
h1{font-size:22px;margin:0 0 10px} p{font-size:15px;line-height:1.5;color:#515154;margin:0}
"""


def _impronta(css: str) -> str:
    """
    L'impronta nella forma che la CSP si aspetta.

    Il browser calcola lo SHA-256 del contenuto del tag <style> esattamente
    com'è, byte per byte: basta uno spazio di differenza fra quello che si
    scrive nella pagina e quello che si dà in pasto a questa funzione
    perché lo stile venga rifiutato. È il motivo per cui la pagina usa
    questa stessa costante invece di riscriversi il CSS per conto proprio.
    """
    digest = hashlib.sha256(css.encode("utf-8")).digest()
    return f"'sha256-{base64.b64encode(digest).decode('ascii')}'"


IMPRONTA_STILE = _impronta(STILE)
