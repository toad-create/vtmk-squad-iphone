# VTMK SQUAD – mobilalkalmazások

* **Android** (Kotlin, Jetpack Compose) – Android 7.0-tól (Galaxy XCover 4 is)
* **iPhone** (Swift, SwiftUI) – iOS 15-től (iPhone 7 is)

Funkciók: belépés/regisztráció, szobalista, szöveges chat (képekkel), hangcsatorna
(mikrofon némítás, hangszóró/fül váltás), ki beszél jelzés, olvasatlan számláló,
háttérben is megmarad a hang.
Még nincs: privát üzenet, fájlfeltöltés, push értesítés, videó/képernyőmegosztás.

## Fordítás (GitHub Actions)

1. Másold a mappa tartalmát (`android/`, `ios/`, `.github/`) a **publikus** `vtmk-squad-client` repóba
   (publikus repónál az Actions ingyenes).
2. Actions fül: "VTMK SQUAD Android" és "VTMK SQUAD iPhone" lefut magától (vagy Run workflow).
3. A kész fájl a futás alján, az **Artifacts** résznél tölthető le:
   `VTMK-SQUAD-Android.apk`, `VTMK-SQUAD-iPhone.ipa`.
   (`android-v1` / `ios-v1` címke = Release-be is felkerül.)

## Telepítés

**Android:** másold a telefonra az APK-t, nyisd meg, engedélyezd az "ismeretlen forrásból telepítést".

**iPhone:** az IPA nincs aláírva (nincs Apple fejlesztői fiók), ezért AltStore vagy Sideloadly
kell (Windowson is megy). Saját Apple ID-val aláírja, **7 naponta újra kell írni**.
Az iPhone-on a Beállítások → Adatvédelem → Fejlesztői mód bekapcsolása is kellhet (iOS 16+; iPhone 7 max iOS 15.8-on nem).

## Használat

Szerver címe: pl. `szerver.vtmk.hu` (IP-nél http, egyébként https), majd e-mail/jelszó.
