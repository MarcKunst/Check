"""Klikt de echte app door op een Android-emulator, met een tweede telefoon ernaast.

python3 tool/e2e.py app.apk shots updates

Draait binnen `firebase emulators:exec`, dus met een eigen Firestore op deze computer. De tweede
telefoon is rules/partner.mjs. De app moet gebouwd zijn met EMULATOR=10.0.2.2 en
checkUpdates=http://10.0.2.2:8000, zie .github/workflows/app.yml.
"""
import functools
import http.server
import json
import re
import subprocess
import sys
import threading
import time
import xml.etree.ElementTree as ET
from pathlib import Path

APK, OUT, UPDATES = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
OUT.mkdir(parents=True, exist_ok=True)
PKG = "nl.marckunst.check"
results = []


def adb(*args, check=False, binary=False, timeout=90):
    r = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    if check and r.returncode:
        raise RuntimeError(f"adb {args}: {r.stderr.decode()}")
    return r.stdout if binary else r.stdout.decode(errors="replace")


def sh(cmd, **kw):
    return adb("shell", cmd, **kw)


class Node:
    def __init__(self, e):
        self.label = " | ".join(dict.fromkeys(
            v for v in (e.get("text"), e.get("content-desc")) if v))
        self.cls = e.get("class") or ""
        self.pkg = e.get("package") or ""
        self.enabled = e.get("enabled") == "true"
        self.box = tuple(map(int, re.findall(r"-?\d+", e.get("bounds"))))

    @property
    def center(self):
        x1, y1, x2, y2 = self.box
        return (x1 + x2) // 2, (y1 + y2) // 2


def nodes():
    for _ in range(6):
        out = sh("uiautomator dump /sdcard/ui.xml")
        if "dumped" in out:
            raw = adb("exec-out", "cat", "/sdcard/ui.xml", binary=True)
            found = [Node(e) for e in ET.fromstring(raw).iter("node")]
            # Een trage emulator meldt soms dat het startscherm hangt. Dat venster moet weg.
            hangs = any("isn't responding" in n.label for n in found)
            wait = next((n for n in found if n.label == "Wait"), None)
            if not (hangs and wait):
                return found
            print("emulator hangt even, doorgaan", flush=True)
            sh("input tap {} {}".format(*wait.center))
        time.sleep(1)
    return []


def find(label, cls="", exact=False, last=False):
    everything = [n for n in nodes() if cls in n.cls]
    # Liever precies dit label dan een label waar het in voorkomt.
    hits = [n for n in everything if n.label == label]
    if not hits and not exact:
        hits = [n for n in everything if label.lower() in n.label.lower()]
    if not hits:
        return None
    # De kleinste treffer is de knop zelf, niet het blok eromheen.
    if last:
        return hits[-1]
    return min(hits, key=lambda n: (n.box[2] - n.box[0]) * (n.box[3] - n.box[1]))


def see(label, timeout=12, **kw):
    end = time.time() + timeout
    while time.time() < end:
        n = find(label, **kw)
        if n:
            return n
        time.sleep(.5)
    raise AssertionError(f"niet op het scherm: {label!r}")


def gone(label, timeout=8, **kw):
    end = time.time() + timeout
    while time.time() < end:
        if not find(label, **kw):
            return
        time.sleep(.5)
    raise AssertionError(f"staat er nog: {label!r}")


def tap_at(x, y):
    sh(f"input tap {x} {y}")
    time.sleep(.8)


def tap(label, **kw):
    n = see(label, **kw)
    tap_at(*n.center)
    return n


def tap_field(last=False):
    """Lege velden tonen hun hint niet in de dump, dus zoeken op soort."""
    see("", cls="EditText")
    fields = [n for n in nodes() if "EditText" in n.cls]
    tap_at(*fields[-1 if last else 0].center)


def write(text):
    sh("input text " + text.replace(" ", "%s"))
    time.sleep(.6)


def hide_keyboard():
    if "mInputShown=true" in sh("dumpsys input_method"):
        sh("input keyevent 4")
        time.sleep(.8)


def swipe(x1, y1, x2, y2, ms=300):
    sh(f"input swipe {x1} {y1} {x2} {y2} {ms}")
    time.sleep(1)


def drag(x, y1, y2):
    """Ingedrukt houden en dan slepen."""
    sh(f"input motionevent DOWN {x} {y1}")
    time.sleep(1)
    for y in range(y1, y2, 30 if y2 > y1 else -30):
        sh(f"input motionevent MOVE {x} {y}")
    sh(f"input motionevent MOVE {x} {y2}")


def drop(x, y):
    sh(f"input motionevent UP {x} {y}")
    time.sleep(1.5)


def shot(name):
    time.sleep(.6)
    (OUT / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))


def open_app():
    sh(f"am start -W -n {PKG}/.MainActivity")
    time.sleep(2)


def home():
    sh("input keyevent 3")
    time.sleep(1.5)


def become_root():
    for _ in range(10):
        adb("root")
        time.sleep(3)
        adb("wait-for-device")
        if sh("id -u").strip() == "0":
            return
    sys.exit("Geen root op de emulator")


def step(name):
    def wrap(fn):
        n = len(results) + 1
        try:
            fn()
            results.append((name, True, ""))
        except Exception as e:  # noqa: BLE001 - alles melden en doorgaan
            results.append((name, False, f"{type(e).__name__}: {e}"))
            try:
                shot(f"FOUT-{n:02}")
                print("op het scherm:", [x.label for x in nodes() if x.label][:25], flush=True)
                (OUT / f"FOUT-{n:02}.txt").write_text(
                    "\n".join(f"{x.box} {x.cls} {x.label!r}" for x in nodes()))
                # Schone lei voor de volgende stap.
                sh("cmd statusbar collapse")
                sh(f"am force-stop {PKG}")
                open_app()
            except Exception:  # noqa: BLE001
                pass
        print(("OK   " if results[-1][1] else "FOUT ") + name, results[-1][2], flush=True)
        return fn
    return wrap


def partner(*args):
    """De telefoon van Sharon."""
    r = subprocess.run(["node", "rules/partner.mjs", CODE[0], *args], capture_output=True, text=True, timeout=60)
    if r.returncode:
        raise RuntimeError(r.stderr[-600:])
    return json.loads(r.stdout) if r.stdout.strip() else None


def partner_sees(name, timeout=15, **fields):
    end = time.time() + timeout
    while time.time() < end:
        for item in partner("list"):
            if item["name"] == name and all(item[k] == v for k, v in fields.items()):
                return item
        time.sleep(1)
    raise AssertionError(f"andere telefoon ziet niet: {name} {fields}, wel {partner('list')}")


def online(on):
    state = "enable" if on else "disable"
    sh(f"svc wifi {state}")
    sh(f"svc data {state}")
    time.sleep(4)


def share(text):
    """Tekst delen naar Check, zoals Chrome en Google Keep dat doen."""
    quoted = text.replace("'", "'\\''")
    sh(f"am start -W -a android.intent.action.SEND -t text/plain -n {PKG}/.MainActivity "
       f"--es android.intent.extra.TEXT '{quoted}'")
    time.sleep(2)


def add(text):
    tap_field()
    write(text)


CODE = []
RECIPE = """<html><head><title>Lasagne</title><script type="application/ld+json">
{"@context":"https://schema.org","@graph":[{"@type":"Recipe","name":"Lasagne van oma",
"recipeIngredient":["500 g rundergehakt","2 uien, gesnipperd","1 blik tomatenblokjes (400 g)",
"250 g lasagnebladen","75 g geraspte kaas","snufje zout"]}]}</script></head></html>"""
(UPDATES / "recept.html").write_text(RECIPE)
sh("settings put global hide_error_dialogs 1")
sh("settings put secure immersive_mode_confirmations confirmed")
adb("install", "-r", APK, check=True)


@step("Eerste start")
def _():
    # Een net gestarte emulator is soms nog zo druk dat de app niet meteen in beeld komt.
    for _ in range(3):
        open_app()
        try:
            see("Nieuwe lijstjes beginnen", timeout=40)
            break
        except AssertionError:
            print([n.label for n in nodes() if n.label][:20], flush=True)
            sh(f"am force-stop {PKG}")
    see("Nieuwe lijstjes beginnen")
    shot("01-begin")


@step("Verkeerde code wordt netjes gemeld")
def _():
    tap("Ik heb een code gekregen")
    tap_field()
    write("ABCDEFGHJKLM")
    shot("02-code")
    tap("Meedoen")
    see("Deze code bestaat niet", timeout=25)
    hide_keyboard()
    tap("Terug", exact=True)


@step("Nieuwe lijstjes: Lidl en Dekamarkt")
def _():
    tap("Nieuwe lijstjes beginnen")
    see("Lidl, 0 te halen", timeout=25)
    see("Dekamarkt, 0 te halen")
    see("Wat hebben jullie nodig?")
    shot("03-leeg")


@step("Code om samen te delen")
def _():
    tap("Meer", exact=True)
    tap("Samen delen")
    label = see("-", timeout=8)
    found = [m for n in nodes() for m in re.findall(r"\b[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}\b", n.label)]
    assert found, label.label
    CODE.append(found[0].replace("-", ""))
    shot("04-uitnodigen")
    sh("input keyevent 4")


@step("Typen geeft suggesties, met emoji")
def _():
    add("kipf")
    see("Kipfilet")
    shot("05-suggestie")
    tap("Kipfilet")
    see("Lidl, 1 te halen")
    for text in ("2 pakken melk", "tomaten", "appelsap"):
        write(text)
        sh("input keyevent 66")
        time.sleep(1)
    hide_keyboard()
    see("Lidl, 4 te halen")
    see("Afvinken: Melk, 2 pakken")
    shot("06-lijst")


@step("De andere telefoon ziet het ook")
def _():
    partner_sees("Kipfilet", emoji="\U0001F357", done=False)
    partner_sees("Melk", qty="2 pakken")


@step("Wat de andere telefoon toevoegt, staat er binnen een paar tellen")
def _():
    start = time.time()
    partner("add", "Kaas")
    see("Afvinken: Kaas", timeout=10)
    print(f"zichtbaar na {time.time() - start:.1f} s, met opstarten van het script erbij", flush=True)
    shot("07-van-sharon")


@step("Afvinken blijft onderaan staan, ook op de andere telefoon")
def _():
    tap("Afvinken: Melk")
    tap("Afvinken: Kaas")
    see("Al gehaald")
    see("Weer nodig: Melk")
    partner_sees("Kaas", done=True)
    shot("08-afgevinkt")


@step("Opnieuw typen haalt het oude product terug")
def _():
    add("me")
    see("Eerder gehaald")
    shot("09-eerder-gehaald")
    tap("Melk")
    hide_keyboard()
    see("Afvinken: Melk")
    item = partner_sees("Melk", done=False)
    assert item["uses"] == 2, item
    assert len([i for i in partner("list") if i["name"] == "Melk"]) == 1


@step("Volgorde slepen, ook op de andere telefoon")
def _():
    low, high = see("Afvinken: Kipfilet"), see("Afvinken: Melk")
    x, start = low.center
    end = high.box[1] - 20
    drag(x, start, end)
    shot("09b-slepen")
    drop(x, end)
    assert see("Afvinken: Kipfilet").box[1] < see("Afvinken: Melk").box[1], "niet verplaatst"
    partner_sees("Kipfilet", done=False)
    rows = sorted((i for i in partner("list") if not i["done"]), key=lambda i: -i["at"])
    assert rows[0]["name"] == "Kipfilet", rows


@step("Dubbel toevoegen kan niet")
def _():
    add("tomaat")
    sh("input keyevent 66")
    time.sleep(1)
    hide_keyboard()
    see("Lidl, 4 te halen")
    assert len([i for i in partner("list") if i["name"].startswith("Toma")]) == 1


@step("Lijstje per winkel")
def _():
    tap("Dekamarkt, 0 te halen")
    add("wc-papier")
    sh("input keyevent 66")
    time.sleep(1)
    hide_keyboard()
    see("Dekamarkt, 1 te halen")
    see("Afvinken: Wc-papier")
    gone("Afvinken: Melk")
    partner_sees("Wc-papier", shop="dekamarkt")
    shot("10-dekamarkt")


@step("Emoji, naam en winkel wijzigen")
def _():
    tap("Wijzigen: Wc-papier")
    tap("Andere emoji")
    tap_field()
    write("panda")
    time.sleep(1)
    hide_keyboard()
    shot("11-emoji")
    tap("\U0001F43C")
    shot("12-wijzigen")
    tap("Lidl", exact=True, last=True)
    tap("Opslaan")
    see("Dekamarkt, 0 te halen")
    partner_sees("Wc-papier", shop="lidl", emoji="\U0001F43C")


@step("Recept via een gedeelde link")
def _():
    class Site(http.server.SimpleHTTPRequestHandler):
        def do_GET(self):
            # Sommige sites geven een pagina alleen aan een browser, niet aan een app.
            if self.path == "/dicht.html":
                if "Check/" in self.headers["User-Agent"]:
                    return self.send_error(403)
                self.path = "/recept.html"
            return super().do_GET()

    handler = functools.partial(Site, directory=UPDATES)
    server = http.server.ThreadingHTTPServer(("0.0.0.0", 8001), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    tap("Lidl", last=False)
    share("Lekker! http://10.0.2.2:8001/recept.html")
    see("Lasagne van oma", timeout=20)
    see("5 producten toevoegen")
    see("Wel toevoegen: Zout")
    shot("13-recept")
    tap("Winkel voor Lasagnebladen: Lidl")
    tap("Dekamarkt", exact=True, last=True)
    shot("14-recept-winkel")
    tap("5 producten toevoegen")
    see("Afvinken: Rundergehakt, 500 g")
    partner_sees("Rundergehakt", qty="500 g", shop="lidl")
    partner_sees("Lasagnebladen", qty="250 g", shop="dekamarkt")
    assert not [i for i in partner("list") if i["name"] == "Zout"]
    shot("15-recept-in-lijst")


@step("Recept van een site die apps weigert")
def _():
    share("http://10.0.2.2:8001/dicht.html")
    see("Lasagne van oma", timeout=40)
    tap("5 producten toevoegen")
    partner_sees("Rundergehakt", qty="1 kg")


@step("Lijst uit Google Keep met vinkjes")
def _():
    share("[ ] Hagelslag\n[x] Afwasmiddel")
    see("1 product toevoegen", timeout=15)
    shot("16-keep")
    tap("1 product toevoegen")
    partner_sees("Hagelslag", done=False)
    partner_sees("Afwasmiddel", done=True)


@step("Pagina zonder recept: uitleg en zelf plakken")
def _():
    share("http://10.0.2.2:8001/version.json")
    see("geen ingrediënten die Check kan lezen", timeout=20)
    shot("17-geen-recept")
    sh("input keyevent 4")


@step("Zonder internet werkt het door, daarna komt alles gelijk")
def _():
    online(False)
    add("batterijen")
    sh("input keyevent 66")
    time.sleep(1)
    hide_keyboard()
    see("Afvinken: Batterijen")
    shot("18-offline")
    sh(f"am force-stop {PKG}")
    open_app()
    see("Afvinken: Batterijen", timeout=30)
    see("Geen internet", timeout=30)
    shot("19-offline-herstart")
    partner("add", "Yoghurt")
    online(True)
    partner_sees("Batterijen", timeout=90)
    see("Afvinken: Yoghurt", timeout=60)


@step("Winkel toevoegen")
def _():
    tap("Meer", exact=True)
    tap("Winkel toevoegen")
    write("Kruidvat")
    hide_keyboard()
    tap("Kleur petrol")
    shot("20-winkel")
    tap("Opslaan")
    see("Kruidvat, 0 te halen")


@step("Donkere modus en grote letters")
def _():
    sh("cmd uimode night yes")
    time.sleep(3)
    open_app()
    shot("21-donker")
    sh("settings put system font_scale 1.5")
    time.sleep(3)
    open_app()
    shot("22-donker-groot")
    sh("cmd uimode night no")
    sh("settings put system font_scale 1.0")
    time.sleep(3)


@step("Nieuwe telefoon: zelfde lijst met de code")
def _():
    sh(f"pm clear {PKG}")
    open_app()
    tap("Ik heb een code gekregen", timeout=40)
    tap_field()
    write(CODE[0].lower())
    hide_keyboard()
    tap("Meedoen")
    # Na het uit- en aanzetten van internet is de emulator soms traag. De app vraagt dan om het
    # nog eens te proberen, dus dat doen we.
    for _ in range(3):
        if find("Dat lukt nu niet"):
            print("verbinding was te traag, opnieuw", flush=True)
            tap("Meedoen")
        try:
            see("Afvinken: Batterijen", timeout=25)
            break
        except AssertionError:
            pass
    see("Afvinken: Batterijen")
    see("Kruidvat, 0 te halen")


@step("Bijwerken met de knop in de app")
def _():
    new = json.loads((UPDATES / "version.json").read_text())
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=UPDATES)
    server = http.server.ThreadingHTTPServer(("0.0.0.0", 8000), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    sh(f"am force-stop {PKG}")
    open_app()
    see("Er staat een nieuwe versie klaar", timeout=30)
    tap("Bijwerken")
    see(f"Versie {new['name']} staat klaar")
    shot("23-bijwerken")
    tap("Nu bijwerken")
    # Alleen de eerste keer: toestaan dat Check apps installeert.
    tap("Allow from this source")
    sh("input keyevent 4")
    for _ in range(60):
        if f"versionName={new['name']}" in sh(f"dumpsys package {PKG}"):
            break
        time.sleep(1)
    else:
        raise AssertionError("niet bijgewerkt")
    time.sleep(3)
    open_app()
    see("Afvinken: Batterijen", timeout=40)
    gone("nieuwe versie klaar")


@step("Geen crashes")
def _():
    log = sh("logcat -d -b crash")
    (OUT / "crash.log").write_text(log)
    assert PKG not in log, log[:600]
    errors = [x for x in sh("logcat -d -s flutter").splitlines() if "EXCEPTION" in x or "Error" in x]
    assert not errors, errors[:3]


ok = sum(r[1] for r in results)
lines = [f"{ok} van {len(results)} stappen goed", ""]
lines += [f"{'OK  ' if good else 'FOUT'} {name} {why}" for name, good, why in results]
(OUT / "resultaat.txt").write_text("\n".join(lines))
print("\n".join(lines))
bad = [f"{n}: {w}" for n, g, w in results if not g]
if bad:
    text = "%0A".join(x.replace("%", "%25").replace("\n", " ") for x in bad)
    print(f"::error title=e2e::{text[:3500]}")
    sys.exit(1)
