# CSQUIZ — Guess the Pro

Fanowska gra o zawodnikach Counter-Strike.

## Gra
https://man1ek734.github.io/csquiz/

- Unlimited — nieograniczone rundy, cztery poziomy trudności.
- Daily — wspólna zagadka dzienna według UTC.
- Lokalny — dwie osoby na jednym urządzeniu.
- 1 VS 1 — prawdziwy pojedynek online. Wybierz nick, utwórz pokój lub dołącz kodem. Obaj otrzymują tego samego zawodnika; pierwszy poprawny strzał wygrywa. Limit: 8 prób i 5 minut. Wyjście z aktywnego meczu oznacza walkower.

## Baza i bezpieczeństwo
Supabase przechowuje profile gości, pokoje oraz zweryfikowane wyniki 1 VS 1. Profil jest powiązany z przeglądarką przez losowy token, którego skrót jest w bazie. Nie jest obecnie kontem e-mail ani synchronizowany między urządzeniami. Nie udostępniaj tokenu. Ranking online dotyczy pojedynków towarzyskich; nie posiada pełnego systemu antycheat. Pozostałe tryby nadal korzystają z lokalnego zapisu.

Schemat: `supabase/schema.sql`
Funkcja serwerowa: `supabase/functions/csquiz/index.ts`
RLS jest aktywne, a bezpośredni dostęp do tabel jest zablokowany dla klientów. Funkcja serwerowa autoryzuje każdą operację prywatnym tokenem i rozstrzyga wynik po stronie serwera. Publiczny klucz w kodzie jest kluczem publishable; klucze uprzywilejowane pozostają na serwerze.

Baza zawodników jest przykładowym historycznym snapshotem, nie aktualizuje się na żywo. Projekt niezależny od BLAST i Valve.
